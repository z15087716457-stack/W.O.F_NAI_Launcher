#!/usr/bin/env bash
# Run from Git Bash with the workspace Flutter SDK. Build the regular debug
# application again on exit so the runner never stays bound to the test page.
set -eu
cd "$(dirname "$0")/../.."
out=.dart_tool/workshop-program
mkdir -p "$out"
restore_runner() {
  flutter build windows --debug --no-pub > "$out/build.log" 2>&1 || { tail -12 "$out/build.log"; exit 1; }
  tail -2 "$out/build.log"
}
trap restore_runner EXIT
flutter build windows --debug --no-pub --target tool/game_workshop/program_flutter_probe.dart > "$out/probebuild.log" 2>&1 || { tail -12 "$out/probebuild.log"; exit 1; }
for example in quay player lunar; do
  dir=$(mktemp -d "$out/$example.XXXXXX")
  if [[ $example == quay ]]; then author=$dir; fi
  (
    if [[ $example == player ]]; then
      cp "$author/shop.wofgame" "$author/sound.wofgame" "$dir/"
      export WOF_RECEIVE=1
      example=quay
    fi
    export NAI_STUDIO_SANDBOX=$(cygpath -aw "$dir")
    export WOF_SAMPLE=$(cygpath -aw "tool/game_workshop/examples/$example.wof.json")
    export WEBVIEW2_USER_DATA_FOLDER=$(cygpath -aw "$dir/profile")
    build/windows/x64/runner/Debug/nai_launcher.exe --startup-to-tray > "$dir/debug.log" 2>&1
  ) || { tail -10 "$dir/debug.log"; cat "$dir/result.log"; exit 1; }
  cat "$dir/result.log"
  grep -qx 'PASS' "$dir/result.log"
  cp "$dir/result.log" "$out/$example-native.log"
done
