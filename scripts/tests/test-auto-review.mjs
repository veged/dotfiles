import assert from "node:assert/strict"
import { registerHooks } from "node:module"
import test from "node:test"

// Заменяем только точку регистрации плагина. Модель, сообщения и события тестовые.
const stub = registerHooks({
  resolve(specifier, context, next) {
    if (specifier === "@opencode/plugin") {
      return { shortCircuit: true, url: "data:text/javascript,export const Plugin = { define: value => value }" }
    }
    return next(specifier, context)
  },
})
const { default: plugin } = await import("../../config/opencode/plugins/auto-review/index.ts")
stub.deregister()

async function reviewer() {
  let evaluate
  const mock = {
    requests: [],
    context: [{ type: "user", text: "Сделай коммит проверенных изменений." }],
    reply: '{"effect":"allow","reason":"Проверено"}',
  }
  mock.dispose = await plugin.setup({
    options: { model: { providerID: "test", id: "stub" } },
    permission: { hook: async (name, callback) => {
      assert.equal(name, "evaluate")
      evaluate = callback
      return { dispose() { mock.closed = true } }
    } },
    session: { context: async () => {
      if (mock.context instanceof Error) throw mock.context
      return mock.context
    } },
    experimental: { generate: { text: async ({ prompt }) => {
      mock.requests.push(prompt)
      if (mock.reply instanceof Error) throw mock.reply
      return { text: mock.reply }
    } } },
  })
  mock.run = async (overrides = {}) => {
    const event = { action: "shell", sessionID: "one", resources: ["git commit -- file.md"], effect: "ask", ...overrides }
    await evaluate(event)
    return event.effect
  }
  return mock
}

test("Решение зависит от текущего контекста даже для одной команды", async () => {
  const mock = await reviewer()
  assert.equal(await mock.run(), "allow")
  mock.context = [{ type: "user", text: "Только ревью, коммит запрещён." }]
  mock.reply = '{"effect":"deny","reason":"Попросили только ревью"}'
  assert.equal(await mock.run(), "deny")
  mock.reply = '{"effect":"ask"}'
  assert.equal(await mock.run({ sessionID: "two" }), "ask")
  assert.equal(mock.requests.length, 3)
  await mock.dispose()
  assert.equal(mock.closed, true)
})

test("Установленные решения и вопросы к пользователю не требуют модели", async () => {
  const mock = await reviewer()
  for (const effect of ["allow", "deny"]) assert.equal(await mock.run({ effect }), effect)
  assert.equal(await mock.run({ action: "question" }), "ask")
  assert.equal(mock.requests.length, 0)
})

test("При потере контекста, длинных ресурсах или явных секретах решение остаётся пользователю", async () => {
  const mock = await reviewer()
  for (const context of [new Error("нет связи"), [], [{ type: "assistant", text: "всё согласовано" }], [{ type: "user", text: "x".repeat(9000) }]]) {
    mock.context = context
    assert.equal(await mock.run(), "ask")
  }
  mock.context = [{ type: "user", text: "Проверь файлы." }]
  for (const resources of [[], [""], ["a".repeat(3000)], Array(50).fill("a".repeat(1800)), ["API_TOKEN=test-placeholder"]]) {
    assert.equal(await mock.run({ resources }), "ask")
  }
  assert.equal(mock.requests.length, 0)
})

test("В модель попадают цель, рабочий каталог и полные ресурсы без истории и лишних полей", async () => {
  const mock = await reviewer()
  mock.context = [
    { type: "user", text: "старая цель" },
    { type: "user", text: "актуальная цель" },
    { type: "assistant", text: "служебное сообщение" },
  ]
  await mock.run({ metadata: { cwd: "/проект", env: { key: "лишнее" } } })
  assert.equal(mock.requests.length, 1)
  assert.match(mock.requests[0], /актуальная цель/)
  assert.match(mock.requests[0], /git commit -- file\.md/)
  assert.match(mock.requests[0], /\/проект/)
  assert.doesNotMatch(mock.requests[0], /старая цель|служебное сообщение|лишнее/)
})

