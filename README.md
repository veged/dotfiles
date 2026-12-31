# dotfiles

Персональные `dotfiles` для macOS.

## Быстрый старт

```bash
git clone --recursive https://github.com/veged/dotfiles.git ~/dotfiles
cd ~/dotfiles
./scripts/personal setup
./install
```

Для локального моста Fabric заранее установи Codex CLI и выполни `codex login`. Для сборки настроек нужен Python 3.11 или новее из `Brewfile`.

`install` запускает [Dotbot](https://github.com/anishathalye/dotbot).

* Создаёт симлинки конфигов в `~/.config/` и `~/`
* Ставит пакеты через Homebrew из `Brewfile`
* Запускает синхронизацию навыков, плагинов и MCP, настраивает remark, OpenSpec, расширения Blender и [мост Fabric](fabric/README.md)

## Персонализация

Для установки на другой машине задай свои учётные данные.

| Значение                             | Где искать                        | Что сделать                                                                                      |
| ------------------------------------ | --------------------------------- | ------------------------------------------------------------------------------------------------ |
| Обязательные персональные переменные | `personal.required`               | Заполнить через `./scripts/personal setup`.                                                      |
| Сервисные токены                     | `personal.required.yandex-tokens` | Выполнить `./scripts/yandex-tokens sync`, отдельно задать `DATALENS_TOKEN` и `TANKER_API_TOKEN`. |
| URL форка                            | `README.md`                       | Если публикуешь свой форк, заменить команду `git clone`.                                         |

В `personal.required` хранятся только имена. `scripts/personal` берёт значения из окружения, затем из Связки ключей macOS или через `secret-tool`. Не добавляй сами значения в Git.

```bash
./scripts/personal setup
./scripts/personal check
./scripts/personal set GIT_EMAIL
./scripts/personal unset SOURCECRAFT_PAT
./scripts/personal set YANDEX_TOKENS_MULTITOOL_CLIENT_SECRET
./scripts/personal set YANDEX_TOKENS_MCP_STORE_CLIENT_SECRET
./scripts/yandex-tokens sync
./scripts/yandex-tokens manual
./scripts/personal set TANKER_API_TOKEN
./scripts/yandex-tokens check
```

Перед первым `sync` сохрани оба секрета клиентов OAuth через `personal set`. Оболочка не загружает их при каждом запуске. Для `DATALENS_TOKEN` используй `./scripts/yandex-tokens manual`, для `TANKER_API_TOKEN` — `./scripts/personal set TANKER_API_TOKEN`. Перенести уже экспортированные значения можно один раз командой `./scripts/yandex-tokens import-current`.

Для проверки оставшихся жёстко прошитых личных маркеров:

```bash
ug -n -I --hidden 'OLD_NAME|OLD_EMAIL|OLD_TOKEN_FRAGMENT' README.md home ai codex config scripts
```

При первом запуске без токена ELIZA оболочка ждёт ответа `ya` до 20 секунд. С сохранённым токеном обновление идёт в фоне. Подробности о [настройках клиентов и проверке без записи](ai/README.md).

## Состав

| Путь                              | Куда попадает                    | Что настраивает                                                     |
| --------------------------------- | -------------------------------- | ------------------------------------------------------------------- |
| `install`                         | —                                | Точка входа для Dotbot                                              |
| `install.conf.yaml`               | —                                | Симлинки, запуск Homebrew и установщиков                            |
| `Brewfile`                        | Homebrew                         | Утилиты, приложения, шрифты, источники пакетов и расширения VS Code |
| `home/*`                          | `~/.*`                           | Zsh, Git, ripgrep и профиль оболочки                                |
| `config/*`                        | `~/.config/*`                    | Neovim, Kitty, Ghostty и OpenCode                                   |
| `ai/*`                            | `~/.agents/` и каталоги клиентов | Инструкции, навыки, плагины и реестр MCP                            |
| `claude/*`                        | `~/.claude/`                     | Импорт инструкций и шаблон настроек Claude                          |
| `codex/*`                         | `~/.codex/`                      | Инструкции, обработчики событий и шаблон настроек Codex             |
| `personal.required`               | Хранилище секретов               | Имена персональных переменных                                       |
| `personal.required.yandex-tokens` | Хранилище секретов               | Имена сервисных токенов для `scripts/yandex-tokens`                 |
| `scripts/*`                       | —                                | Установка и синхронизация настроек                                  |
| `tools/typography/`               | `~/.local/bin`, `~/.local/share` | Базовая типографика русского текста и HTML                          |

Чтобы добавить новый конфигурационный файл, обычно достаточно положить его в нужную папку.

## CLI-инструменты

Часть стандартных утилит здесь заменена на более удобные аналоги:

| Классика       | Замена   | Зачем                                |
| -------------- | -------- | ------------------------------------ |
| `grep`         | `ugrep`  | Нечёткий поиск и булевы запросы      |
| `find`         | `fd`     | Параллелизм и простой синтаксис      |
| `sed`          | `sd`     | Предпросмотр и литеральные замены    |
| `cat`          | `bat`    | Подсветка синтаксиса                 |
| `ls`           | `eza`    | Деревья каталогов и статус Git       |
| `cd`           | `zoxide` | Быстрая навигация по истории         |
| `awk` для JSON | `jq`     | Работа с JSON без лишних пайпов      |
| —              | `yq`     | Работа с YAML, JSON, XML, CSV и TOML |

## Типографика текста

В чате вызови [`$typography`](ai/skills/typography/SKILL.md) для базовой типографики или [`$editorial`](ai/skills/editorial/SKILL.md) для полной вычитки. Оба навыка используют [`tools/typography`](tools/typography/README.md). Для скриптов доступны команда `typography`, функция `typographText` для строк и `typographElement` для HTML.

## Особенности `zsh`

* автодополнение через `fzf-tab` с предпросмотром файлов
* синхронизация светлой и тёмной темы с macOS
* VCS-алиасы `st`, `di`, `ci`, `co`, `pu`, `up` для Git и Arc
* удобные клавиши для навигации по строке и работы с буфером обмена

## AI-конфиги

[Настройки ассистентов](ai/README.md) хранятся в `ai/`. `./install` размещает инструкции, [навыки](ai/skills/README.md) и [плагины](ai/plugins/README.md) в общем каталоге и каталогах клиентов.

## Для AI-ассистентов

При работе с этим репозиторием важно помнить несколько вещей:

* общение ведётся на русском языке
* код и конфиги пишутся на английском
* предпочтительны современные CLI-инструменты: `fd`, `eza`, `bat`, `sd`, `jq`, `yq`
* основная оболочка — `zsh` с `antidote`
* основной редактор — `neovim` с конфигурацией на Lua
* основная тема — Catppuccin с автопереключением по системной теме macOS

Порядок установки новых компонентов в этом репозитории описан в [AGENTS.md](AGENTS.md). Общие инструкции для всех проектов собираются из [ai/instructions/](ai/instructions/).

## Лицензия

Свободно для использования и адаптации.
