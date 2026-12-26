"""Проверка и публикация пяти настроек MCP. Python 3.11+, только стандартная библиотека."""

import datetime
import json
import math
import os
import re
import stat
import sys
import tempfile
import tomllib
from contextlib import ExitStack
from pathlib import Path


TARGETS = {
    "cursor": ".cursor/mcp.json",
    "settings": ".claude/settings.json",
    "codex": ".codex/config.toml",
    "opencode": ".config/opencode/opencode.jsonc",
    "servers": ".claude.json",
}


class ConfigError(Exception):
    """Только статическая диагностика. Ошибки парсеров могут содержать значения."""


def json_object(raw):
    def unique(pairs):
        obj = dict(pairs)
        if len(obj) != len(pairs):
            raise ConfigError("повторяющиеся ключи JSON")
        return obj

    def invalid(_):
        raise ConfigError("недопустимое число JSON")

    obj = json.loads(raw, object_pairs_hook=unique, parse_constant=invalid)
    if not isinstance(obj, dict):
        raise ConfigError("ожидается один объект JSON")
    return obj


def same(a, b):
    # Например, True == 1 в Python, но это разные настройки.
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    return a == b or (isinstance(a, float) and math.isnan(a) and math.isnan(b))


def quoted(text):
    return json.dumps(text, ensure_ascii=False).replace("\x7f", "\\u007f")


def toml_key(name):
    return name if re.fullmatch(r"[a-zA-Z0-9_-]+", name) else quoted(name)


