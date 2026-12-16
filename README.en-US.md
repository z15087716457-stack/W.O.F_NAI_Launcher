<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="240">
</p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>English</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h3 align="center">Keep a look you love. Give your story a second ending.</h3>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>Download 3.0</b></a>　·　<a href="docs/guide/en/quick-start.md"><b>Quick start</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>What’s new</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>Report an issue</b></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-2366a8?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-333333?style=flat-square" alt="macOS Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-397464?style=flat-square" alt="MIT"></a>
</p>

**W.O.F NAI Studio** is an independent NovelAI desktop client for Windows and macOS. Compare artist mixes on a canvas, keep a searchable local gallery, or open a folder of Markdown chapters. When a scene is ready, bring its artwork into the Game workshop and let a reader decide what happens next.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="Character studies and lighting variations side by side on the infinite canvas" width="100%">
</picture>

## Pick a starting point

| If you have… | Open | Try this |
| --- | --- | --- |
| An image you keep coming back to | Local Gallery | Open the original with its generation metadata, choose **Reuse parameters** and change just the weather. |
| A few favorite artists | Style Explore | Compare two mixes with the same subject, framing and seed. |
| A half-finished manuscript | Story workshop | Open its folder, select a difficult paragraph and ask the writer for a revision. |
| An opening line | Games → Standard RP | Make a choice, then branch from that moment and try a different answer. |

