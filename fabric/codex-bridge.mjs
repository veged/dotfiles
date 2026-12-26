#!/usr/bin/env node
// Codex ↔ OpenAI bridge для Fabric.
//
// Поднимает локальный OpenAI-совместимый эндпоинт (/v1/chat/completions, /v1/models)
// и на каждый запрос вызывает `codex exec`, отдавая ответ модели через ChatGPT-подписку.
// Никаких API-ключей: авторизация берётся из твоего залогиненного Codex CLI.
//
// Конфигурация через env:
//   FABRIC_CODEX_BRIDGE_PORT   порт (по умолчанию 8123)
//   FABRIC_CODEX_BRIDGE_HOST   адрес (по умолчанию 127.0.0.1)
//   CODEX_BIN                  путь к codex (по умолчанию "codex" из PATH)
//   CODEX_MODEL                модель по умолчанию
//   CODEX_REASONING_EFFORT     уровень усилий
//   CODEX_TIMEOUT_MS           таймаут одного вызова (по умолчанию 300000)

import http from 'node:http'
import { spawn } from 'node:child_process'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const PORT = Number(process.env.FABRIC_CODEX_BRIDGE_PORT || 8123)
const HOST = process.env.FABRIC_CODEX_BRIDGE_HOST || '127.0.0.1'
const CODEX = process.env.CODEX_BIN || 'codex'
const DEFAULT_MODEL = process.env.CODEX_MODEL || 'gpt-5.5'
const REASONING = process.env.CODEX_REASONING_EFFORT || 'high'
const TIMEOUT_MS = Number(process.env.CODEX_TIMEOUT_MS || 300000)
const ADVERTISED = [...new Set([DEFAULT_MODEL, 'gpt-5.5', 'gpt-5.4', 'gpt-5.4-codex', 'gpt-5-codex', 'gpt-5'])]

const textOf = (content) =>
  typeof content === 'string'
    ? content
    : Array.isArray(content)
      ? content.map((p) => p?.text ?? '').join('')
      : ''

// Fabric шлёт pattern как system, вход как user. Codex принимает один промпт —
// плющим: system впереди, остальное по порядку.
const flatten = (messages = []) => {
  const sys = messages.filter((m) => m.role === 'system').map((m) => textOf(m.content))
  const rest = messages.filter((m) => m.role !== 'system').map((m) => textOf(m.content))
  return [...sys, ...rest].filter(Boolean).join('\n\n')
}

const runCodex = (prompt, model, signal) =>
  new Promise((resolve, reject) => {
    const dir = mkdtempSync(join(tmpdir(), 'fabric-codex-'))
    const out = join(dir, 'last.txt')
    const args = [
      'exec',
      '--ephemeral',
      '--skip-git-repo-check',
      '--ignore-user-config',
      '-s', 'read-only',
      '-C', dir,
      '-c', `model_reasoning_effort="${REASONING}"`,
      '-m', model,
      '-o', out,
      '-',
    ]
    // У CLI может быть дочерний процесс. На macOS останавливаем всю созданную группу.
    const detached = process.platform !== 'win32'
    const child = spawn(CODEX, args, { detached, stdio: ['pipe', 'ignore', 'ignore'] })
    const stop = () => {
      if (!child.pid || child.exitCode !== null || child.signalCode !== null) return
      if (detached) {
        try { process.kill(-child.pid, 'SIGKILL') } catch { child.kill('SIGKILL') }
      } else child.kill('SIGKILL')
    }
    let timedOut = false
    const timer = setTimeout(() => { timedOut = true; stop() }, TIMEOUT_MS)
    signal.addEventListener('abort', stop, { once: true })
    let failure
    child.on('error', (e) => { failure = new Error(`Не удалось запустить Codex CLI (${e.code}).`) })
    // Если процесс завершился до чтения запроса, EPIPE не должен остановить мост.
    child.stdin.on('error', (e) => { failure ??= new Error(`Ошибка передачи запроса (${e.code}).`) })
    child.on('close', (code) => {
      clearTimeout(timer)
      signal.removeEventListener('abort', stop)
      let answer = ''
      try {
        answer = readFileSync(out, 'utf8').trim()
      } catch {}
      try { rmSync(dir, { recursive: true, force: true }) } catch {
        console.error('Не удалось удалить рабочий каталог моста', dir)
      }
      if (timedOut) reject(new Error('Превышено время ожидания Codex CLI.'))
      else if (failure) reject(failure)
      else if (code === 0 && answer) resolve(answer)
      else reject(new Error(`Ответ Codex CLI не получен (${child.signalCode || code}).`))
    })

    child.stdin.end(prompt)
  })