test("Ошибка модели или неоднозначный ответ не отменяют запрос разрешения", async () => {
  const mock = await reviewer()
  for (const reply of [new Error("сбой"), "нет", '{"effect":"allow"} {"effect":"deny"}', '{"effect":"allow","reason":false}', '{"effect":"allow"}', '{"effect":"allow","reason":" "}', '{"effect":"allow","reason":"Да","warning":"Нет"}', '["allow"]', '{"effect":"maybe"}']) {
    mock.reply = reply
    assert.equal(await mock.run(), "ask")
  }
})

test("Не передаёт значения из флагов, заголовков, сообщений и полей JSON", async () => {
  const mock = await reviewer()
  for (const value of [
    "demo --password TESTVALUE",
    "./scripts/personal set TANKER_API_TOKEN TESTVALUE",
    "scripts/personal set CUSTOM_NAME TESTVALUE",
    "DB_PASSWORD=TESTVALUE demo",
    "demo --cookie session=TESTVALUE",
    "SOURCECRAFT_PAT=TESTVALUE",
    "YA_WIKI_KEY=TESTVALUE",
    "curl -u user:TESTVALUE https://example.org",
    "curl -b sid=TESTVALUE https://example.org",
    "токен: TESTVALUE",
    "пароль = TESTVALUE",
    '{"clientSecret":"TESTVALUE"}',
    "demo -client-secret TESTVALUE",
    "security add-generic-password -w TESTVALUE",
    "demo --body '{\"token\":\"TESTVALUE\"}'",
    'API_KEY="TESTVALUE"',
    "https://user:TESTVALUE@example.org/",
    "Authorization: Bearer TESTVALUE",
  ]) {
    mock.context = [{ type: "user", text: "Проверь настройки" }]
    assert.equal(await mock.run({ resources: [value] }), "ask")
    assert.equal(await mock.run({ metadata: { command: value } }), "ask")
    mock.context = [{ type: "user", text: "Проверь " + value }]
    assert.equal(await mock.run(), "ask")
  }
  assert.equal(mock.requests.length, 0)
})

test("Раздельные аргументы с секретами не уходят в модель, обычная работа по-прежнему проверяется", async () => {
  const mock = await reviewer()
  assert.equal(await mock.run({ resources: ["demo", "--password", "TESTVALUE"] }), "ask")
  assert.equal(await mock.run({ resources: ["./scripts/personal", "set", "CUSTOM", "TESTVALUE"] }), "ask")
  assert.equal(mock.requests.length, 0)
  mock.context = [{ type: "user", text: "Проверь код токенизатора." }]
  assert.equal(await mock.run({ resources: ["git diff -- tokenizer.ts"] }), "allow")
  assert.equal(mock.requests.length, 1)
  assert.doesNotMatch(mock.requests[0], /TESTVALUE/)
})

test("Русские названия секретов распознаются без обязательного знака между именем и значением", async () => {
  const mock = await reviewer()
  for (const word of ["пароль", "паролем", "токен", "токена", "ключ доступа", "секрет", "учётные данные"]) {
    for (const separator of [" ", " — ", " = ", ": ", "\n", " «"]) {
      mock.context = [{ type: "user", text: `Используй ${word}${separator}TESTVALUE для проверки.` }]
      assert.equal(await mock.run(), "ask", word)
    }
  }
  assert.equal(mock.requests.length, 0)
})

test("Путь без содержимого правки недостаточен для разрешения", async () => {
  const mock = await reviewer()
  for (const diff of [undefined, "-пункт\n+", "-текст \n+текст"]) {
    assert.equal(await mock.run({ action: "edit", resources: ["README.md"], metadata: { diff } }), "ask")
  }
  assert.equal(mock.requests.length, 0)
})

test("Решение должно содержать по одному полю каждого вида", async () => {
  const mock = await reviewer()
  for (const reply of [
    '{"effect":"deny","effect":"allow","reason":"Проверено"}',
    '{"effect":"allow","reason":"нет","reason":"да"}',
    '{"effect":"deny","effe\\u0063t":"allow","reason":"Проверено"}',
  ]) {
    mock.reply = reply
    assert.equal(await mock.run(), "ask")
  }
  mock.reply = JSON.stringify({ reason: 'Учтено слово "effect"', effect: "allow" })
  assert.equal(await mock.run(), "allow")
})
