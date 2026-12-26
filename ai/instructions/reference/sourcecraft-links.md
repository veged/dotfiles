# Ссылки SourceCraft

Основа веб-ссылки — `https://sourcecraft.dev/<org_slug>/<repo_slug>`. Не используй `git.sourcecraft.dev` и `api.sourcecraft.tech`.

* Ветка — `?rev=<branch>`. Кодируй `rev` для URL, например `codex/topic` → `codex%2Ftopic`
* Задача — `/issues/<номер>`, PR — `/pr/<номер>`, коммит — `/commit/<полный_sha>`
* Запуск — `/cicd/runs/<идентификатор_запуска>`, расписания — `/cicd/schedules`
* Списки — `/issues`, `/pr`, `/commits/?rev=<branch>`, `/branches`, `/tags`, `/releases`, `/cicd/runs`

Настройки расписаний — `.sourcecraft/ci.yaml`. Ссылку на конкретное расписание и другие неизвестные пути бери из интерфейса или ответа MCP, не угадывай. Для файлов и строк в экспертном ревью см. `assist-expert-review`.

Только в поле `url` инструмента Codex `attach_artifact` замени `/pr/<номер>` на `/pull/<номер>` и проверь через `list_artifacts`. Пользователю всегда давай `/pr/<номер>`.
