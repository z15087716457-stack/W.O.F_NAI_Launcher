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

<h1 align="center">NovelAI desktop image generator</h1>

<h3 align="center">Illustrate a scene, write a book, or build a branching adventure</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=Download&color=2f80ed" alt="Download"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/Interface%20languages-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="Five interface languages">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center"><a href="#install"><b>Download 3.5</b></a>　·　<a href="#start"><b>First image</b></a>　·　<a href="#ideas"><b>Features</b></a>　·　<a href="#guide"><b>Guides</b></a>　·　<a href="CHANGELOG.md#350---2027-01-01"><b>Changelog</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>Report an issue</b></a></p>

**W.O.F NAI Studio** is a third-party NovelAI image generator for Windows and macOS. Write prompts and choose models and references on the left, compare results on the infinite canvas in the middle and revisit your history on the right. Save characters and styles as reusable blocks.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="Image generation and infinite canvas" width="100%">
</picture>

> This is an unofficial project and is not affiliated with NovelAI. Use your own NovelAI account and follow [NovelAI's Terms of Service](https://novelai.net/terms).

<a id="install"></a>

## Download

Choose the package for your computer on the [Releases page](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest).

| File | Who it's for |
| --- | --- |
| `WOF_NAI_Studio_Windows_3.5.0_Setup.exe` | **Best choice for most Windows users.** Installs to your user directory without administrator rights, with Start menu and desktop shortcuts. |
| `WOF_NAI_Studio_Windows_3.5.0_Portable.zip` | Keep the app in any folder, on a USB drive, or move it between PCs. Extract and run `nai_launcher.exe`. |
| `WOF_NAI_Studio_macOS_3.5.0_Portable.zip` | Universal package for Apple silicon and Intel Macs on macOS 13.5 or later. |

Both Windows editions support in-app updates. On Mac, move the extracted app to Applications. Quit and replace it in Finder to update. [Back up app data, external galleries and manuscripts](docs/guide/en/faq.md) before upgrading.

> **First launch**　The Windows installer is unsigned and the Mac app is not yet notarized by Apple. Each release includes SHA-256 checksums. Verify the source and checksum if the system shows a warning.

<a id="new"></a>

## What’s new in 3.5

**Agent sidebar**　Ask the Agent to look up tags before editing your prompt. Follow recent steps as it works, then click the elapsed time above the reply to revisit searches, reference images and intermediate messages. Scroll up to read without losing your place.

**Prompt edits and positions**　See additions and removals on separate lines or copy the revised prompt in full. Undo the latest individual prompt edit and redo it while the draft is unchanged. Toggle between the old and new character positions to compare them.

**Four new views**　In *Below Sea Level*, switch from the seawall to a rooftop 680 metres below the sea. In *Warm Bed*, watch the crown unfurl, then wait for the same pulse to reach your feet. Thirteen scenes now have two viewpoints.

> **Save any Style Explorer images you want to keep before upgrading.** On the first launch after upgrading and every launch thereafter, Studio clears images from the previous session that you did not like. Liked images, learned preferences and copies saved to your gallery are kept.

<a id="stories"></a>

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="Story workshop" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="Bookshelf" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/en/writing.md">Story workshop</a></b><br>Open a local Markdown manuscript and organize outlines and notes. The writer can continue a scene and the archivist can check earlier chapters. Review changes chapter by chapter and accept only what you like.</td>
    <td valign="top"><b><a href="docs/guide/en/writing.md">Bookshelf</a></b><br>Put one book on the shelf and keep reading that edition while you revise the draft. The reader remembers progress and bookmarks and offers six paper styles. Export manuscripts as TXT or EPUB.</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="Game workshop" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="Games" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/en/games.md">Game workshop</a></b><br>Connect scenes, choices and endings on a story graph. Give choices conditions and consequences. Request a missing backdrop or sprite and fill the request with art from the canvas or gallery.</td>
    <td valign="top"><b><a href="docs/guide/en/games.md">Games</a></b><br>Start with a character card or write an opening and let NovelAI or Pi host. Sprites, expressions, music and sounds can follow the story. Branch from an earlier save without losing the first ending.</td>
  </tr>
</table>

<sub>Screenshots use demo balances, prompts and conversations. Some illustrations show earlier versions.</sub>

**Test and share**　Playtesting uses a separate copy, so buying out a shop leaves the inventory in your save untouched. Prewritten branches work offline. Share a game package with players and keep the editable project for yourself. Windows supports importing and exporting [wof-game/1 projects](tool/game_workshop/README.md). Only open projects you trust.

[Writing and reading](docs/guide/en/writing.md) · [Making and testing games](docs/guide/en/games.md) · [Full release notes](CHANGELOG.md#350---2027-01-01)

<a id="start"></a>

## Generate an image in three steps

1. **Sign in.** Use your NovelAI account, API token or a compatible service. Guests can browse local images and look up tags.
2. **Generate.** Choose a model and write a prompt on the left. Review the estimated cost and click Generate or press `Ctrl+Enter`. Batches appear on the infinite canvas in the middle.
3. **Continue later.** Save artist mixes and character descriptions as blocks. Open a gallery original that contains generation data and reuse its settings to pick up where you left off.

See [Quick start](docs/guide/en/quick-start.md) for a walkthrough.

<a id="ideas"></a>

## What you can do

[Blocks](#mixes) · [Styles](#styles) · [Artists](#codex) · [Assistant](#assistant) · [Gallery](#archive) · [Editing](#editing)

<a id="images"></a>

### Text to image and character placement

**Describe a scene.** Type a few letters to find [tags and examples](docs/guide/en/tags-wiki.md), or [read a translation](docs/guide/en/translation.md) alongside your prompt. For two people at a bus stop, [set each person’s look, action and position](docs/guide/en/generation.md). One holds an umbrella on the left while the other runs in from the rain.

**Models and cost.** Choose V5, V4.5 or another available model. Estimates reflect dimensions, image count and steps. Studio warns when the V5 battery runs low and asks before switching to Anlas. Final charges come from the service.

### Infinite canvas, collapsible panels and 27 animated backgrounds

<img src="docs/images/readme/en/channel-themes.webp" alt="27 Canvas Backdrop Themes" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="Collapsible sidebars and frosted floating docks"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="Canvas display settings"></td>
  </tr>
  <tr>
    <td>
      <b>Collapsible panels</b><br>Drag the panels to the edges to make room for your art. Switch models, lock the seed and generate on the left. Preview your last four images on the right.
    </td>
    <td>
      <b>27 animated backgrounds</b><br>Choose from 22 real-time scenes and five text-art themes, or get a random one at launch. You can adjust panel opacity too.
    </td>
  </tr>
</table>

**Compare versions.** Pin a favorite on the [infinite canvas](docs/guide/en/canvas.md) and put new results beside it. Zoom out for the colors of the whole series or in for an expression or strand of hair.

Results arrange in batches across an infinite pan-and-zoom canvas (scroll to pan, `Ctrl+scroll` to zoom, WASD navigation, hold Space to compare before-and-after inpainting). → [Canvas guide](docs/guide/en/canvas.md)

<a id="mixes"></a>

### Prompt blocks · Write once, reuse often

<img src="docs/images/readme/en/blocks-library.webp" alt="Block library" width="100%">

Store artist tags, outfits, character descriptions and recurring phrases separately. In 3.0 you can insert a whole block with its selection rules or just the plain text to edit a few words.

- **Fixed.** Keep the same hair, eye color and little hair clip in every prompt.
- **Sequential.** Cycle through outfits one request at a time. A batch shows several takes on the same outfit.
- **Random.** Vary settings, weather or props by count and probability. Lock a street you like and let the weather keep changing.

**Keep an entire style.** A block can carry negative prompts, settings and multiple previews. Split a long prompt into temporary blocks to compare edits before saving a new version.

**A few ideas to try**

- **One character, many outfits. Or one outfit, many characters.** A varsity jacket, an evening dress and an oversized raincoat give one girl a wardrobe sheet. Dress your whole cast in matching aprons and their portraits look like the staff photos on a café wall.
- **A surprise guest in your travel pictures.** The itinerary is set. A flower market in the morning, the beach in the afternoon, a train home at night. The weather varies at random, and a ginger cat occasionally wanders into the picture. What if it follows her onto the last train?
- **Draw a story starter out of a hat.** A random job, place and action might give you a knight picking out a midnight snack at a convenience store. Now picture him trying to work the tongs in a pair of iron gauntlets.

→ [Prompt blocks](docs/guide/en/blocks.md)

<a id="styles"></a>

### Style exploration

Keep a favorite artist mix for a whole series, or see how the same character looks in different styles.

- Choose a library in Preferences. Add artist blocks and any extra style tags. Set up a scene in Image settings. You can use the same scene across libraries.
- Start with Auto. Switch to Explore to try more combinations or Refine to make smaller adjustments to a style you like.
- Check the estimated cost and press Enter to generate one image. Press L to like it or choose Dislike. If you are unsure, skip it. Skipping does not count as a dislike.
- Hold Space to compare with the last image you liked. Press R to see the recipe or S to save the image to the local gallery.

**A few ideas to try**

- **One seaside scene, three different moods.** A girl sitting on the beach in pale watercolor could be a page from a travel journal. Bold outlines and bright colors turn it into a summer soda ad. Deep blue and violet brushstrokes give it the feel of an album cover.

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="Small figure in mint ruins" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="White dress by dark blue water" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="Foreshortening against pink" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Style samples included in Studio</sub></p>

→ [Style exploration and selection](docs/guide/en/style-explore.md)

<a id="codex"></a>

### Codex Atlas and Tag Relay

<img src="docs/images/readme/en/online-codex.webp" alt="Online Gallery · Codex Atlas" width="100%">

**Codex Atlas** in the online gallery brings together community collections of artist samples, style mixes, lighting and composition. Like one artist’s lines and another’s colors? Combine the tags and vary their influence.

- **Artist viewer.** Compare an artist’s samples across models, check typical weights and V5 fidelity ratings, and find similar artists or mixes featuring that artist.
- **Tag Relay.** Collect artists and tags, adjust weights, reorder and remove duplicates. Switch between NAI and SD formats, replace or extend your prompt, or save the mix as a block.

→ [Codex Atlas and online galleries](docs/guide/en/codex.md)

### Lightweight translation, tag expansion & Tag Wiki

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="Bilingual prompt translation"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="Tag expansion"></td>
  </tr>
  <tr>
    <td>
      <b>Prompt translation</b><br>Lightweight translation is on by default. Click the translation icon to show or hide exact local matches below each tag. Translation blocks still support model translation and two-way editing. → <a href="docs/guide/en/translation.md">Guide</a>
    </td>
    <td>
      <b>Autocomplete and related tags</b><br>See definitions and spelling suggestions as you type. <code>Ctrl+click</code> to look up a tag and <code>Ctrl+drag</code> to find tags often used together. On Mac use <code>⌘</code>. → <a href="docs/guide/en/tags-wiki.md">Guide</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="Tag Wiki" width="100%">

**Tag Wiki.** Unsure how two similar tags differ? Look up definitions and common pairings offline in the bundled Danbooru Wiki. Load examples as needed and add useful tags to a block.

### Local semantic search (RAG) and image search

<img src="docs/images/readme/en/settings-rag.webp" alt="Semantic search settings" width="100%">

The optional EmbeddingGemma 2 component builds local indexes for tags, wiki entries, blocks and images. Choose the sources you need. A phrase like “a street after rain” can lead to English tags, a saved block or a previous picture. Assistants can search across indexed sources too.

**Find an old picture.** Remember the convenience store with its lights on at night? [Search by that description or a chat thumbnail](docs/guide/en/rag.md) even if you forgot the filename. If the original still has generation data, [reuse its settings](docs/guide/en/gallery.md) to continue.

<a id="assistant"></a>

### NAI Agent for images

<table>
  <tr>
    <td width="50%"><img src="docs/images/studio/agent-en-tools.png" alt="Tag search in progress" width="100%"></td>
    <td width="50%"><img src="docs/images/studio/agent-en-reply.png" alt="Final reply with a clickable elapsed time" width="100%"></td>
  </tr>
</table>

<sub>The 3.5 sidebar shows the same sample conversation during a tag search and after the reply.</sub>

Open **NAI Agent** in the image editor or Style Exploration. With the built-in Pi 1.12.0 and a model you configure, it can revise prompts, look up tags, split blocks, organize images and prepare references.

- **Review a turn.** CodeMode distinguishes planned calls from recorded results. Click the elapsed time to expand the turn, then click a tool to inspect its details.
- **Review edits.** View prompt changes in a diff, check character positions on a map and preview the images affected by a gallery operation.
- **Permissions and cost.** Choose Read-only, Ask, Auto or Full. Each generation or cloud image operation initiated by the assistant requires approval on a price card, even at zero estimated cost.
- **Prompt sets.** Compare outfits, expressions or storyboard shots. Each item has its own prompt, positions and settings. Import brings back the prompt. Generate on an item starts a single image.
- **Long conversations and extensions.** Jump to earlier messages in a long chat. Skills, MCP servers and CodeMode are supported.

**Plan a missing scene.** You have one picture of a girl running into the station and another of her on the last train. Ask [NAI Agent](docs/guide/en/nai-agent.md) to suggest prompts for a shot that shows how rushed she was. It might take just one dripping umbrella left behind on a bench.

**Write a story or make a game.** Who finds the umbrella? Continue the story in the [Story workshop](docs/guide/en/writing.md) and read it on your private shelf. Or bring the station and characters into the [Game workshop](docs/guide/en/games.md), add dialogue and sound, and let players decide whether to look for the owner or take the umbrella to lost property.

<sub>AI assistants require a separate model service with its own pricing.</sub>

→ [NAI Agent guide](docs/guide/en/nai-agent.md)

<a id="archive"></a>

### Local Gallery & Online Gallery

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="Local Gallery"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="Online Gallery"></td>
  </tr>
</table>

- **Local Gallery.** Search by date, filename, character or prompt. Choose a grid, masonry view or equal-height rows. Group favorites in nested collections, compare two images, play a slideshow or recover a picture from the deletion pool. Browsing sources are separate from the output folder.
- **Timeline and settings.** Zoom from a month to a moment on the right, hover for a preview and click to jump. Originals can restore the model, prompt and seed. If metadata is missing, the viewer explains why settings cannot be reused.
- **Online Gallery** Alongside native **Codex Atlas**, browse **AI TAG, Danbooru, Safebooru and Gelbooru** with per-page multi-image metadata, rankings, favorited authors, blacklists and one-click send to generation.

→ [Gallery guide](docs/guide/en/gallery.md)

<a id="editing"></a>

### Reference images, Director Tools, inpainting & upscaling

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="Inpainting editor"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="Upscaling"></td>
  </tr>
</table>

**Keep what works.** Use a [reference image](docs/guide/en/references.md) to guide a character’s likeness or redraw just a hand. You can also [extend a portrait into desktop wallpaper or remove the background for a sprite](docs/guide/en/image-tools.md).

- **Image to image and references.** Guide composition with a sketch. V4 and V4.5 support Vibe for color and brushwork. V4.5 and V5 support Precise Reference. V5 also accepts a clothing reference separately from the character.
- **Director Tools** Remove background, declutter, line art, sketch, colorize, emotion fix and local pixel alignment.
- **Inpainting editor** Full-screen editor with brush, smart magic wand, selection, clone stamp and layers—click “Apply & Generate” directly when done.
- **Upscaling.** NovelAI offers 2× cloud upscaling. Local choices include Real-ESRGAN and, on compatible Windows devices, RTX Video and SeedVR2. Local processing uses no Anlas.

Precise references take priority over Vibe. V5 pauses precise references during inpainting.

→ [Image to image, Vibe and Precise Reference](docs/guide/en/references.md) · [Image tools guide](docs/guide/en/image-tools.md)

<a id="desktop"></a>

### More features

- **Models.** Use V1 through V4.5 or V5. Write separate prompts for the background and each character, set their positions and make transparent sprites on supported models.
- **Image drafts.** Studio keeps up to 50 backups from the last seven days by default. You can check their size and clear old copies in storage settings.
- **Independent resource windows** Open and pin Local Gallery, Blocks, Vibes and Precise References in separate windows with one-click recall, automatic yield to main-window import dialogs and drag-to-workspace support.
- **Activity.** Revisit a day's images from the calendar and see which artists and models you used and how much Anlas you spent. Writing and adventures have separate daily charts, CSV exports and printable bookplates for the year.
- **External assistants and Krita.** Copy the instructions from Settings → Bridge & Integration to let an external assistant work on one project or search across workspaces and prepare image prompts. You start generation in Studio. Krita has its own switch.
- **Desktop polish** Unified 80%–150% UI scaling, Windows launch-at-login and legacy directory migration, customizable `F1` shortcuts, five interface languages and light/dark themes.

## Privacy & network

- **On your computer.** Local gallery browsing, organization, semantic indexing and local upscaling run on your device. Some tools need a model or runtime download on first use.
- **What providers receive.** Online generation sends prompts, settings and active reference images to your chosen service. Remote translators and assistants send relevant text, chat or attached images to the model provider you configure. It bills separately.
- **Other connections.** Online galleries, the codex, update checks and optional downloads need an internet connection.
- Auto-translation is off by default. Optional Danbooru online related tags send only the relevant tags, never full prompts.

See [FAQ](docs/guide/en/faq.md) for more details.

<a id="guide"></a>

## Guides

**[Browse all 16 guides](docs/guide/en/README.md)**

| Guide | What it covers |
| --- | --- |
| [Install and generate](docs/guide/en/quick-start.md) | Choose a package, sign in, check the cost and make a second version |
| [Generation settings and characters](docs/guide/en/generation.md) | Separate scene and character prompts, place subjects and test seeds |
| [Canvas and history](docs/guide/en/canvas.md) | Compare batches, pin a baseline, hide panels and review edits |
| [Autocomplete and Tag Wiki](docs/guide/en/tags-wiki.md) | Find aliases, related tags and visual examples |
| [Prompt translation](docs/guide/en/translation.md) | Local tag labels and translation blocks |
| [Prompt blocks](docs/guide/en/blocks.md) | Keep a character, cycle outfits, sample backgrounds and save presets |
| [Codex Atlas and online galleries](docs/guide/en/codex.md) | Compare artist samples, mix weighted tags and send them to the editor |
| [Style exploration](docs/guide/en/style-explore.md) | Compare styles, guide the next image and save your favorites |
| [Image to image, Vibe and Precise Reference](docs/guide/en/references.md) | Choose a starting image, style, character or outfit and check active inputs |
| [Inpainting, Director Tools and upscaling](docs/guide/en/image-tools.md) | Mask a region, extend a scene, extract lines and choose an upscaler |
| [Local Gallery and parameter reuse](docs/guide/en/gallery.md) | Add folders, filter by date or prompt and restore generation settings |
| [Local semantic and image search](docs/guide/en/rag.md) | Set up the runtime, index a source and find images by text or example |
| [NAI Agent for images](docs/guide/en/nai-agent.md) | Choose permissions, check a prompt diff and review a set of variants |
| [Writing and private bookshelf](docs/guide/en/writing.md) | Open Markdown, review revisions and publish to your own shelf |
| [Game library and workshop](docs/guide/en/games.md) | Start a roleplay or use your art in a branching scene |
| [Costs, backups and troubleshooting](docs/guide/en/faq.md) | Upgrade, migrate data, check usage and resolve sign-in issues |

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

- Forked from [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher) (MIT). Thanks to the original author for their open-source work. This fork is independent of upstream. Please report issues in this repository.
- Thanks to contributor [Miint-Sunny](https://github.com/Miint-Sunny) for macOS support, gallery and generation PRs and testing.
- Style evolution draws algorithmic inspiration from [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0) with an independent Dart implementation and no copied source code.
- Native Codex Atlas uses community-maintained QuickTagCloud codex datasets. Thanks to all codex curators.
- NAI Agent is powered by [Pi](https://github.com/earendil-works/pi) (MIT).
- Released under the [MIT License](LICENSE). Bundled datasets, fonts and components retain their respective licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
