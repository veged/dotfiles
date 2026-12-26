# Маршрутизация задач и хостингов

Выбирай систему по явному URL или названию продукта. Слова «задача», «тикет», `issue`, «эпик», «трекер» сами по себе систему не определяют.

* `sourcecraft.dev` или SourceCraft — только `mcp__sourcecraft__*` для задач, PR, комментариев, меток и связей.
* `st.yandex-team.ru`, Yandex Tracker или TQL — навык `tracker` и его `scripts/tracker-cli.sh`.
* `wiki.yandex-team.ru` или Yandex Wiki — навык `wiki` и его `scripts/wiki-cli.sh`.
* `github.com` или GitHub — `gh` или GitHub MCP.

Перед составлением или проверкой ссылок SourceCraft прочитай `~/.agents/instructions/reference/sourcecraft-links.md`. Для PR используй `/pr/<номер>`. Исключение для `attach_artifact` описано в справке.

В Codex вызывай Wiki и Tracker разово, без постоянных MCP-серверов и фоновых команд. Если навыка недостаточно, используй `ya tool mcp connect wiki` или `ya tool mcp connect tracker_mcp`. Сначала проверь схему через `--list`, затем вызови `--tool <имя>` один раз.

Для остальных систем при недоступности указанного нативного инструмента сообщи об этом. Не обходи ограничение через другой трекер, веб-интерфейс или CLI.
