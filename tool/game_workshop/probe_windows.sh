#!/usr/bin/env bash
# Run from Git Bash after flutter build windows --debug. Uses the local SDK and demo Playwright.
cd "$(dirname "$0")/../.." || exit 1
set -eu
dir=.dart_tool/workshop-p0/view
sdk=build/windows/x64/packages/Microsoft.Web.WebView2
export NODE_PATH=$(cygpath -w ../../mockups/game-workshop/node_modules)
mkdir -p .dart_tool/workshop-p0
node tool/game_workshop/runtime_probe.cjs > .dart_tool/workshop-p0/browser.log
cat .dart_tool/workshop-p0/browser.log
node tool/game_workshop/webview_probe.cjs
cp "$sdk"/lib/net462/Microsoft.Web.WebView2.{Core,WinForms}.dll "$sdk"/build/native/x64/WebView2Loader.dll "$dir/"
/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe -nologo -target:exe -platform:x64 "-out:$dir/Probe.exe" "-r:$dir/Microsoft.Web.WebView2.Core.dll" "-r:$dir/Microsoft.Web.WebView2.WinForms.dll" -r:System.Windows.Forms.dll -r:System.Drawing.dll "$(cygpath -w tool/game_workshop/WebViewProbe.cs)"
"$dir/Probe.exe" > .dart_tool/workshop-p0/webview.log 2>&1 || { tail -12 .dart_tool/workshop-p0/webview.log; exit 1; }
cat .dart_tool/workshop-p0/webview.log