const readBody = (req) =>
  new Promise((resolve, reject) => {
    let raw = ''
    req.setEncoding('utf8')
    req.on('data', (c) => (raw += c))
    req.on('end', () => resolve(raw))
    req.on('error', reject)
  })

const completion = (model, text) => ({
  id: `chatcmpl-codex-${Date.now()}`,
  object: 'chat.completion',
  created: Math.floor(Date.now() / 1000),
  model,
  choices: [{ index: 0, message: { role: 'assistant', content: text }, finish_reason: 'stop' }],
  usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 },
})

const streamChunks = (res, model, text) => {
  const base = { id: `chatcmpl-codex-${Date.now()}`, object: 'chat.completion.chunk', created: Math.floor(Date.now() / 1000), model }
  const send = (choice) => res.write(`data: ${JSON.stringify({ ...base, choices: [choice] })}\n\n`)
  res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive' })
  send({ index: 0, delta: { role: 'assistant', content: text }, finish_reason: null })
  send({ index: 0, delta: {}, finish_reason: 'stop' })
  res.write('data: [DONE]\n\n')
  res.end()
}

const json = (res, code, obj) => {
  res.writeHead(code, { 'Content-Type': 'application/json' })
  res.end(JSON.stringify(obj))
}

const server = http.createServer(async (req, res) => {
  const path = req.url.split('?')[0]

  if (req.method === 'GET' && path.endsWith('/models')) {
    return json(res, 200, {
      object: 'list',
      data: ADVERTISED.map((id) => ({ id, object: 'model', created: 0, owned_by: 'codex-cli' })),
    })
  }

  if (req.method === 'GET' && (path === '/' || path.endsWith('/health'))) {
    return json(res, 200, { status: 'ok', backend: 'codex exec', model: DEFAULT_MODEL })
  }

  if (req.method === 'POST' && path.endsWith('/chat/completions')) {
    const controller = new AbortController()
    res.once('close', () => controller.abort())
    try {
      const body = JSON.parse((await readBody(req)) || '{}')
      if (res.destroyed) return
      if (!Array.isArray(body?.messages) || body.messages.some(m => typeof m?.role !== 'string')) {
        return json(res, 400, { error: { message: 'Нужен массив сообщений с ролями.' } })
      }
      const model = body.model || DEFAULT_MODEL
      if (typeof model !== 'string' || !model.trim() || model.startsWith('-') || /[\0\r\n]/.test(model)) {
        return json(res, 400, { error: { message: 'Неверное имя модели.' } })
      }
      const prompt = flatten(body.messages)
      if (!prompt) return json(res, 400, { error: { message: 'Пустой запрос.' } })
      const text = await runCodex(prompt, model, controller.signal)
      if (res.destroyed) return
      return body.stream ? streamChunks(res, model, text) : json(res, 200, completion(model, text))
    } catch (e) {
      if (res.destroyed) return
      if (e instanceof SyntaxError) return json(res, 400, { error: { message: 'Некорректный JSON.' } })
      return json(res, 500, { error: { message: String(e.message || e), type: 'codex_bridge_error' } })
    }
  }

  json(res, 404, { error: { message: `неизвестный маршрут ${req.method} ${path}` } })
})

server.listen(PORT, HOST, () => {
  console.log(`fabric codex-bridge: http://${HOST}:${PORT}/v1  →  ${CODEX} exec (model=${DEFAULT_MODEL}, reasoning=${REASONING})`)
})
