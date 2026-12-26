# Одним проходом проверяем весь реестр. Для установщиков отдаём поля и
# каноническую спецификацию одной строкой. В именах и путях нет табуляции.
acquisition_registry() {
  local registry=$1 kind=$2 format=${3:-json}
  [[ -f "$registry" ]] || die "$SCRIPT_NAME: отсутствует реестр $registry"

  jq -rs --arg kind "$kind" --arg format "$format" --arg home "$HOME" \
    --arg base "${ACQUISITION_SOURCE_BASE_DIR:-$PWD}" '
    def name:
      if type == "string" and test("\\A[A-Za-z0-9][A-Za-z0-9_.-]*\\z")
      then . else error("Недопустимое имя пакета или навыка: \(.)") end;
    def source:
      if type != "string" or length == 0 or test("[[:cntrl:]]")
      then error("Недопустимый источник: \(.)") else . end
      | split("#") as $parts
      | if ($parts|length) > 2 or $parts[0] == "" then error("Некорректный источник: \(.)") else . end
      | ($parts[0] |
         if startswith("/") or contains("://") then .
         elif . == "~" or startswith("~/") then $home + .[1:]
         elif startswith("./") or startswith("../") then
           reduce (($base + "/" + .) | split("/")[]) as $part
             ([]; if $part == "" or $part == "." then .
                  elif $part == ".." then .[:-1] else . + [$part] end)
           | "/" + join("/")
         else "https://github.com/" + . end) as $uri
      | if $parts[1] == null then $uri else
          ($parts[1] | split(":")) as $fragment
          | if (($fragment[0] // "") | test("\\A[0-9a-fA-F]{40}\\z") | not)
            then error("source revision must be a full commit SHA: \(.)") else . end
          | ($fragment[1:] | join(":")) as $path
          | if ($fragment|length) > 1 and ($path == "" or ($path | split("/") | any(. == "" or . == "." or . == "..")))
            then error("Недопустимый подкаталог источника: \(.)") else . end
          | $uri + "#" + ($fragment[0]|ascii_downcase) + (if $path == "" then "" else ":" + $path end)
        end;
    def selection($label):
      if . == "*" then {install_all:true, skills:[], exclude:[]}
      else
        if type == "string" then [.] elif type == "array" and all(.[]; type == "string") then .
        else error("invalid skill selection for \($label)") end
        | if length == 0 then error("empty skill list for \($label)")
          elif any(. == "!") then error("empty excluded skill name for \($label)")
          elif all(startswith("!")) then {install_all:true, skills:[], exclude:map(.[1:]|name)}
          elif any(startswith("!")) then error("cannot mix included and excluded skills for \($label)")
          else {install_all:false, skills:map(name), exclude:[]} end
      end;
    if length != 1 or (.[0]|type) != "object" then error("Ожидался один JSON-объект") else .[0] end
    | to_entries[]
    | if $kind == "skills" then
        (.key|source) as $source
        | {source:$source} + (.value|selection("source: " + $source))
      else
        (.key|name) as $name
        | if ($name|ascii_downcase) == "cache" or ($name|ascii_downcase) == "dotfiles-local"
          then error("Зарезервированное имя плагина: \($name)") else . end
        | .value | if type == "string" then {source:.} else . end
        | if type != "object" or .source == null then error("missing source for plugin: \($name)")
          elif has("kind") and .kind != "skills" and .kind != "plugin"
          then error("Некорректный тип плагина: \($name)") else . end
        | {name:$name, source:(.source|source), selection_explicit:has("skills")}
          + (if has("skills") then .skills else "*" end | selection("plugin: " + $name))
      end
    | if $format == "fields" then
        [(.name // "-"), .source, (.selection_explicit // false), .install_all,
         (.skills|join(" ")), (.exclude|join(" ")), (to_entries|sort_by(.key)|from_entries|tojson)] | join("\t")
      else tojson end
  ' "$registry"
}

acquisition_skill_specs() {
  acquisition_registry "$1" skills "${2:-json}"
}

acquisition_plugin_specs() {
  acquisition_registry "$1" plugins "${2:-json}"
}

acquisition_spec_skills() {
  jq -r '.skills[]' <<<"$1"
}

acquisition_stage_skills() {
  local stage_dir=$1 source=$2
  shift 2

  mkdir -p "$stage_dir"
  # Сокращённые имена GitHub без SHA по-прежнему разбирает утилита skills.
  if [[ "$source" == *'#'* || "$source" == *.git || ( "$source" == *://* && "$source" != https://github.com/* ) ]]; then
    stage_skills_git "$stage_dir" "$source" "$@"
  else
    stage_skills "$stage_dir" "$source" "$@"
  fi
}

acquisition_staged_skill_paths() {
  staged_skill_paths "$1"
}

acquisition_has_selected_skills() {
  local skills_root=$1 skill_name
  shift
  for skill_name in "$@"; do
    [[ -f "$skills_root/$skill_name/SKILL.md" ]] || return 1
  done
  return 0
}
