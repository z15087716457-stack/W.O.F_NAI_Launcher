> [← Back to home](../../../README.en-US.md) · [Guide index](README.md)

# FAQ

### Windows / macOS warns that the app is unsigned or unverified

The packages are not formally code-signed or notarized yet. On Windows SmartScreen, click “More info → Run anyway.” On macOS, right-click the app and choose “Open” (or allow it in System Settings → Privacy & Security). Compare the SHA-256 checksum on the Release page to verify file integrity.

### What is the difference between installer and portable versions?

They have exactly the same features. The installer uses `%LOCALAPPDATA%\Programs\W.O.F NAI Studio` and adds a Start menu entry and uninstaller. The portable version runs wherever you extract it. Both support in-app updates.

### Where is my data, and how do I back it up?

- Settings, gallery database and block library: `user-data/` in the program directory
- NAI Agent: `agent-data/` in the program directory
- Images: your configured gallery folders

Copy all three locations for a complete backup. Updates and uninstallation do not delete `user-data/` or `agent-data/`.

### Upgrading from an older version or migrating from a previous folder

- Upgrading from 1.x: Just install the new version; old AppData data is backed up, verified and migrated to `user-data/` automatically on first launch.
- **Migrate from legacy folder (Windows)**: Under **Settings → Backup & Reset**, point to a previous installation directory to restore accounts, third-party endpoints, preferences, shortcuts and asset paths (moved gallery folders can be relinked in the preview).
- **Launch at login (Windows)**: Toggle “Launch at login” under **Settings → Overview** to start minimized to the tray (off by default).

### How much Anlas does a generation actually cost?

The generate button shows the total cost live (image count × per-image price, including reference encoding). Enable “High Anlas cost warning” in settings to confirm above your threshold. Per-request image counts follow pixel-based caps and continuous repeat loops have been removed. **Every NAI Agent generation or cloud image tool requires your manual click on a price card, even at 0 cost or Full permission.** External MCP and Krita bridges only read/write drafts and parameters; you trigger generation inside Studio.

### Which features access the network?

- NovelAI APIs (generation, account, upscaling, Director Tools)
- Model services you configure (translation, image-to-prompt, NAI Agent)
- Online Gallery sources (Codex Atlas, AI TAG, Danbooru, Safebooru, Gelbooru)
- Update checks (this repository’s GitHub Releases)
- Optional components you explicitly choose to download (semantic search models and runtime, upscaling models, magic-wand model)

Semantic search, local upscaling and gallery organization all run locally. Danbooru’s online related-tag lookup sends only relevant tags, not your full prompt; disable it in “Settings → Dictionaries & cache.”

### Are my account and keys safe?

NovelAI tokens, passwords and API keys are kept in Windows secure storage and used only on your computer. MCP configuration is kept in encrypted storage.

### What GPU do I need?

Generation runs in NovelAI’s cloud and has no GPU requirement. Only optional local features need one: local upscaling requires a Vulkan-capable GPU; RTX upscaling requires NVIDIA RTX; SeedVR2 requires NVIDIA; semantic search is faster with NVIDIA, but can also run on CPU.

### How do I change the interface language?

In “Settings → Appearance,” choose Simplified Chinese, Traditional Chinese, English, Japanese or Korean, and a light, dark or system theme.

### How do I report a problem?

Open an [Issue](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues) in this repository with your version, steps to reproduce and screenshots. Keep tokens and keys out of your screenshots.
