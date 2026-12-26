import assert from 'node:assert/strict'
import { EventEmitter } from 'node:events'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import http from 'node:http'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { Readable } from 'node:stream'
import { after, test } from 'node:test'

const root = mkdtempSync(join(tmpdir(), 'fabric-check-'))
const binary = join(root, 'codex')
writeFileSync(binary, `#!/usr/bin/env node
const { writeFileSync } = require('node:fs')
const output = process.argv[process.argv.indexOf('-o') + 1]
if (process.argv.includes('quit')) process.exit(1)
if (process.argv.includes('error')) {
  process.stderr.write('private-test-input')
  process.exitCode = 7
}
let input = ''
process.stdin.setEncoding('utf8')
process.stdin.on('data', chunk => { input += chunk })
process.stdin.on('end', () => {
  if (input === 'wait') setTimeout(() => {}, 4000)
  else writeFileSync(output, input)
})
`, { mode: 0o700 })
after(() => rmSync(root, { recursive: true, force: true }))

// Перехватываем обработчик HTTP без открытия порта и без настоящего Codex.
const createServer = http.createServer
let handle
http.createServer = callback => {
  handle = callback
  return { listen() {} }
}
process.env.CODEX_BIN = binary
process.env.CODEX_TIMEOUT_MS = '1500'
await import('../../fabric/codex-bridge.mjs')
http.createServer = createServer

async function request(data, options = {}) {
  const bytes = Buffer.from(typeof data === 'string' ? data : JSON.stringify(data))
  const chunks = options.split ? Array.from(bytes, b => Buffer.from([b])) : [bytes]
  const req = Object.assign(Readable.from(chunks), {
    method: 'POST', url: '/v1/chat/completions', headers: {},
  })
  const res = Object.assign(new EventEmitter(), {
    writeHead(status) { this.status = status },
    end(body) { this.body = JSON.parse(body); this.writableEnded = true },
  })
  const pending = handle(req, res)
  if (options.disconnect) setTimeout(() => { res.destroyed = true; res.emit('close') }, 80)
  await pending
  return res
}

test('Сохраняет кириллицу и эмодзи на стыках сетевых блоков', async () => {
  const text = 'Проверка ёжика 🦔'
  const res = await request({ messages: [{ role: 'user', content: text }] }, { split: true })
  assert.equal(res.status, 200)
  assert.equal(res.body.choices[0].message.content, text)
})

test('Отклоняет неверный ввод до вызова Codex', async () => {
  for (const data of ['{', { messages: {} }, { messages: [] }, { messages: [null] },
    { messages: [{ role: 'user', content: 'текст' }], model: '--help' }]) {
    assert.equal((await request(data)).status, 400)
  }
})

test('После отключения клиента останавливает запрос без отправки ответа', async () => {
  const res = await request({ messages: [{ role: 'user', content: 'wait' }] }, { disconnect: true })
  assert.equal(res.status, undefined)
})

test('Ранний выход процесса не обрывает работу моста', async () => {
  const res = await request({ model: 'quit', messages: [{role: 'user', content: 'x'.repeat(1_000_000)}] })
  assert.equal(res.status, 500)
})

test('Диагностика передаёт код ошибки без содержимого запроса', async () => {
  const res = await request({ model: 'error', messages: [{ role: 'user', content: 'текст' }] })
  assert.equal(res.status, 500)
  assert.match(res.body.error.message, /7/)
  assert.doesNotMatch(res.body.error.message, /private-test-input/)
})
