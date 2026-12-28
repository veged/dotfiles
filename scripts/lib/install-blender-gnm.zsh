# Отдельный режим установки. Не меняет MPFB, доступ Blender к сети и настройки MCP.
require_commands blender python3 gh xh shasum tar
gnm_rev=a5c3f09eef731fefd9a5207879a5fd13f1a6c8a1
gnm_version=0.2.2
body_sha256=262c7a3ff1a3b28926b3b251324a58c465eace7a8d1950c9da28f41db3556353
models=${GNM_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/gnm/models}
body=$models/v4_0/gnm_body.npz
tmpdir=$(make_tmpdir blender-gnm)
trap 'rm -rf "$tmpdir"' EXIT

gnm_state() {
  blender --background --python-exit-code 1 --python-expr '
import bpy, sys, tomllib
from pathlib import Path
if bpy.app.version < (5, 0, 0):
    raise SystemExit("Для GNM нужен Blender 5.0 или новее")
repo = next(r for r in bpy.context.preferences.extensions.repos if r.module == "user_default")
folder = Path(repo.directory) / "gnm_character_studio"
if folder.exists():
    mod = sys.modules.get("bl_ext.user_default.gnm_character_studio")
    if not mod or not hasattr(bpy.types.Scene, "gnm_studio"):
        raise RuntimeError(f"GNM уже есть, но не включён. Проверьте {folder}")
    version = tomllib.loads((folder / "blender_manifest.toml").read_text())["version"]
    print("GNM_VERSION", version)
else:
    print("GNM_ABSENT")
'
}

state=$(gnm_state) || die "$SCRIPT_NAME: не удалось проверить состояние Blender"
[[ $state == *"GNM_ABSENT"* || $state == *"GNM_VERSION $gnm_version"$'\n'* ]] \
  || die "$SCRIPT_NAME: другая версия GNM, оставляю без изменений"

if [[ ! -e $body ]]; then
  run_bounded xh --ignore-stdin --check-status --follow --download --output "$tmpdir/body.npz" \
    https://huggingface.co/google/gnm-v4/resolve/main/v4_0/gnm_body.npz
  print -r -- "$body_sha256  $tmpdir/body.npz" | shasum -a 256 -c -
  mkdir -p "${body:h}"
  cp -n "$tmpdir/body.npz" "$body"
fi
print -r -- "$body_sha256  $body" | shasum -a 256 -c - || die "$SCRIPT_NAME: проверьте файл модели $body"

if [[ $state == *"GNM_ABSENT"* ]]; then
  run_bounded gh api "repos/Naberus-Games/GNMCharacterStudio/tarball/$gnm_rev" > "$tmpdir/studio.tar.gz"
  tar -xzf "$tmpdir/studio.tar.gz" -C "$tmpdir" --strip-components=1
  archive="$tmpdir/gnm_character_studio-$gnm_version.zip"
  python3 "$tmpdir/scripts/package.py" --output "$archive"
  blender --python-exit-code 1 --command extension validate "$archive"
  blender --background --python-exit-code 1 --python-expr '
import bpy, shutil, tempfile
from pathlib import Path
prefs = Path(bpy.utils.user_resource("CONFIG")) / "userpref.blend"
if prefs.is_file():
    with tempfile.NamedTemporaryFile(dir=prefs.parent, prefix="before-gnm-", suffix=".blend", delete=False) as copy:
        shutil.copyfile(prefs, copy.name)
        print("Копия настроек", copy.name)
'
  blender --python-exit-code 1 --command extension install-file -r user_default --enable "$archive"
  state=$(gnm_state)
  [[ $state == *"GNM_VERSION $gnm_version"$'\n'* ]] || die "$SCRIPT_NAME: GNM не включился"
fi
blender --background --python-exit-code 1 --python-expr '
from pathlib import Path
import sys
from bl_ext.user_default.gnm_character_studio import preferences
from bl_ext.user_default.gnm_character_studio.gnm.downloader import resolve_model_path
model = resolve_model_path("body", preferences.get_model_cache_dir(), preferences.get_gnm_repo_dir())
if not model or not Path(model).samefile(sys.argv[-1]):
    raise RuntimeError(f"В настройках GNM указан другой путь к модели: {model}")
' -- "$body"
print -r -- "$SCRIPT_NAME: GNM Character Studio $gnm_version и модель GNM Body готовы"
