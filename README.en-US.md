<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <strong>English</strong> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<h3 align="center">Turn NovelAI image generation into a creative workspace you can build on and reuse</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=Download&color=2f80ed" alt="Download"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/Interface%20languages-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="Five interface languages">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/readme/en/hero.webp" alt="W.O.F NAI Studio generation page" width="100%">
</p>

W.O.F NAI Studio is a third-party NovelAI desktop client for Windows and macOS. It does more than put the website on your desktop: save frequently used prompts as reusable **blocks**, evolve artist combinations directly with **style evolution**, browse and mix artist strings in the native **Codex Atlas**, and understand unfamiliar tags with **lightweight translation, Tag Wiki and local semantic search**. Enjoy 19 animated canvas backdrops and collapsible frosted docks, and let the built-in **NAI Agent** help with prompt editing, library organization and generation prep.

> This is an unofficial project and is not affiliated with NovelAI. Use your own NovelAI account and follow [NovelAI's Terms of Service](https://novelai.net/terms).

## Download

Get the latest package for your system from [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest):

| File | Who it's for |
| --- | --- |
| `WOF_NAI_Studio_Windows_<version>_Setup.exe` | **Best choice for most Windows users.** Installs to your user directory without administrator rights, with Start menu and desktop shortcuts. |
| `WOF_NAI_Studio_Windows_<version>_Portable.zip` | Keep the app in any folder, on a USB drive, or move it between PCs. Extract and run `nai_launcher.exe`. |
| `WOF_NAI_Studio_macOS_<version>_Portable.zip` | Universal package for Apple silicon and Intel Macs on macOS 13.5 or later. |

Both Windows packages support in-app updates, storing settings, the gallery database and Agent data in `user-data/` and `agent-data/` beside the executable. On macOS, data lives in Application Support; after an update is downloaded and verified, Finder opens so you can replace the app.

> **Unsigned builds:** Windows and macOS packages are not formally code-signed or notarized yet. On Windows SmartScreen, click “More info → Run anyway.” On macOS, right-click the app and choose “Open” (or allow it in System Settings → Privacy & Security). Every release ships with SHA-256 checksums.
>
> **First upgrade from Windows Portable 2.2.3 or earlier:** Exit the app completely and extract the new release over the existing folder while keeping `user-data/` and `agent-data/`. In-app updates work normally from 2.2.4 onward.

## Highlights through 2.8

- **Compliance & workspace polish (2.8.0):** Removed continuous repeat loops and request pacing, enforcing pixel-based per-request image limits; Agent generations and cloud image tools now require per-action price-card confirmation at every permission level (including 0-cost calls); external MCP and Krita bridges focus on reading/writing drafts and parameters while you trigger generation in Studio. Added **collapsible sidebars with frosted floating docks**, upgraded the built-in Agent runtime to **Pi 1.8.0**, and improved English/Japanese/Korean autocomplete & Wiki summaries.
- **Direct-selection Style Evolution (2.7.0):** Replaced pairwise scoring with direct breeding—pick favorite offspring and keep parents across generations, pin or exclude genes in the gene panel, switch between Diverge / Balanced / Converge modes, add custom text parents and draw more offspring for any historical generation.
- **Native Codex Atlas (2.6.7):** Built into Online Gallery with 15 community codex books, a single-artist inspector (style summary, median weights, V5 fidelity rank, string reverse lookup, up to 20 similar artists) and a **Tag Relay Dock** for mixing and sending artist strings directly to the generation workspace.
- **19 Animated Canvas Backdrops (2.5.0 / 2.6.5):** 14 GPU real-time shader worlds (O'Neill Colony, Sunken City, Sea Rail and more) plus 5 ASCII/glyph art themes, with startup shuffle, mouse parallax, adjustable sidebar transparency and click ripples.
- **V5 Precise Reference & QoL (2.4–2.6):** Full V5 Precise Reference support including Outfit type, “Include outfit” toggle, 0–5.0 strength and up to 16 active references; inline **lightweight translation** with optional auto-follow-up; one-click **EmbeddingGemma 2** RAG installer; unified 80%–150% UI scaling; multi-image block previews; one-click resource window recall; Windows launch-at-login and legacy installation migration.

See [CHANGELOG.md](CHANGELOG.md#280---2026-12-06) and [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) for full release notes.

## Get started in three steps

1. **Sign in:** Use a NovelAI API Token (recommended), account credentials, or a compatible third-party endpoint—or enter as a guest to explore all local features first.
2. **Generate:** Write a prompt on the left and press `Ctrl+Enter`. Results land in batches on the infinite canvas; drag either divider toward the edge to collapse sidebars into frosted docks for full-window viewing.
3. **Build your library:** Save common artist strings and quality tags as blocks, or mix them in Codex Atlas. Generated images enter Local Gallery automatically, ready to reuse with one click.

See [Quick start](docs/guide/en/quick-start.md) for a walkthrough.

## What you can do

### Infinite canvas, frosted docks & 19 visual backdrops

<img src="docs/images/readme/en/channel-themes.webp" alt="19 Canvas Backdrop Themes" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="Collapsible sidebars and frosted floating docks"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="Canvas display settings"></td>
  </tr>
  <tr>
    <td>
      <b>Collapsible frosted docks:</b> Drag either sidebar past the collapse threshold to maximize your canvas. Floating frosted islands appear on both edges—switch models, lock seeds and generate on the left; check counts and open the 4 latest thumbnails on the right.
    </td>
    <td>
      <b>19 animated backdrops:</b> 14 real-time GPU shader worlds and 5 ASCII/glyph art themes with startup shuffle, adjustable sidebar translucency and batch timestamps—continuously animated even while generating.
    </td>
  </tr>
</table>

Results arrange in batches across an infinite pan-and-zoom canvas (scroll to pan, `Ctrl+scroll` to zoom, WASD navigation, hold Space to compare before-and-after inpainting). → [Canvas guide](docs/guide/en/canvas.md)

### Blocks: write once, reuse often

<img src="docs/images/readme/en/blocks-library.webp" alt="Block library" width="100%">

Store artist pools, quality tags, negative tags and outfit lists as “blocks” and insert or drag them into any prompt. A block can carry **negative tags, generation parameters and multiple croppable, drag-sortable preview images**—pack an entire favorite style as a “style block” and apply its settings in one click. Drag images straight into the library to create blocks or append previews. Three modes are supported:

- **Fixed:** Inserts content unchanged every time; ideal for quality and negative tags.
- **Sequential:** Advances one item per generation; great for trying outfits one by one or stepping through multi-scene stories.
- **Random:** Samples by count, probability and weight distribution; **lock** a winning draw and reroll the rest.

Also supports **temporary blocks** (split long prompts manually or via Agent to edit, compare or save as reusable blocks) and semantic search. → [Blocks guide](docs/guide/en/blocks.md)

### Style evolution: direct breeding & gene control

<img src="docs/images/readme/en/explore-evolution.webp" alt="Style Explore and direct evolution" width="100%">

Not sure which artists blend best? Drop a random artist pool into Style Explore, draw candidates, and evolve your favorites:

- **Direct selection:** Pick favorite offspring, retain parents from the current generation, or add custom text parents to create the next generation—review genes before generating.
- **Gene panel & 3 strategies:** Inspect artist frequencies, **pin** must-keep artists or **exclude** unwanted ones, and tune crossover, mutation and injection with **Diverge / Balanced / Converge** modes.
- **Cross-generation control:** Expand any past generation to adjust pins/exclusions, draw extra offspring, or mix historical picks into the next generation. Save winning strings as blocks in one click.

→ [Style evolution guide](docs/guide/en/style-explore.md)

### Native Codex Atlas: explore artists, check V5 fidelity & mix strings

<img src="docs/images/readme/en/online-codex.webp" alt="Online Gallery · Codex Atlas" width="100%">

Built right into Online Gallery, **Codex Atlas** connects 15 community-curated codex books (single-artist codexes, style string collections, lighting/composition volumes and more):

- **Single-artist inspector:** View style notes, post counts, median weights, **V5 fidelity evaluations**, cross-model specimen comparisons, string reverse lookups and up to 20 similar artists.
- **Tag Relay Dock:** Multi-select artists or tags into the bottom relay dock to adjust weights, reorder, deduplicate and switch between NAI / SD syntax, then **replace or append** to your generation prompt—or save straight as a block.

→ [Gallery & Codex guide](docs/guide/en/gallery.md)

### Lightweight translation, tag expansion & Tag Wiki

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="Bilingual prompt translation"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="Tag expansion"></td>
  </tr>
  <tr>
    <td>
      <b>Lightweight translation & blocks:</b> Displays inline translations directly beneath each prompt segment (supporting V5 XML sections, mixed prose and optional auto-follow-up) while keeping the source directly editable; classic middle-click translation blocks remain available. Generation always uses the original prompt, backed by a local tag & Wiki glossary to prevent mistranslations. → <a href="docs/guide/en/translation.md">Guide</a>
    </td>
    <td>
      <b>Smart autocomplete & tag expansion:</b> Autocomplete includes a concise definition sidebar and local typo suggestions. <code>Ctrl+click</code> (<code>⌘</code> on Mac) searches the local catalog, <code>Ctrl+drag</code> inspects co-occurring tags, and the inline mini-Wiki displays illustrated sections. → <a href="docs/guide/en/tags-wiki.md">Guide</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="Tag Wiki" width="100%">

**Tag Wiki** ships with an offline Danbooru Wiki to inspect meanings, co-occurring tags, official categories and on-demand reference images, with one-click addition to blocks and native English / Japanese / Korean summary handling.

### Local semantic search (RAG): search by meaning

<img src="docs/images/readme/en/settings-rag.webp" alt="Semantic search settings" width="100%">

Optional component featuring **one-click EmbeddingGemma 2 download & install** (with progress, verification and resume). Once enabled, tag recommendations, Tag Wiki, blocks and Local Gallery all support searching by meaning—describe “rainy neon street” to find matching tags, blocks and past images, or search visually similar images by picture. **Once indexed, NAI Agent and external Agents also unlock the `studio_search` tool** to retrieve similar gallery works, blocks and rare tags directly. All indexing and inference run strictly on your device. → [Semantic search guide](docs/guide/en/rag.md)

### NAI Agent: delegate routine tasks to an AI assistant

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/en/gen-agent.webp" alt="NAI Agent inside the generation page"></td>
    <td width="38%"><img src="docs/images/readme/en/agent-approval.webp" alt="Agent approval card"></td>
  </tr>
</table>

Powered by **Pi 1.8.0**, NAI Agent docks beside the generation or Style Explore workspace using your own configured LLM provider. Chat naturally to rewrite prompts, split temporary blocks, query tags/Wiki/online galleries, batch-organize blocks and gallery folders, assign references or prepare generations:

- **Transparent & undoable:** Every edit renders as a diff card, parameter card, character-position minimap or gallery batch card with single or batch undo.
- **Strict confirmation boundary:** Four permission levels (Read-only, Ask, Auto, Full); **every Agent-initiated generation or cloud image tool requires your manual click on a price card, even at 0 cost or Full permission**.
- **Prompt Set cards:** Create multi-scene stories, outfit sets or storyboards in one go—edit prompts, character positions and parameters per scene, and click “Generate” on a card to directly confirm a single image.
- **Extensible & fast on long threads:** Supports Skills, MCP servers, CodeMode and lazy-loaded long conversation history.

→ [NAI Agent guide](docs/guide/en/nai-agent.md)

### Local Gallery & Online Gallery

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="Local Gallery"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="Online Gallery"></td>
  </tr>
</table>

- **Local Gallery:** Decoupled browse sources and output directory; automatically tracks moved images and preserves categories/favorites. Offers justified timeline, grid and masonry layouts, date scrubber, full-prompt & semantic search, nested collections, slideshow, side-by-side compare, recycle pool and one-click parameter reuse.
- **Online Gallery:** Alongside native **Codex Atlas**, browse **AI TAG, Danbooru, Safebooru and Gelbooru** with per-page multi-image metadata, rankings, favorited authors, blacklists and one-click send to generation.

→ [Gallery guide](docs/guide/en/gallery.md)

### Reference images, Director Tools, inpainting & upscaling

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="Inpainting editor"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="Upscaling"></td>
  </tr>
</table>

- **Vibe Transfer & V5 Precise Reference:** Manage Vibes and Precise References in dedicated libraries; full V5 Precise Reference support with **Outfit** type, “Include outfit” toggle, 0–5.0 strength, up to 16 active references and independent V4.5/V5 request caching.
- **Director Tools:** Remove background, declutter, line art, sketch, colorize, emotion fix and local pixel alignment.
- **Inpainting editor:** Full-screen editor with brush, smart magic wand, selection, clone stamp and layers—click “Apply & Generate” directly when done.
- **Cloud & local upscaling:** NovelAI cloud 2× upscaling (with accurate 3 MP limit notices), or local GPU upscaling with **Real-ESRGAN, NVIDIA RTX Video and SeedVR2** at zero Anlas cost.

→ [Image tools guide](docs/guide/en/image-tools.md)

### More features

- **Full NovelAI model range:** V1 through V4.5 and V5 (Full / Curated), multi-character prompts & positioning, transparent backgrounds, real-time Anlas estimates, high-cost warnings and third-party compatible endpoint detection.
- **Independent resource windows:** Open and pin Local Gallery, Blocks, Vibes and Precise References in separate windows with one-click recall, automatic yield to main-window import dialogs and drag-to-workspace support.
- **Statistics:** Activity calendar, model breakdown, artist frequency and Anlas usage—click charts to jump straight to that day's images.
- **Local bridge & external Agents:** Ships with `studio-bridge`, external MCP and Krita integration to read/write drafts, fill parameters and invoke Studio tools/Skills; generations are triggered inside Studio.
- **Desktop polish:** Unified 80%–150% UI scaling, Windows launch-at-login and legacy directory migration, customizable `F1` shortcuts, five interface languages and light/dark themes.

## Privacy & network

- Account tokens, passwords and LLM API keys are stored in your OS secure storage and used only locally.
- Network requests occur only when calling NovelAI (or your configured third-party) APIs, using your configured translation/Agent model services, browsing Online Gallery / Codex Atlas, checking for updates, or downloading optional components you explicitly trigger (RAG runtime/models, local upscalers, smart wand model).
- Semantic search, local upscaling and gallery organization run entirely on your machine.
- Auto-translation is off by default; optional Danbooru online related tags send only the relevant tags, never full prompts.

See [FAQ](docs/guide/en/faq.md) for more details.

## Guides

| Guide | What it covers |
| --- | --- |
| [Quick start](docs/guide/en/quick-start.md) | Installation, sign-in, first generation, frosted docks & data paths |
| [Blocks](docs/guide/en/blocks.md) | Temporary blocks, Fixed / Sequential / Random, locking, style blocks & multi-previews |
| [Style evolution](docs/guide/en/style-explore.md) | Candidate draws, direct breeding, gene pin/exclude, cross-gen draws & saving blocks |
| [Prompt translation](docs/guide/en/translation.md) | Lightweight translation, auto-follow-up, translation blocks & local glossary |
| [Tag expansion & Tag Wiki](docs/guide/en/tags-wiki.md) | Autocomplete, Ctrl tag expansion, illustrated mini-Wiki & offline Wiki |
| [Local semantic search](docs/guide/en/rag.md) | One-click EmbeddingGemma 2 setup, indexing & search by image |
| [NAI Agent](docs/guide/en/nai-agent.md) | Model setup, permissions & price confirmation, Prompt Set cards, Skills & MCP |
| [Infinite canvas & visual backdrops](docs/guide/en/canvas.md) | Infinite canvas, frosted docks, 14 real-time worlds & 5 ASCII themes |
| [Gallery & Codex Atlas](docs/guide/en/gallery.md) | Local Gallery, native Codex Atlas & Tag Relay Dock, online sources |
| [Image tools](docs/guide/en/image-tools.md) | Vibe & V5 Precise Reference, Director Tools, inpainting & upscaling |
| [FAQ](docs/guide/en/faq.md) | Unsigned launch tips, backups & migration, Anlas billing, privacy |

<details>
<summary><b>Build from source</b></summary>

Windows requires Windows 10/11 x64, Flutter 3.47.7 (see `tool/flutter-sdk.json`), Visual Studio 2022 “Desktop development with C++”, Git LFS and NuGet CLI. For macOS universal builds, see [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包).

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

Package Windows Setup and Portable builds with `scripts/package_windows_release.ps1`, or macOS universal builds with `scripts/build_macos.sh --release` and `scripts/package_macos_release.sh`. See [DEVELOPMENT.md](DEVELOPMENT.md) and [CHANGELOG.md](CHANGELOG.md).

</details>

## Credits & license

- Forked from [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher) (MIT). Thanks to the original author for their open-source work. This fork is independent of upstream; please report issues in this repository.
- Thanks to contributor [Miint-Sunny](https://github.com/Miint-Sunny) for macOS support, gallery and generation PRs and testing.
- Style evolution draws algorithmic inspiration from [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0) with an independent Dart implementation and no copied source code.
- Native Codex Atlas uses community-maintained QuickTagCloud codex datasets; thanks to all codex curators.
- NAI Agent is powered by [Pi](https://github.com/earendil-works/pi) (MIT).
- Released under the [MIT License](LICENSE). Bundled datasets, fonts and components retain their respective licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

UI screenshots in this README are rendered from production widgets using isolated sample data (plus bundled static backdrop thumbnails); example prompts and artist names are fictional.
