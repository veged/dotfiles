# Fabric через Codex CLI

Fabric передаёт запрос локальному мосту `codex-bridge.mjs` через `/v1/chat/completions`. Мост запускает `codex exec --ephemeral --ignore-user-config -s read-only` в отдельном каталоге и возвращает итоговый ответ. При входе в Codex через ChatGPT используется подписка этого аккаунта.

## Установка

Установи Codex CLI и выполни `codex login`. Команда `./install` ставит `fabric-ai` из `Brewfile`, создаёт ссылки в `~/.config/fabric/` и `~/.local/bin/`, затем запускает `./scripts/install-fabric`.

Обёртка `fabric` добавляет `--disable-responses-api`. В `~/.config/fabric/.env` должны быть выбраны `DEFAULT_VENDOR=OpenAI` и `OPENAI_API_BASE_URL=http://127.0.0.1:8123/v1`. Для локального моста достаточно заглушки `OPENAI_API_KEY=codex-bridge`. Существующий `.env` сохраняется, проверь адрес вручную, если раньше использовал другой сервер.

Установщик загружает отсутствующие шаблоны Fabric, проверяет настройки `launchd` и запускает службу `com.fabric.codex-bridge`. Повторный запуск оставляет работающую службу на месте, если пути и код моста не изменились.

## Работа с шаблонами

```sh
pbpaste | fabric -p summarize
fabric -p extract_ideas -y "{URL видео}" -g ru
echo "текст" | fabric -p analyze_claims
```

Список шаблонов показывает `fabric -l`, обновляет их `fabric -U`. Имя шаблона передавай через `-p`.

## Настройки

Модель из запроса имеет приоритет. Для одного запуска используй `fabric -m {модель} -p {шаблон}`, для постоянной настройки измени `DEFAULT_MODEL` в `.env`. Если модель не указана, мост берёт `CODEX_MODEL`.

| Переменная моста           | По умолчанию | Назначение                                   |
| -------------------------- | ------------ | -------------------------------------------- |
| `CODEX_MODEL`              | `gpt-5.5`    | Запасная модель                              |
| `CODEX_REASONING_EFFORT`   | `high`       | Уровень усилий                               |
| `CODEX_TIMEOUT_MS`         | `300000`     | Предел времени одного вызова в миллисекундах |
| `FABRIC_CODEX_BRIDGE_HOST` | `127.0.0.1`  | Локальный адрес                              |
| `FABRIC_CODEX_BRIDGE_PORT` | `8123`       | Порт сервиса                                 |

Для службы задавай переменные в `EnvironmentVariables` в `scripts/install-fabric` и повтори установку. При смене порта обнови также `OPENAI_API_BASE_URL`. Мост не проверяет подлинность клиентов, оставь доступ локальным.

## Проверка и управление

```sh
./scripts/install-fabric
xh --timeout 5 http://127.0.0.1:8123/health
launchctl print gui/$(id -u)/com.fabric.codex-bridge
launchctl kickstart -k gui/$(id -u)/com.fabric.codex-bridge
launchctl bootout gui/$(id -u)/com.fabric.codex-bridge
```

Первая команда синхронизирует установку. `/health` проверяет сам мост без запроса к модели. Команды `launchctl` показывают состояние, перезапускают и выгружают службу соответственно. Журнал находится в `~/.config/fabric/codex-bridge.log`.

## Ограничения

Каждый вызов запускает отдельный процесс Codex со своим системным контекстом. Фактический расход зависит от версии клиента и запроса. Для `--session` мост объединяет историю в один текст. Потоковый ответ начинается после завершения Codex. При разрыве соединения или превышении времени ожидания мост останавливает запрос.
