<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>English</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI desktop image generator</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>Download 3.0</b></a>　·　<a href="docs/guide/en/README.md"><b>All guides</b></a>　·　<a href="docs/guide/en/quick-start.md"><b>First image</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>What’s new</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>Report an issue</b></a></p>

**W.O.F NAI Studio** is an unofficial desktop app for making images with NovelAI on Windows and macOS. Start with a sentence or open an older piece. Reuse a style you like, give your character a new outfit and take them to a different place.

Online generation requires your own NovelAI account or a compatible service. You can organize local images, look up tags and save favorite prompts before signing in.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="Image generation and infinite canvas" width="100%">
</picture>

<p align="center"><sub>Set the model, prompt and characters on the left. Compare images in the center and revisit batches on the right.</sub></p>

<a id="ideas"></a>

## What can you make with Studio?

| I want to… | For example |
| --- | --- |
| **[Draw a scene I have in mind](#images)** | Draw two people waiting for a bus in the rain. Give one a red coat and the other a blue umbrella, then place them separately. |
| **[Find a style I like](#styles)** | See how the same character might look in crisp comic lines, soft watercolor or thick brushstrokes. |
| **[Make a character series](#mixes)** | Save the character description and rotate everyday clothes, formal wear and a raincoat for a wardrobe sheet. |
| **[Finish a favorite image](#editing)** | Fix a hand, extend a portrait into desktop wallpaper or remove the background for a game sprite. |
| **[Pick up an old drawing](#archive)** | Search for “a convenience store lit up at night.” If the original still contains its settings, load them and carry on. |
| **[Plan the next image with AI](#assistant)** | Show the assistant two pictures and ask what happened in between. Get a few prompts for the missing scene. |
| **[Tell a story with my art](#stories)** | Write a story about your character or use backgrounds and sprites in a game where friends choose the ending. |

<a id="images"></a>

## Draw a scene I have in mind

Describe the scene you want. To get streetlights reflected on wet pavement, look up “reflection” and browse tag suggestions, meanings and examples. Translations alongside a long prompt make it easier to find the few words to change for a morning version.

For a shared scene, describe the station and weather once. Give each person their own appearance, outfit, action and position. Put the red coat on the left and the blue umbrella on the right. Have one person turn around and the scene can become a reunion.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="Tag search, related words and examples" width="100%"></a><br><sub>Tag search, related words and examples</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="Prompt translation" width="100%"></a><br><sub>Prompt translation</sub></td>
  </tr>
</table>

<details>
<summary>Tag suggestions, translation and keeping two characters’ colors separate</summary>

### From “damp” to visible details

“After the rain, the station lights reach all the way to her feet” could mean a reflection in wet paving, a halo in the mist, or droplets on a lens turning distant headlights into soft spots. Keep one version for each interpretation and you have a meaningful first comparison.

~~~text
rain, puddle, reflection, wet pavement
mist, backlighting, light rays
water droplets, out of focus, bokeh
~~~

Ctrl-click a tag (⌘ on Mac) for aliases and definitions, or drag-select a group to see common companions. Read examples and counterexamples to distinguish drops on the lens from wet hair. Shift-click useful related tags into a block. A local index also lets you search by description.

**Try these tags in sunshine.** Drop the rain but keep the reflection. You may get wet sand at low tide or a freshly washed street. Lose the night but keep backlight and haze and the station may look like early morning. That same block could be useful at a summer pool.

### When two characters trade colors

Disable the person on the right. Does the left character still get the blue umbrella? If so, inspect the shared prompt and fixed blocks. If the problem appears only with both enabled, spread the anchors and keep color and object in the same character field. Objects can have positions too. Try a glowing vending machine on the left and a lone passenger on the right.

Inline translation sits beneath the English. Refresh changed phrases only. For long V5 passages or sections, keep the source visible. Switch to translation blocks to try a rewrite and check its English before applying.

</details>

[Generation settings and characters](docs/guide/en/generation.md) · [Autocomplete and Tag Wiki](docs/guide/en/tags-wiki.md) · [Prompt translation](docs/guide/en/translation.md)

<a id="styles"></a>

## Find a style I like

Browse artist samples in Codex Atlas. Like the linework of one artist and the colors of another? Put both artist tags in the same prompt and see what comes through in the picture.

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="Small figure in mint ruins" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="White dress by dark blue water" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="Foreshortening against pink" width="100%"></a></td>
  </tr>
</table>

<sub>These three style samples ship with the project. Open any image for a larger view.</sub>

You can also choose by eye in Style Exploration. Pick your favorite results and Studio suggests new combinations of the artist tags behind them. Save a look with previews, prompts and settings. Next time, choose a style for a new character by browsing your own pictures.

<details>
<summary>Find artists, blend styles and keep a favorite mix</summary>

**Pick three artists out of twenty and there are already 1,140 unordered combinations.** Then come order, weights, year, medium and lighting tags. You probably don’t want to render all 1,140. Studio gives you ways to follow a promising surprise and narrow the field.

### Start with one sample and discover an unlikely artist pairing

If you want loose pencil lines with clean blocks of flat color, search for the linework and palette independently. In Codex Atlas, browse individual artists, existing mixes, lighting and composition collections. Compare available V4.5 and V5 samples for the same artist. Median weights give you a starting point and the V5 assessment helps shortlist candidates.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="Codex Atlas and Tag Relay Dock" width="100%"></a><br><sub>Codex Atlas and Tag Relay Dock</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online.webp"><img src="docs/images/readme/en/online.webp" alt="Online sources and results" width="100%"></a><br><sub>Online sources and results</sub></td>
  </tr>
</table>

Open an entry and follow similar artists for alternatives. Look up mixes containing that artist for complementary choices. Send both groups to the Tag Relay Dock. Separate positive and negative tags, remove duplicates, reorder and adjust weights. Keep variants to switch between, or copy in NAI, SD or plain-tag syntax.

### Cross the mixes and choose what survives

Suppose you like how artist A draws hair. Keep A in every mix and let Studio vary the other artists to explore backgrounds and colors. Select the pictures you like to build the next round of combinations.

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="Candidates, lineage and artist weights" width="100%"></a>

- **Explore** · Try wider weight changes, more crossover and fresh artists. Judge color masses and silhouettes at thumbnail size. One awkward hand needn’t disqualify an interesting style.

- **Balanced** · Check tags common to favorites. Lock A and exclude one other artist. If backgrounds suddenly empty out, you have a lead to test again.

- **Refine** · Keep the current lineup and adjust weights without adding or removing artists. Enlarge two favorites and inspect eye highlights, hair edges and shadow transitions.

**Revisit an earlier generation.** Suppose generation four has your favorite portrait and generation two has the most spacious sky. Reopen the second, select it alongside the newer portrait and try a separate lineage. The model receives a remixed prompt. Inspect the result to see which qualities actually carried through.

Finally change the seed, subject and time of day. Save a lucky shot with its seed. Put a mix in your regular library if its character survives a change of subject. Throughout the experiment you can adjust tags and weights without collecting a dataset or training a LoRA for each idea.

</details>

[Codex Atlas and online galleries](docs/guide/en/codex.md) · [Style exploration and selection](docs/guide/en/style-explore.md)

<a id="mixes"></a>

## Make a character series

If you draw the same character often, it’s easy to forget a hair clip or an eye color when retyping the description. Save those details together as a prompt block, then insert them all in one click.

Make four travel postcards. Keep short hair and a red scarf, then cycle through a dawn pier, an afternoon flower market, a mountain road at dusk and a small inn at night. Let the weather change at random. An unexpected snowfall at the flower market might turn out to be your favorite.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="Block library with previews" width="100%"></a><br><sub>Block library with previews</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-dock.webp"><img src="docs/images/readme/en/blocks-dock.webp" alt="Block sidebar" width="100%"></a><br><sub>Block sidebar</sub></td>
  </tr>
</table>

<details>
<summary>Rotate outfits, vary the weather and save favorite styles</summary>

**Try three outfits on one character.** Keep appearance in a fixed block. Put a raincoat, sweater and uniform in a sequential block, one outfit per request. To test styles instead, lock the outfit and randomize the artist block.

### One character, six outfits, four kinds of weather

When building a character sheet, each new outfit can bring a new hairstyle, camera angle and lighting. Split the prompt into blocks and decide which ones are allowed to change in this round.

- **Fixed** · Put facial features, hair, eyes and a signature charm in the character field. Keep framing, stance and background color in the base prompt.

- **Sequential** · Give each of six outfits one entry. It advances once per request, so four images in a batch give you four takes on the same outfit.

- **Random** · Draw sun, rain, snow or fog. Add a separate low-probability wind block for a lifted scarf, a moving hem or a passing leaf.

**Use the same blocks in two ways.** Lock the weather and make six requests for the sheet. For an illustration series, let weather vary. If a white dress disappears beautifully into thick fog, lock both values and vary only the framing. Try a shoe emerging from the mist or an umbrella seen from a balcony.

To cover all 24 pairings, lock one weather type at a time and run the six outfits in order. Random draws can repeat. Preview four text draws under the current rules without spending Anlas before you generate.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-sequential.webp"><img src="docs/images/readme/en/blocks-sequential.webp" alt="Sequence and next entry" width="100%"></a><br><sub>Sequence and next entry</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-rules.webp"><img src="docs/images/readme/en/blocks-rules.webp" alt="Weight distributions and preview" width="100%"></a><br><sub>Weight distributions and preview</sub></td>
  </tr>
</table>

### Build a style book you can draw from

A style block can keep prompts, negatives, settings and several previews. Give every mix a daylight shot, a night scene, a portrait and a wide group shot. Drag the most distinctive one to the cover. For a night illustration, compare how each mix treats black. Which keeps detail in shadow? Which turns distant lights into solid patches of color?

After insertion, apply attached parameters when you want the saved size and steps. Insert plain text for a single lighting phrase, or experiment in a temporary block and compare with the original before saving a variant.

</details>

[Prompt blocks](docs/guide/en/blocks.md)

<a id="editing"></a>

## Finish a favorite image

Love the expression but need to fix a few fingers? Brush over the area to redraw just that part. To turn the same portrait into a desktop wallpaper, extend the sides and continue the windows, street and sky beyond the frame.

Bring a rough sketch to guide the composition and a portrait to guide the character’s appearance. With V5 you can also provide a separate clothing reference to see how a jacket might look on your character.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="Precise Reference types and strength" width="100%"></a><br><sub>Precise Reference types and strength</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="Inpaint editor" width="100%"></a><br><sub>Inpaint editor</sub></td>
  </tr>
</table>

<details>
<summary>Choose references, extend a scene, remove backgrounds and upscale</summary>

### Three jobs for a rough sketch, a character sheet and a coat

Suppose you have a rough overhead sketch, a character sheet and a coat photo. Use the sketch for image-to-image layout, the sheet as a character reference and the coat as a V5 outfit reference. Disable clothing on the character reference so the old shirt competes less. Test angle and scale with a small image first.

**Try moving color across subjects.** With Vibe on V4 or V4.5, use a rainy city as a reference for an indoor still life. The edge of a drinking glass might pick up a cool reflection like the light of a street sign. Reduce strength or information extraction if too much of the street comes along.

V4.5 uses either Vibe or Precise Reference per request. V5 offers character, style, combined and outfit references with individual strengths. Active precise references affect Turbo and pause during V5 inpainting. Check the active inputs and model if a reference seems ignored.

### One portrait, a wallpaper, an avatar and a cutout

- **Wallpaper** · Widen the canvas on one side and mask the blank area and seam. Extend the station roof, rails and wires. Leave room for desktop icons. If lines break, join them with the clone stamp before inpainting the texture.

- **Avatar expressions** · Keep the original and try expression changes in Director Tools. If only an eyebrow should move, narrow the mask to the eyes. Compare with the original for unintended changes in bangs or eye color.

- **Cutouts and sprites** · Check hair against a checkerboard after background removal. Inspect the smart wand’s selection, then paint fine edges by hand. Try local Pixel Snap when pixel-art squares turn out uneven at full size.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-director.webp"><img src="docs/images/readme/en/tools-director.webp" alt="Director Tools" width="100%"></a><br><sub>Director Tools</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-upscale.webp"><img src="docs/images/readme/en/tools-upscale.webp" alt="Upscaling options" width="100%"></a><br><sub>Upscaling options</sub></td>
  </tr>
</table>

Pick a patch of fabric, eyelashes or lettering as a test before upscaling. Start with bundled Real-ESRGAN. Supported Windows GPUs can also use RTX Video or SeedVR2. Check storage and VRAM before downloading extra models. Compare pencil lines side by side, since extra sharpness can turn soft marks into hard edges.

</details>

[Image to image, Vibe and Precise Reference](docs/guide/en/references.md) · [Inpainting, Director Tools and upscaling](docs/guide/en/image-tools.md) · [Canvas and history](docs/guide/en/canvas.md)

<a id="archive"></a>

## Pick up an old drawing

Look up an older picture by date, filename, character or prompt. Open the original and reuse the settings stored in it. If you want the same style for someone new, take just the artist tags.

Forgot the name? Once the local gallery is indexed, describe what you remember or use a thumbnail from a chat to find similar images. Put a few versions on the same canvas. Zoom in for the eyes and out for the colors.

<a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="Local Gallery and parameter reuse" width="100%"></a>

<details>
<summary>Visual search, side-by-side comparisons and second displays</summary>

### An old image with no prompt can still lead somewhere

You remember a tiny figure, dusk and one very bright window. You never wrote “lonely” in the prompt and forgot the date. Search by that description in visual mode. If all you have is a compressed chat thumbnail, search for similar images. Once you find the original, inspect its model, artist tags, character prompts and seed in the viewer.

**Look at the ten neighboring results too.** There might be an aquarium after hours, a convenience store after rain and a train at a crossing. They all have a small warm patch surrounded by a field of cool color. Save them to a collection called “Someone in the distance”. Now you have a direction for that snowy landscape.

Local semantic search uses EmbeddingGemma 2. Index tags, wiki, blocks and images separately. Search visually for appearance, by parameters for the words you wrote, or combine both. Similarity gives leads when metadata is missing. Exact settings require a file that still carries them.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="Viewer metadata and reuse button" width="100%"></a><br><sub>Viewer metadata and reuse button</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-rag.webp"><img src="docs/images/readme/en/settings-rag.webp" alt="Semantic search and index status" width="100%"></a><br><sub>Semantic search and index status</sub></td>
  </tr>
</table>

### Use the canvas as a contact sheet

Pin the first image. Zoom out with Ctrl and the wheel as batches arrive and see which silhouette stays readable at thumbnail size. Return to 100% for hair, texture and expression. Compare two finalists side by side, or play a slideshow to judge a whole set’s palette and rhythm.

Drag the sidebars to the edges to keep a few controls floating over the canvas. Open the gallery, blocks, Vibe or references in always-on-top windows and drag in alternatives. With two monitors, leave the materials on one and the canvas on the other.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/hero-collapsed.webp"><img src="docs/images/readme/en/hero-collapsed.webp" alt="Canvas with collapsed panels" width="100%"></a><br><sub>Canvas with collapsed panels</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/channel-themes.webp"><img src="docs/images/readme/en/channel-themes.webp" alt="Visual themes" width="100%"></a><br><sub>Visual themes</sub></td>
  </tr>
</table>

There are 14 real-time scenes and five character-art themes. Try a warm portrait against the sea railway and the wintry wasteland. Notice how the surroundings change your reading of its brightness. Switch to a neutral background for the final check. These display choices stay out of the image file.

</details>

[Local Gallery and parameter reuse](docs/guide/en/gallery.md) · [Local semantic and image search](docs/guide/en/rag.md) · [Canvas and history](docs/guide/en/canvas.md)

<a id="assistant"></a>

## Plan the next image with AI

Connect a model that supports tools to NAI Agent on the generation page. Ask it to look up tags, sort out a long prompt or suggest compositions. If you have the opening and ending but need a scene in between, try this request.

> A girl runs into the station. In the next picture she’s on the last train. Suggest three pictures with no people in them that would show how close she came to missing it.

A torn ticket at the gate, doors sliding shut or an umbrella still dripping on a bench could all bridge the gap. Pick the umbrella and you have a new question for the next picture. Who finds it the following morning?

<a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="Image assistant beside the canvas" width="100%"></a>

Image review needs a model that accepts images. Referenced material goes to your selected service, which bills separately. Read the suggestions first and import the prompt you like.

<details>
<summary>More requests you can send to the assistant</summary>

### 01　Untangle a prompt you’re afraid to touch

> Split my prompt into temporary blocks for artists, characters, clothing, action, environment and lighting. Preserve text, separators and weights. List possible conflicts separately. Keep every tag for now.

Review the analysis, then switch to Ask for edits. Inspect the diff for deliberate choices. Backlight and fill light can coexist if you want a bright rim and a readable face. Keep both and disable the environment block to isolate its effect.

### 02　Ask about your own image archive

> Find five night scenes close to this image. Show thumbnails. Separate tags read from the originals from descriptions inferred by looking. Find the closest block in my library and leave the library unchanged.

With the corresponding indexes ready, the assistant can search images, blocks, wiki and tags. Review matches before adding a batch to a collection. Image inspection needs a vision model. Check what images and context you share with external providers.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-tags.webp"><img src="docs/images/readme/en/agent-card-tags.webp" alt="Tag search results" width="100%"></a><br><sub>Tag search results</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-gallery.webp"><img src="docs/images/readme/en/agent-card-gallery.webp" alt="Gallery batch review" width="100%"></a><br><sub>Gallery batch review</sub></td>
  </tr>
</table>

### 03　Explore the camera without rewriting the scene

> Keep the cast, action, weather and artist tags. Try eye level, a reflection in a puddle, a view through a train window and an overhead view. Mark what changes in each version.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-promptset.webp"><img src="docs/images/readme/en/agent-card-promptset.webp" alt="Prompt Set card" width="100%"></a><br><sub>Prompt Set card</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-diff.webp"><img src="docs/images/readme/en/agent-card-diff.webp" alt="Prompt diff" width="100%"></a><br><sub>Prompt diff</sub></td>
  </tr>
</table>

Edit each entry’s prompt, positions and settings. Save the sequence as a block. Import to edit first. Generate on a scene requests that image. Cloud image actions initiated by the assistant require price confirmation even when the estimate is zero.

</details>

[NAI Agent for images](docs/guide/en/nai-agent.md)

<a id="stories"></a>

## Tell a story with my art

Bring characters and backgrounds into the game workshop and add dialogue, choices and sound. For a longer story, organize character notes and chapters in the writing workspace. Read it on your private shelf or export TXT and EPUB.

The night shift on the thirteenth floor begins in a single room. At 12:12 a.m. the intercom buzzes. An open logbook sits on the desk. Do you answer, or read what the last guard wrote?

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="Night shift playtest" width="100%"></a>

Here’s one way to continue. Reading the log reveals who called, but the call ends. Answering gets you a key with no explanation of what’s behind the door. Both paths lead to the same corridor. The player sees the same lamp with different knowledge. Reuse the background and change one line, a sound or the character’s expression.

<details>
<summary>Make a game with two sprites or turn a story into a book</summary>

- **Start with art.** Connect scenes and choices in the workshop. Set clue conditions and time costs. Fill the art list from your canvas or gallery. Repaint an expression instead of redrawing a background for every route.

- **Play first.** Start a roleplay with a character card and lorebook. Choose NovelAI or Pi as host. Save just before a decision, then return and try answering differently.

- **Test and share.** Play through both endings in a preview copy and publish to your local library. Test changes in a new game while older saves retain their version. Authored branches work offline. Review assets and public fields before export.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="Story graph" width="100%"></a><br><sub>Story graph</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="Art assignments" width="100%"></a><br><sub>Art assignments</sub></td>
  </tr>
</table>

### Turn a series of images into a book

The writing studio opens a local Markdown folder. Keep the novel, side stories, character notes and stray ideas in one workspace. Pick a book to continue or select a sentence and ask the researcher to check earlier chapters.

> In chapter seven she says she’s never seen the sea. Does she see it firsthand in the first three chapters? List the lines and chapters. Separate dreams and secondhand accounts. Leave the text alone.

Read the cited lines before deciding which chapter to revise. Review chapter diffs separately. Manuscript saves and shelf updates are independent. Bookmark the first edition as you read, rewrite chapter seven three times and still read the earlier edition on the shelf. Refresh it when ready or export TXT and EPUB.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="Project and manuscript" width="100%"></a><br><sub>Project and manuscript</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="Private bookshelf" width="100%"></a><br><sub>Private bookshelf</sub></td>
  </tr>
</table>

</details>

[Writing and private bookshelf](docs/guide/en/writing.md) · [Game library and workshop](docs/guide/en/games.md)

<a id="desktop"></a>

## Small features worth finding

- **Browsing** · Zoom from months down to individual timestamps. Use justified rows for mixed orientations, grids for character sets and masonry for tall art. Collections can bring together pictures from different drives.

- **Desktop** · Choose light or dark mode, five languages and 80%–150% interface scale. F1 shows shortcuts. Windows can start in the tray. Back up image folders and workspaces separately when changing devices.

<details>
<summary>Statistics, online galleries and external tools</summary>

- **Creation history** · Use the calendar to revisit a day and inspect images, models, frequent artists and usage trends. Compare favorites from two months to see whether your style changed or just your subject matter.

- **External tools** · Retouch in Krita or use MCP, the bundled `studio-bridge` and skills to let an external agent find assets and prepare drafts. Connect a single project or use the global instructions in bridge settings to work across manuscripts and game assets. Start generation inside Studio.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/stats.webp"><img src="docs/images/readme/en/stats.webp" alt="Usage statistics" width="100%"></a><br><sub>Usage statistics</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-agent.webp"><img src="docs/images/readme/en/settings-agent.webp" alt="Assistant and tool settings" width="100%"></a><br><sub>Assistant and tool settings</sub></td>
  </tr>
</table>

**More to explore.** Browse AI TAG, Danbooru, Safebooru and Gelbooru in Online Gallery. See the [reader](docs/images/studio/reading-toc.png) and [branch view](docs/images/studio/game-branches.png) or read the [external agent setup](docs/external-agent-session-2026-11-13.md).

</details>

### What stays local and what goes online?

Bundled tag definitions, library organization, reading, index computation and local upscaling can run on your device. Component downloads, online galleries, atlas entries and external examples use the network. Generation sends prompts and active images to your chosen service. Translation, image analysis and writing use the models you configure with their own billing.

Before sending, review size, count, steps, reference encoding and V5 battery. You can enable a high Anlas warning. Estimates may differ from third-party billing, so check your provider’s actual usage.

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
