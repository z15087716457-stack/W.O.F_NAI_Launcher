<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>English</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI desktop image generator</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>Download 3.0</b></a>　·　<a href="docs/guide/en/README.md"><b>All guides</b></a>　·　<a href="docs/guide/en/quick-start.md"><b>First image</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>What’s new</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>Report an issue</b></a></p>

**W.O.F NAI Studio** is an unofficial NovelAI image client for Windows and macOS. Write prompts, blend artist tags, guide characters with references, repaint details and organize the originals in one window.

**Getting started** · To generate online, connect your own NovelAI account or a compatible service. Guest mode lets you browse images, look up tags and organize prompts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="Image generation and infinite canvas" width="100%">
</picture>

<p align="center"><sub>Set the model, prompt and characters on the left. Compare images in the center and revisit batches on the right.</sub></p>

## What you can do

| Feature | What it does |
| --- | --- |
| **[Prompts and characters](docs/guide/en/generation.md)** | Use V5 or V4.5, separate the scene from each character’s appearance, pose and position, and check the estimate before sending. |
| **[Reusable prompts](docs/guide/en/blocks.md)** | Complete, translate and weight tags. Save characters, clothes and settings separately, then keep, cycle or sample them. |
| **[Artist mixes and styles](docs/guide/en/style-explore.md)** | Browse artist samples and combine tags. Pick the results you like, lock or exclude artists and make another round. |
| **[Reference and editing](docs/guide/en/references.md)** | Start from an existing composition, borrow a palette with Vibe on V4 or V4.5 or use a character or outfit reference. Inpaint, extract lines, remove backgrounds or upscale. |
| **[Canvas and gallery](docs/guide/en/gallery.md)** | Compare batches side by side, search by date, prompt or visual similarity and restore settings from embedded generation data. |
| **[NAI Agent](docs/guide/en/nai-agent.md)** | Ask for tag research, prompt edits or a set of storyboard shots. Inspect changes and review cloud costs. |

## Text to image, characters and translation

**Draw two people waiting for a train in the rain.** Put the station, weather, headcount and framing in the base prompt. Give the person on the left a red coat and the one on the right a blue umbrella. Drag the characters into position. Look up unfamiliar tags, related terms and sample images, or read the prompt with an inline translation.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="Tag search, related words and examples" width="100%"></a><br><sub>Tag search, related words and examples</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="Prompt translation" width="100%"></a><br><sub>Prompt translation</sub></td>
  </tr>
</table>

[Generation settings and characters](docs/guide/en/generation.md) · [Autocomplete and Tag Wiki](docs/guide/en/tags-wiki.md) · [Prompt translation](docs/guide/en/translation.md)

## Reusable blocks and style exploration

**Try three outfits on one character.** Keep appearance in a fixed block. Put a raincoat, sweater and uniform in a sequential block, one outfit per request. To test styles instead, lock the outfit and randomize the artist block.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="Block library with previews" width="100%"></a><br><sub>Block library with previews</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="Codex Atlas and Tag Relay Dock" width="100%"></a><br><sub>Codex Atlas and Tag Relay Dock</sub></td>
  </tr>
</table>

**Save a mix you like.** Pick samples in Codex Atlas and adjust artist weights in the Tag Relay Dock. Compare candidates with the seed locked, select favorites as parents and save the mix, negative prompt and settings together.

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="Candidates, lineage and artist weights" width="100%"></a>

[Prompt blocks](docs/guide/en/blocks.md) · [Codex Atlas and online galleries](docs/guide/en/codex.md) · [Style exploration and selection](docs/guide/en/style-explore.md)

## References, inpainting and upscaling

**Change a coat, keep the character.** With V5, assign the character sheet and outfit photo to separate references. If only the cuff needs work, mask it, repaint and hold Space to compare. Upscale locally or online when you’re happy with the result.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="Precise Reference types and strength" width="100%"></a><br><sub>Precise Reference types and strength</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="Inpaint editor" width="100%"></a><br><sub>Inpaint editor</sub></td>
  </tr>
