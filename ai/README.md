# Архитектура AI-конфигов

`~/dotfiles` — канонический источник AI-конфигурации. Рабочие артефакты раскладываются в домашний каталог.

## Канонический слой

* `ai/instructions/*` — общие Markdown-инструкции
* `ai/skills/*` + `ai/skills/skills.json` — локальные skill-пакеты и внешние зависимости, см. [`skills/README.md`](skills/README.md)
* `ai/plugins/plugins.json` — реестр составных AI-пакетов, см. [`plugins/README.md`](plugins/README.md)
* `ai/mcp.json` — реестр MCP-серверов в формате `server-name → { enabled, transport, command/url, install, clients }` для Codex, Cursor, Claude и OpenCode. В `clients` Codex и Claude принимают `enabled` (перекрывает общий флаг), Codex — `tool_approvals`, Claude — `allow_tools`, Cursor — `type`, `timeout`, `disabledTools`, `alwaysAllow`, OpenCode — `enabled`, `type`, `timeout`
* `claude/.settings.template.json`, `codex/.config.template.toml`, `config/opencode/.opencode.template.jsonc` — шаблоны non-MCP настроек клиентов. Шаблон OpenCode написан в native V2-форме (`providers`, `mcp.servers`, `plugins`), его `instructions`, `agents.title.system`, `permissions` и `mcp` генерируются
* `config/opencode/plugins/auto-review/` — локальный плагин OpenCode: разбирает вопросы разрешений (`ask`) дешёвой моделью и разрешает, блокирует или оставляет пользователю

Удалённый Git-источник фиксируется полным commit SHA прямо в locator:
`owner/repo#<sha>` или `owner/repo#<sha>:path/to/subdirectory`. Часть после
двоеточия использует семантику Git `revision:path`. Плавающие ветки и теги
оркестратор разрешает до записи в реестр.
Локальные источники навыков и плагинов задаются явным путём: `~/...`, `/...`, `./...` или `../...`.

## AI-инструкции

