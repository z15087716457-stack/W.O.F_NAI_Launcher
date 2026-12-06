> [← Back to home](../../../README.en-US.md) · [Guide index](README.md)

# Quick start

## 1. Install

Download from [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest):

- **Windows Installer** `WOF_NAI_Studio_Windows_<version>_Setup.exe`: Double-click to install. The default location is `%LOCALAPPDATA%\Programs\W.O.F NAI Studio`; administrator rights are not required.
- **Windows Portable** `WOF_NAI_Studio_Windows_<version>_Portable.zip`: Extract to any folder and run `nai_launcher.exe` inside.
- **macOS Universal** `WOF_NAI_Studio_macOS_<version>_Portable.zip`: Supports Apple silicon and Intel Macs on macOS 13.5 or later. Extract and drag to Applications.

System requirements: Windows 10 / 11 (64-bit) or macOS 13.5+.

> Packages are not formally code-signed or notarized yet. On Windows SmartScreen, click “More info → Run anyway.” On macOS, right-click the app and choose “Open” (or allow it under System Settings → Privacy & Security). Every release ships with SHA-256 checksums.

## 2. Sign in

- **API Token (recommended)**: Create a Persistent Token starting with `pst-` in your account settings on the NovelAI website, then paste it here.
- **Account and password**: The same as on the website.
- **Compatible third-party endpoints**: Enter a compatible API / relay URL (auto-detects `/v1` and `/v1/novelai`); manual generation displays official estimated cost.
- **Guest mode**: Skip sign-in on the login page to try local features such as the gallery, blocks, Tag Wiki and Codex Atlas. Generating images requires signing in.

Tokens and passwords are kept in Windows secure storage and used only on your computer.

## 3. Your first generation

<img src="../../images/readme/en/hero.webp" alt="Generation page" width="100%">

1. Choose a model at the top left (V4.5 or V5 is recommended).
2. Enter English tags in the prompt field, for example:
   ```
   1girl, solo, silver hair, starry sky, glowing flowers, night, cinematic lighting, very aesthetic, masterpiece
   ```
3. Set the size, image count and steps below. The generate button shows the Anlas cost in real time.
4. Press `Ctrl+Enter` or click generate. Press `Esc` during generation to cancel.

Results appear on the canvas in the middle, with history on the right. See [Infinite canvas](canvas.md) for canvas controls.

## 4. A few tips you can use right away

- **Adjust weights**: Select part of a prompt, hold `Alt` and scroll the wheel.
- **Save blocks**: Select part of a prompt, right-click and choose “Save as block.” Later, click it in the block library to insert it again. See [Blocks](blocks.md).
- **Drop in an image**: Drag an image into the window to use it for image-to-image, Vibe Transfer or Precise Reference, or just read its prompt and settings.
- **Shortcuts**: `F1` shows all shortcuts; `Ctrl+1/2/3` switches between generation, Local Gallery and Online Gallery, and `Ctrl+,` opens settings.
- **Collapse sidebars**: Drag either the left or right divider past the collapse threshold to fold sidebars into frosted floating docks for full-window viewing.
- **Unified UI scaling**: Scale text, icons and controls uniformly from 80% to 150% under **Settings → Appearance** (synced with resource windows).
- **Avoid accidental Anlas spending**: Enable “High Anlas cost warning” in settings. Per-request image count is capped dynamically by total pixels (up to 6 at ≤ 640×640, up to 4 at ≤ 1536×1536, 1 for larger sizes).

## 5. Where your data lives

| Location | Contents |
| --- | --- |
| `user-data/` in the program directory | Settings, gallery database, caches, block library and more |
| `agent-data/` in the program directory | NAI Agent workspaces, chat history and skills |
| Your configured gallery folders | The generated image files themselves |

To back up, copy `user-data/`, `agent-data/` and your gallery folders together. Updates and uninstallation do not delete these two data directories.

## Next steps

- Organize common prompts into [blocks](blocks.md)
- Find artist combinations you like with [style evolution](style-explore.md)
- Set up a model service and enable [translation blocks](translation.md) and [NAI Agent](nai-agent.md)
