import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import test from 'node:test'

const cli = fileURLToPath(new URL('./cli.mjs', import.meta.url)),
  run = (args, input = '') => spawnSync(process.execPath, [cli, ...args], {
    input,
    encoding: 'utf8',
    timeout: 5000,
  })

test('команда преобразует stdin и сохраняет переводы строк', () => {
  const result = run([], 'О чём поговорим\nПрактика - это критерий.\n')

  assert.equal(result.status, 0, result.stderr)
  assert.equal(result.stderr, '')
  assert.equal(result.stdout, 'О\u00a0чём поговорим\nПрактика\u00a0— это критерий.\n')
})

test('команда поддерживает compact и не добавляет перевод строки', () => {
  const result = run(['--compact'], 'после подсказок в блоке')

  assert.equal(result.status, 0, result.stderr)
  assert.equal(result.stdout, 'после подсказок в\u00a0блоке')
})

test('пустой ввод остаётся пустым', () => {
  const result = run([])

  assert.equal(result.status, 0, result.stderr)
  assert.equal(result.stdout, '')
})

test('справка описывает режим compact', () => {
  const result = run(['--help'])

  assert.equal(result.status, 0, result.stderr)
  assert.match(result.stdout, /--compact/)
})

test('неизвестный аргумент завершает команду с ошибкой без вывода текста', () => {
  const result = run(['--unknown'], 'в команде')

  assert.equal(result.status, 1)
  assert.equal(result.stdout, '')
  assert.match(result.stderr, /Неизвестный аргумент/)
})
