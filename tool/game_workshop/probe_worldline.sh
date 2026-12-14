#!/usr/bin/env bash
# Run from Git Bash. Only the isolated Windows profile target is launched.
set -eu
cd "$(dirname "$0")/../.."
out=.dart_tool/workshop-program
mkdir -p "$out"
case ${1:-worldline} in
  text_window|worldline) target=${1:-worldline} ;;
  *) echo 'Choose worldline or text_window' >&2; exit 2 ;;
esac
dir=$(mktemp -d "$out/$target.XXXXXX")
echo "Evidence in $dir"
build() {
  local log=$1
  shift
  flutter build windows --profile --no-pub --no-tree-shake-icons "$@" > "$dir/$log.log" 2>&1 || { tail -15 "$dir/$log.log"; exit 1; }
  tail -2 "$dir/$log.log"
}
trap 'build restore' EXIT
build profile --target "tool/game_workshop/${target}_probe.dart"
(
  export NAI_STUDIO_SANDBOX=$(cygpath -aw "$dir")
  export WEBVIEW2_USER_DATA_FOLDER=$(cygpath -aw "$dir/profile")
  build/windows/x64/runner/Profile/nai_launcher.exe --startup-to-tray > "$dir/app.log" 2>&1
) || { tail -12 "$dir/app.log"; cat "$dir/result.log"; exit 1; }
cat "$dir/result.log"
grep -qx 'PASS' "$dir/result.log"