[Install](#install) · [Images](#images) · [Writing](#books) · [Games](#games) · [Agents](#agents) · [Guides](#guide)

<a id="images"></a>

## Can you keep the light and change the character?

The hardest part of recreating yesterday’s image is remembering those last few tweaks. Did the glow come from the reference, a prompt change or a different artist weight? Keep the original image, the settings and the prompt pieces you want to try again.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="Prompt blocks with saved previews" width="100%"></a><br><sub>Prompt blocks with saved previews</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="Candidates and artist weights in Style Explore" width="100%"></a><br><sub>Candidates and artist weights in Style Explore</sub></td>
  </tr>
</table>

1. **Split up the prompt.** Save characters, lighting and outfits as separate blocks. Pin a favorite combination, cycle through outfits or draw from a pool of artists. A block can also hold negative prompts, settings and several previews.
2. **Compare mixes.** Find artists in the community atlas, adjust weights and order in the tag tray, then pick favorite images as parents. Lock or exclude particular artists. Bring an earlier result back into a later round.
3. **Work on the canvas.** Pan, zoom and collapse the side panels. Refine details with Vibe Transfer, precise references, inpainting or upscaling. Review the V5 battery and estimated cost before generating. The provider determines the final charge.
4. **Find it again.** Zoom the gallery timeline to a specific day, or build a local semantic index to search by description or similar image. Reuse settings when the original still contains the metadata.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="Artist lookup and the tag tray" width="100%"></a><br><sub>Artist lookup and the tag tray</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="Original image, prompt and settings in the viewer" width="100%"></a><br><sub>Original image, prompt and settings in the viewer</sub></td>
  </tr>
</table>

<a id="books"></a>

## Rewrite chapter seven without changing the reader’s copy

Open a local Markdown folder in Story workshop. Keep several books alongside your outlines, notes and research. Select one book for the writer to work on, and ask the researcher to check the source material.

> “In chapter seven she says she’s never seen the sea. Find anything in the first three chapters that contradicts her. Quote the lines and leave the manuscript alone for now.”

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="Books and notes in a writing workspace" width="100%"></a><br><sub>Books and notes in a writing workspace</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="Individual editions on the Bookshelf" width="100%"></a><br><sub>Individual editions on the Bookshelf</sub></td>
  </tr>
</table>

Quote a passage, review revisions chapter by chapter and decide which ones to accept. Studio checks for changes on disk before writing. Update the Bookshelf edition when you are ready, or export TXT or EPUB. Each book keeps its own bookmarks and reading position. [See the reader](docs/images/studio/reading-toc.png)

<a id="games"></a>

## 12:12 a.m. The radio lights up.

In the opening scene of *The Thirteenth Floor*, rain runs down the window of the security office. A logbook lies open on the desk. Do you read it, or wait for the voice on the radio?

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="Playtesting The Thirteenth Floor with two choices in the security office" width="100%"></a>

**To play**, open Standard RP in Games. Start with a blank scene, import a character card or write alternate openings. Pick NovelAI or a Pi-powered host and bring in characters and lore. Add a note to a save and branch from it to explore another outcome.

**To write both paths**, connect scenes in the Game workshop and decide what each choice costs or changes. Request backgrounds and character art, choose candidates from the canvas or gallery, and add rain to the soundtrack. Playtests use a separate copy. A new edition applies to new games while existing saves keep their original version.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="The scene graph and its endings" width="100%"></a><br><sub>The scene graph and its endings</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="Selecting artwork for the same project" width="100%"></a><br><sub>Selecting artwork for the same project</sub></td>
  </tr>
</table>

Prewritten branches and local rules can run offline. Share a playable package while keeping author notes, designer conversations and personal saves on your machine. Windows also supports [custom project files](tool/game_workshop/README.md) containing executable scripts. Only run projects you trust. [Explore a timeline](docs/images/studio/game-branches.png) · [See another scene](docs/images/studio/game-play.png)

<a id="agents"></a>

## Decide what to delegate

- Ask the **image assistant** to look up tags, arrange blocks or suggest prompt changes. Review proposed actions under your permission settings.
- The **writer, researcher and game designer** work in their respective workspaces. Ask for a source passage, a proposed edit or a playable scene. Studio bundles Pi 1.9.0.
- To connect an **external agent**, copy the [workspace instructions](docs/external-agent-session-2026-11-13.md) from the bridge settings or use the instructions for a single project. Krita has a separate switch. The external bridge can prepare an image draft. You start generation in Studio.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="Image assistant beside the canvas" width="100%"></a><br><sub>Image assistant beside the canvas</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="Selecting an area to repaint" width="100%"></a><br><sub>Selecting an area to repaint</sub></td>
  </tr>
</table>

<a id="install"></a>

## Download and update

Choose a package on [GitHub Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest). The interface is available in Simplified Chinese, Traditional Chinese, English, Japanese and Korean.

| Platform | Filename ends in | Installation |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | Recommended. Installs for the current user and creates shortcuts. |
| Windows 10 / 11 x64 | `_Portable.zip` | Extract to a dedicated folder and run `nai_launcher.exe`. |
| macOS 13.5+, Apple silicon and Intel | `_macOS_3.0.0_Portable.zip` | Move the app to Applications. Quit and replace it in Finder to update. |

**Before upgrading**, quit completely, including the Windows tray. Back up external manuscripts, galleries and any `user-data/`, `agent-data/`, `text-agent-data/` and `writing-studio-data/` folders beside the executable. Windows Setup and Portable 2.2.4 or later support in-app updates. Update older portable copies manually, keeping the data folders. Studio backs up older library indexes before migration. Read the [migration notes](CHANGELOG.md#300---2026-12-16) before downgrading.

macOS stores data in Application Support. The app is not notarized by Apple. If macOS blocks the first launch, verify the source and the release SHA-256, then check System Settings → Privacy & Security. Windows may show an unknown publisher warning.

**Accounts and costs**  ·  Studio is independent of NovelAI. Guest mode lets you organize files and read locally. Online generation requires your own account or a compatible service and may incur charges. Requests can send prompts, attachments or excerpts to your chosen provider. Review its data policy and the [NovelAI Terms of Service](https://novelai.net/terms).

<a id="guide"></a>

## Guides and builds

[Quick start](docs/guide/en/quick-start.md) · [Blocks](docs/guide/en/blocks.md) · [Style Explore](docs/guide/en/style-explore.md) · [Translation](docs/guide/en/translation.md) · [Tag Wiki](docs/guide/en/tags-wiki.md) · [Local search](docs/guide/en/rag.md) · [NAI Agent](docs/guide/en/nai-agent.md) · [Canvas](docs/guide/en/canvas.md) · [Gallery](docs/guide/en/gallery.md) · [Image tools](docs/guide/en/image-tools.md) · [FAQ](docs/guide/en/faq.md)

Use Git LFS and Flutter 3.47.7 to build from source. Windows also requires Visual Studio 2022 with Desktop development with C++ and NuGet. See the [build and packaging guide](DEVELOPMENT.md) for both platforms.

<sub>These screenshots use Studio 3.0 Flutter components with isolated demo data. Artist names, prompts, balances and agent activity are examples. Writing and game screenshots show the Chinese interface.</sub>

## Credits and license

This independent fork started from [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher) (MIT). Thanks to [Miint-Sunny](https://github.com/Miint-Sunny) for macOS support, gallery and generation improvements, and testing. Please [report issues in this fork](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues).

Style evolution is an independent Dart implementation inspired by the algorithm in [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0). Thanks to the QuickTagCloud community for the artist guides. The assistants use [Pi](https://github.com/earendil-works/pi) (MIT). Studio is available under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for bundled data, fonts and components.