</table>

[Image to image, Vibe and Precise Reference](docs/guide/en/references.md) · [Inpainting, Director Tools and upscaling](docs/guide/en/image-tools.md) · [Canvas and history](docs/guide/en/canvas.md)

## Find an image and reuse its settings

**Resume an old image.** Jump to a date or use a local index to find similar shots. Open the original and reuse its generation data. Ask the assistant for three lighting variations, review the differences and try one.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="Local Gallery and parameter reuse" width="100%"></a><br><sub>Local Gallery and parameter reuse</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="Image assistant beside the canvas" width="100%"></a><br><sub>Image assistant beside the canvas</sub></td>
  </tr>
</table>

[Local Gallery and parameter reuse](docs/guide/en/gallery.md) · [Local semantic and image search](docs/guide/en/rag.md) · [NAI Agent for images](docs/guide/en/nai-agent.md)

## Optional workspaces

Studio 3.0 also supports Markdown editing, a private bookshelf, EPUB export and branching games with your own character art, backgrounds and saves.

[Writing and private bookshelf](docs/guide/en/writing.md) · [Game library and workshop](docs/guide/en/games.md)

<a id="guide"></a>

## All guides

**[Browse all guides in order](docs/guide/en/README.md)**

| Feature | Guide |
| --- | --- |
| **Your first image** | [Install and generate](docs/guide/en/quick-start.md) · [Generation settings and characters](docs/guide/en/generation.md) · [Canvas and history](docs/guide/en/canvas.md) |
| **Prompts and styles** | [Autocomplete and Tag Wiki](docs/guide/en/tags-wiki.md) · [Prompt translation](docs/guide/en/translation.md) · [Prompt blocks](docs/guide/en/blocks.md) · [Codex Atlas and online galleries](docs/guide/en/codex.md) · [Style exploration and selection](docs/guide/en/style-explore.md) |
| **Reference, edit and organize** | [Image to image, Vibe and Precise Reference](docs/guide/en/references.md) · [Inpainting, Director Tools and upscaling](docs/guide/en/image-tools.md) · [Local Gallery and parameter reuse](docs/guide/en/gallery.md) · [Local semantic and image search](docs/guide/en/rag.md) |
| **Assistants and optional workspaces** | [NAI Agent for images](docs/guide/en/nai-agent.md) · [Writing and private bookshelf](docs/guide/en/writing.md) · [Game library and workshop](docs/guide/en/games.md) |
| **Updates and support** | [Costs, backups and troubleshooting](docs/guide/en/faq.md) |

<a id="install"></a>

## Download and update

**[Download release](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[Costs, backups and troubleshooting](docs/guide/en/faq.md)

| Platform | Filename ends in | Installation |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | Recommended. Installs for the current user and creates shortcuts. |
| Windows 10 / 11 x64 | `_Portable.zip` | Extract to a dedicated folder and run `nai_launcher.exe`. |
| macOS 13.5+, Apple silicon and Intel | `_macOS_3.0.0_Portable.zip` | Move the app to Applications. Quit and replace it in Finder to update. |

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

Use Git LFS and Flutter 3.47.7 to build from source. Windows also requires Visual Studio 2022 with Desktop development with C++ and NuGet. See the [build and packaging guide](DEVELOPMENT.md) for both platforms.

## Credits and license

This independent fork started from [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher) (MIT). Thanks to [Miint-Sunny](https://github.com/Miint-Sunny) for macOS support, gallery and generation improvements, and testing. Please [report issues in this fork](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues).

Style evolution is an independent Dart implementation inspired by the algorithm in [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0). Thanks to the QuickTagCloud community for the artist guides. The assistants use [Pi](https://github.com/earendil-works/pi) (MIT). Studio is available under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for bundled data, fonts and components.