def toml_value(value):
    if isinstance(value, dict):
        return "{" + ", ".join(f"{toml_key(k)} = {toml_value(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "[" + ", ".join(map(toml_value, value)) + "]"
    if isinstance(value, (datetime.date, datetime.time)):
        return value.isoformat()
    if isinstance(value, float):
        return repr(value)
    return quoted(value)


def toml_sections(table, path=(), array=False):
    """Таблицы выводятся после значений. Результат обязательно сверяем через tomllib."""
    values, children = [], []
    for key, value in table.items():
        child = (*path, toml_key(key))
        if isinstance(value, dict):
            children.extend(toml_sections(value, child))
        elif isinstance(value, list) and value and all(isinstance(item, dict) for item in value):
            for item in value:
                children.extend(toml_sections(item, child, array=True))
        else:
            values.append(f"{toml_key(key)} = {toml_value(value)}")
    if path and (values or not children or array):
        header = "[" + ".".join(path) + "]"
        values.insert(0, f"[{header}]" if array else header)
    if values:
        yield "\n".join(values)
    yield from children


def codex_servers(manifest):
    servers = {}
    for name, server in manifest.items():
        if not server["active"]["codex"]:
            continue
        if server["transport"] == "local":
            config = {"command": server["command"]}
            if server.get("args"):
                config["args"] = server["args"]
        elif server["transport"] == "remote":
            config = {"url": server["url"]}
            if server.get("auth", {}).get("type") == "bearer_env":
                config["bearer_token_env_var"] = server["auth"]["env"]
        else:
            raise ConfigError("неизвестный транспорт MCP")
        approvals = server.get("clients", {}).get("codex", {}).get("tool_approvals", {})
        if approvals:
            config["tools"] = {tool: {"approval_mode": mode} for tool, mode in approvals.items()}
        servers[name] = config
    return servers


def skill_id(item):
    keys = [key for key in ("name", "path") if key in item]
    if len(keys) != 1 or not isinstance(item[keys[0]], str):
        raise ConfigError("невозможно однозначно сопоставить skills.config по name или path")
    return keys[0], item[keys[0]]


def merge_defaults(live, defaults, path=()):
    if path == ("skills", "config"):
        # Управляем только перечисленными в шаблоне навыками.
        indexed = {skill_id(item): item for item in live}
        if len(indexed) != len(live):
            raise ConfigError("повторяющиеся записи skills.config")
        items = [merge_defaults(indexed.pop(skill_id(item), {}), item) for item in defaults]
        return items + list(indexed.values())
    if not isinstance(defaults, dict):
        if isinstance(live, dict) or (isinstance(live, list) and any(isinstance(v, dict) for v in live)):
            raise ConfigError("нельзя заменить пользовательскую таблицу значением шаблона")
        return defaults
    if not isinstance(live, dict):
        raise ConfigError("несовместимые типы таблицы TOML")
    merged = dict(live)
    for key, value in defaults.items():
        if key in live:
            value = merge_defaults(live[key], value, (*path, key))
        merged[key] = value
    return merged


def app_content(current, manifest, defaults):
    # Удаляем устаревшие записи отключённых серверов и локальных плагинов.
    # У активных серверов заменяем параметры подключения и права из реестра.
    extra = dict(current)
    if "mcp_servers" in current:
        servers = extra["mcp_servers"] = dict(current["mcp_servers"])
        for name in manifest:
            if name not in servers:
                continue
            old = servers.pop(name)
            if name in defaults.get("mcp_servers", {}):
                managed = {"enabled", "command", "args", "url", "bearer_token_env_var", "tools"}
                extra_params = {k: v for k, v in old.items() if k not in managed}
                new = defaults["mcp_servers"][name]
                same_target = (old.get("url") == new.get("url")
                               and old.get("command") == new.get("command")
                               and old.get("args", []) == new.get("args", []))
                # Не переносим авторизацию и окружение другому получателю.
                # Неизвестные поля при смене подключения тоже требуют разбора.
                if not same_target and extra_params.keys() - {"startup_timeout_sec", "startup_timeout_ms", "tool_timeout_sec"}:
                    raise ConfigError("изменилось подключение MCP, проверьте дополнительные параметры сервера")
                servers[name] = extra_params
    if "plugins" in current:
        extra["plugins"] = {
            name: value for name, value in current["plugins"].items()
            if not name.endswith("@dotfiles-local") or name in defaults.get("plugins", {})
        }
    return extra


def codex_config(raw, work, template, plugins, home):
    current = tomllib.loads(raw.decode()) if raw is not None else {}
    manifest = json_object((work / "manifest").read_bytes())
    local = {f"{name}@dotfiles-local": {"enabled": True} for name in json_object(plugins.read_bytes())}
    text = template.read_text(encoding="utf-8").replace("$HOME", quoted(home)[1:-1])
    for marker, fragment in [
        ("# __DOTFILES_PLUGINS__", {"plugins": local} if local else {}),
        ("# __MCP_SERVERS__", {"mcp_servers": codex_servers(manifest)}),
    ]:
        lines = text.split("\n")
        if lines.count(marker) != 1:
            raise ConfigError("неверное число маркеров в шаблоне Codex")
        lines[lines.index(marker)] = "\n\n".join(toml_sections(fragment))
        text = "\n".join(lines)

    generated = tomllib.loads(text)
    defaults = dict(generated)
    for key in ("model", "model_reasoning_effort"):
        if key in current:
            defaults[key] = current[key]
    merged = merge_defaults(app_content(current, manifest, defaults), defaults)
    if raw is not None and same(current, merged):
        return raw
    if not same(merged, generated):
        text = "\n\n".join(toml_sections(merged)) + "\n"
        if not same(merged, tomllib.loads(text)):
            raise ConfigError("невозможно перенести все значения TOML без потерь")
    return text.encode()


def json_config(name, raw, work, check):
    live = json_object(raw) if raw is not None else {}
    rendered = (work / name).read_bytes()
    host = os.environ.get("ELIZA_API_HOST")
    if name == "opencode" and host:
        rendered = rendered.replace(b"ELIZA_API_HOST", quoted(host)[1:-1].encode())
    expected = json_object(rendered)
    if name == "servers":
        if same(live.get("mcpServers"), expected):
            return raw
        if check:
            raise ConfigError("отличается поле mcpServers")
        expected = {**live, "mcpServers": expected}
    elif name == "settings" and same(live, expected):
        return raw
    elif name == "opencode" and not host:
        for provider, data in expected.get("providers", {}).items():
            settings = data.get("settings", {})
            old = live.get("providers", {}).get(provider, {}).get("settings", {})
            if "baseURL" in settings and "baseURL" in old:
                settings["baseURL"] = old["baseURL"]
    else:
        return rendered
    result = (json.dumps(expected, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode()
    if not same(json_object(result), expected):
        raise ConfigError("не удалось проверить собранный JSON")
    if name == "opencode" and b"ELIZA_API_HOST" in result:
        print("install-mcp: для части адресов OpenCode не задан ELIZA_API_HOST", file=sys.stderr)
    return result


def difference(name, raw, data):
    # Выводим только известные имена полей. Пользовательские ключи могут
    # содержать пути к проектам, адреса и другие приватные данные.
    if name == "codex":
        live, expected = (tomllib.loads(value.decode()) for value in (raw, data))
        keys = ("features", "skills", "plugins", "mcp_servers", "projects", "approval_policy", "sandbox_mode")
    else:
        live, expected = map(json_object, (raw, data))
        keys = ("mcpServers", "permissions", "enabledPlugins", "extraKnownMarketplaces", "env", "mcp", "providers")
    fields = [key for key in keys if not same(live.get(key), expected.get(key))]
    return "отличаются поля " + ", ".join(fields) if fields else "настройки отличаются от ожидаемых"


def version(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(info.st_mode):
        raise ConfigError("ожидается обычный файл без симлинка")
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def publish(changed, backup=None):
    # До первой замены все пять файлов проверены и подготовлены. Переименование
    # атомарно в пределах одного каталога, общей транзакции для каталогов нет.
    with ExitStack() as cleanup:
        staged = {}
        for path, (original, data) in changed.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".install-mcp-", delete=False) as f:
                tmp = Path(f.name)
                cleanup.callback(tmp.unlink, missing_ok=True)
                f.write(data)
            staged[path] = tmp

        def verify(path):
            if version(path) != changed[path][0]:
                raise ConfigError("клиент изменил настройки во время синхронизации, повторите запуск")

        for path in staged:
            verify(path)
        if backup is not None:
            path, raw = backup
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix=path.name + ".", suffix=".bak", delete=False) as f:
                f.write(raw)
            print(f"install-mcp: исходный TOML с комментариями сохранён в {f.name}", file=sys.stderr)
        for path, tmp in staged.items():
            verify(path)
            os.replace(tmp, path)


def main():
    directory, mode, template, plugins, home, *failed = sys.argv[1:]
    work = Path(directory)
    check = mode == "--check"
    changed = {}
    backup = None
    for name, relative in TARGETS.items():
        path = Path.home() / relative
        label = f"~/{relative}" + (" mcpServers" if name == "servers" else "")
        try:
            if any((Path.home() / parent).is_symlink() for parent in Path(relative).parents if parent.parts):
                raise ConfigError("каталог настроек занят симлинком")
            original = version(path)
            if check and original is None:
                raise ConfigError("файл отсутствует")
            raw = path.read_bytes() if original else None
            if name == "codex":
                data = codex_config(raw, work, Path(template), Path(plugins), home)
            else:
                data = json_config(name, raw, work, check)
            if data != raw:
                if check:
                    raise ConfigError(difference(name, raw, data))
                if name == "codex" and raw:
                    # tomllib не хранит оформление. При возможной потере личного
                    # комментария сохраняем оригинал с правами 0600 до замены.
                    known = set(Path(template).read_bytes().splitlines()) | set(data.splitlines())
                    if any(b"#" in line and line not in known for line in raw.splitlines()):
                        backup = path, raw
                changed[path] = original, data
        except (ConfigError, OSError, ValueError, TypeError, KeyError, AttributeError) as exc:
            failed.append(label)
            if isinstance(exc, ConfigError):
                detail = str(exc)
            elif isinstance(exc, (tomllib.TOMLDecodeError, json.JSONDecodeError)):
                detail = "ошибка синтаксиса TOML" if isinstance(exc, tomllib.TOMLDecodeError) else "ошибка синтаксиса JSON"
            else:
                detail = "проверьте файл, шаблон и реестр"
            print(f"FAIL  {label} — {detail}", file=sys.stderr)
        else:
            if check:
                print(f"ok    {label}", flush=True)

    if check:
        total = len(TARGETS) + 2
        if failed:
            print(f"install-mcp --check: проверок не прошло {len(failed)} из {total}: {' '.join(failed)}", file=sys.stderr)
        else:
            print(f"install-mcp --check: все проверки пройдены ({total})")
    elif not failed:
        publish(changed, backup)
        print(f"install-mcp: обновлено файлов {len(changed)} из {len(TARGETS)}")
    return int(bool(failed))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ConfigError as exc:
        sys.exit(f"install-mcp: {exc}")
    except OSError:
        sys.exit("install-mcp: не удалось записать настройки, проверьте доступ к файлам")
