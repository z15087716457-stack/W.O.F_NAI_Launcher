> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Gallery & Codex Atlas

## Local Gallery

<img src="../../images/readme/en/gallery.webp" alt="Local Gallery" width="100%">

Open **Local Gallery** from the left navigation bar (`Ctrl+2`).

**Browse**

- Library filters, collections and folders on the left; continuous timeline in the middle; full inspector on the right.
- Group by day, month or flat list; drag the date scrubber on the right or press `Ctrl+G` to jump to a date.
- Three layouts: justified rows (no cropping), grid and masonry, with adjustable thumbnail size and sharpness.
- Multi-select images to launch a continuous **slideshow** or **side-by-side compare**.

**Search**

- Search by filename or prompt (including full weighted strings and character prompts); press `/` to focus search and `Enter` to save to search history.
- Filter by NAI-only images, model version (distinguishing Full vs. Curated), date range and tags.
- With [Local semantic search](rag.md), search by visual meaning or find images visually similar to any picture.

**Organize**

- Browse sources and the generation output folder are managed separately in **Settings → Storage & Gallery** (removing a source never deletes files; saved outputs go to its `Uncategorized` subfolder).
- Moved uncategorized images are automatically detected so their categories, favorites and tags carry over seamlessly.
- Folders act as categories; Move / Copy dialogs support fast search by name and path.
- Favorites + unlimited nested collections; multi-select with `Ctrl+click` (`⌘` on Mac) and `Shift+click` for batch move, export, metadata edit and collection assignment.
- Deleted images go to the **Recycle pool** first so you can restore them; they are permanently purged on next launch.

On Windows, images, Vibes and Precise Reference originals default to `user-data/images`, `user-data/vibes` and `user-data/precise_refs` beside the app (custom paths remain intact and are never moved automatically).

**Reuse**

- Inspect full generation parameters, reuse settings in one click, or copy prompts (`Ctrl+C` / `⌘C` copies only highlighted text when a selection is active) and seeds.
- Send straight to img2img, Vibe Transfer, Precise Reference, reference libraries, or right-click **Place on canvas**.
- Dragging an image onto the generation page opens an import checklist (seed unchecked by default).

<img src="../../images/readme/en/viewer.webp" alt="Full image viewer" width="100%">

Shortcuts: click to select, double-click / `Space` / `Enter` to view full size, arrow keys to navigate, `Delete` to remove, `Ctrl+A` to select all, `Esc` to clear selection. The viewer defaults to **Fit** (scales large images down, caps small images at 120%); pick **100%** in the zoom menu for pixel-exact inspection.

## Native Codex Atlas

<img src="../../images/readme/en/online-codex.webp" alt="Online Gallery · Codex Atlas" width="100%">

Switch the source picker in the top-left of Online Gallery (`Ctrl+3`) to **Codex Atlas** to browse 15 community-curated QuickTagCloud codex books natively (single-artist codexes, style string collections, lighting/composition volumes and more):

- **Book selector & style tree:** Browse books with covers and version badges, navigate style trees, filter by originals, search across all books and view localized tag glosses.
- **Single-artist inspector:** Inspect style summaries, post counts, median weights, **V5 fidelity evaluations**, multi-model specimen comparisons, reverse string lookups and up to 20 similar artists.
- **Tag Relay Dock:** Multi-select artists or entries with `Ctrl+click` (`⌘`) or `Shift+click` into the bottom relay dock to tune weights, reorder, deduplicate and switch between NAI / SD syntax—then **replace or append** directly to the generation prompt, or save as a block.

## Online Gallery

<img src="../../images/readme/en/online.webp" alt="Online Gallery" width="100%">

Open **Online Gallery** from the left navigation bar (`Ctrl+3`). Sources sort by recent use and restore your last active source on restart.

- **Sources:** Codex Atlas, AI TAG, Danbooru, Safebooru and Gelbooru.
- **Browse:** Tag search (with Ctrl tag expansion), daily/weekly/monthly rankings and popular feeds.
- **Favorites:** Offline local favorites (no account required) and site favorites; AI TAG also supports favoriting authors and browsing all pages of an author's works.
- **Blacklist:** Hide unwanted tags.
- **Reuse:** Switching pages on multi-image posts updates that page's prompt, character positions and parameters in both the inspector and viewer; copy, translate and send-to-generation always reflect the active page.
- **Batch download** and on-demand hover translation for tags and prompts.

Danbooru credentials and Gelbooru API keys are stored strictly locally.