`ai/instructions/*.md` — source of truth для общих AI-инструкций.
Instruction id — это filename без `.md`; projected files используют то же filename под `~/.agents/instructions/`.
Проекции Claude, Codex, Cursor и OpenCode генерируются из одного набора Markdown-файлов в детерминированном порядке имён. Правило `chat-titles.md` дополнительно попадает в системный промпт скрытого агента `title` OpenCode (`agents.title.system`): заголовки сессий OpenCode строит этот агент, а не основная сессия. Cursor получает локальное глобальное правило `~/.cursor/rules/dotfiles.mdc` с `alwaysApply: true` и полным общим текстом. Ссылка на файл внутри правила не подставляет его содержимое в контекст автоматически, поэтому обязательные инструкции включены в генерируемое тело ([документация Cursor](https://cursor.com/help/customization/rules)).

Если нужен явный текстовый триггер внутри instruction-слоя, выноси его в отдельный файл `ai/instructions/*-activation.md`, а не в доменный документ. Это уменьшает prompt-шум, даёт отдельный instruction id и упрощает независимые правки правил и активации.

Если нужен настоящий Codex slash-command вида `/name`, не клади его в `ai/instructions/`. Делай локальный plugin root с `commands/*.toml` и регистрируй plugin в `ai/plugins/plugins.json`.

После добавления, удаления, переименования или редактирования файлов инструкций запускай `./scripts/install-mcp --instructions-only`, затем `./scripts/install-mcp --check-instructions`. Эти режимы не загружают персональные секреты и не пересобирают настройки моделей, навыков, плагинов и MCP. `--sync-only` и `--check` по-прежнему синхронизируют и проверяют весь набор конфигураций. `--check` проверяет все проекции и рабочие файлы до конца и печатает итог по всем неудачам, файлы Claude сравнивает как JSON: их переписывает само приложение.

## Рабочие каталоги

* `~/.agents/instructions` — projected Markdown-инструкции
* `~/.agents/skills` — единственный source of truth общих навыков
* `~/.agents/plugins/marketplace.json` — локальный каталог плагинов Codex
* `~/.agents/plugins/dotfiles-local/` — общая Claude/Cursor-проекция составных пакетов
* `~/.claude/skills`, `~/.codex/skills`, `~/.cursor/skills` — assistant-specific discovery-слои, symlink-и на `~/.agents/skills`
* `~/.codex/plugins/dotfiles-local/*` — локальные bundle-ы плагинов Codex
* `~/.config/opencode/skills/<пакет>/<навык>` и `~/.config/opencode/commands/<пакет>/<команда>.md` — проекция пакетов для OpenCode: навыки и Markdown-команды симлинками на копию Claude, TOML-команды — обёрткой, которая читает исходный TOML. Команды вызываются как `/presentation-craft/slide`
* `~/.claude/CLAUDE.md` — тонкая обёртка, импортирующая общий слой
* `~/.cursor/rules/dotfiles.mdc` — генерируемая проекция общего слоя для Cursor
* live MCP-конфиги (`~/.claude/settings.json`, `~/.codex/config.toml`, `~/.cursor/mcp.json`, `~/.config/opencode/opencode.jsonc`) — generated outputs. Персональные значения приходят из env или системного хранилища через `./scripts/personal`; `ELIZA_TOKEN` обновляется из OAuth client credentials в shell-профиле
* `~/.claude.json` — рабочее состояние Claude Code, в репозитории не канонизируется
* `~/.codex/config.toml` частично принадлежит приложению Codex: корневые ключи и таблицы, которых нет в шаблоне, реестре MCP и локальных плагинах (`node_repl`, связки `@openai-*`, доверие проектов, `desktop`), `install-mcp` переносит при синхронизации как есть, а `--check` сравнивает этот файл без учёта порядка и комментариев. Таблицу, убранную из шаблона, нужно удалить из живого файла вручную. `model` и `model_reasoning_effort` приложение меняет само: шаблон задаёт значения первой установки, при синхронизации выигрывает живое значение
* `~/.config/opencode/opencode.jsonc` — конфигурация OpenCode V2. Установщик переносит разрешения из `permissions.allow` шаблона Claude. Правило `Bash(x:*)` разрешает `shell "x *"`, `Read(//p/**)` — `external_directory` и `read` для `/p/*`, а `WebFetch(domain:d)` — `webfetch` для `https://d` и `https://d/*` без поддоменов. Остальные запросы `shell`, `external_directory` и `webfetch` получают статус `ask` и передаются плагину автоматической проверки. Правки внутри проекта разрешены

## Скрипты

* `./scripts/install-skills` — синхронизирует `~/.agents/skills` и publish-ит его в discovery-слои
* `./scripts/install-plugins` — инвентаризирует полные source tree и строит проекции для Codex, Claude Code, Cursor и OpenCode
* `./scripts/install-mcp` — ставит локальные MCP runtime-ы и материализует live-конфиги
* `./scripts/install-blender-extensions` — ставит в Blender дополнение MCP, парное серверу `blender` из `ai/mcp.json`, включает нужный ему сетевой доступ (`use_online_access`) и ставит MPFB из официального каталога расширений. Сам `userpref.blend` в репозитории не хранится: это двоичный файл со всеми настройками Blender
* `./scripts/bootstrap-agent-skills` — projection `~/.agents/skills → ~/.claude/skills, ~/.codex/skills, ~/.cursor/skills`, вызывается из `install-skills`, напрямую обычно не нужен

Все три `install-*` принимают `--update` для перетяжки внешних источников. `--force` оставлен алиасом.

## Общие инструкции

Если инструмент поддерживает проектный формат — предпочтителен `AGENTS.md`. Если ожидает собственный файл (`CLAUDE.md` и т.п.), лучше делать тонкую обёртку над общим слоем, а не дублировать текст.
