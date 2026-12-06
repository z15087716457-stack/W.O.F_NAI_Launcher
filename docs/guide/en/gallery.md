> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Gallery & Native Codex Atlas

Studio puts managing your own creations and discovering inspiration from online boorus and artist codices side by side: `Ctrl+2` for **Local Gallery** and `Ctrl+3` for **Online Gallery** (including the native **Codex Atlas**). From either view, you can reuse full parameters, extract reference images, or send assets straight to your creative workspace in one click.

## 1. Local Gallery

<img src="../../images/readme/en/gallery.webp" alt="Local Gallery" width="100%">

Open **Local Gallery** from the left sidebar (`Ctrl+2`), or pop it out into a **detached always-on-top resource window** to drag images directly into the Generation page anytime.

### Browsing & Comparison
- **Three-pane layout**: Libraries, collections, and folders on the left; continuous timeline in the center; complete metadata inspector on the right;
- **Three view modes & date scrubber**: Justified train view (uniform row heights with zero cropping—ideal for mixed portrait/landscape browsing), Grid, and Waterfall; group by day, month, or flat timeline, drag the right-edge date scrubber, or press `Ctrl+G` to jump straight to any date;
- **Slideshow & side-by-side comparison**: Select multiple renders of the same scene or different seeds to launch **side-by-side comparison** (great for culling rejects and spotting subtle differences) or a continuous **slideshow** (automatically pauses when you flip manually).

### Precise Search & Reverse Image Search
- Press `/` to focus the search bar (pressing `Enter` saves to search history); searches filenames, full weighted prompts, and character prompts;
- Multi-dimensional filters: NAI images only, model version (accurately distinguishes V4 / V4.5 / V5 Full vs. Curated), date range, and tags;
- With [Local Semantic Search (RAG)](rag.md) enabled, switch modes in the RAG menu between **Visual content only**, **Parameters**, and **Combined** to search by natural-language description, or click **Choose an image to find similar** to surface matching color palettes and compositions across tens of thousands of images.

### Painless Organization & Data Safety
- **Browse sources separated from save location**: Add or remove gallery folders freely in **Settings → Storage & gallery**—removing a source never deletes files on disk. New generations are automatically saved under `Uncategorized` inside your save directory;
- **Seamless migration tracking**: Move uncategorized images along with their folder to a new drive or directory and Studio automatically recognizes and preserves their original categories, image IDs, favorites, and tags;
- **Fast filing**: The Move / Copy dialog searches by folder name and path (showing parent paths for duplicate folder names); use `Ctrl+Click` (`⌘` on macOS) and `Shift+Click` to batch-move, archive, edit metadata, or file into infinitely nested collections;
- **Recoverable trash pool**: Deleted images go to the trash pool first so you can restore them anytime; actual disk cleanup happens on the next app restart.

On Windows, images, Vibes, and Precise Reference originals default to `user-data/images`, `user-data/vibes`, and `user-data/precise_refs` (any existing custom paths are preserved untouched).

### Full-Size Viewer & One-Click Reuse

<img src="../../images/readme/en/viewer.webp" alt="Full-size image viewer" width="100%">

- Handy shortcuts: double-click / `Space` / `Enter` to open viewer, arrow keys to navigate, `Delete` to remove, `Ctrl+A` to select all, `Esc` to clear selection. Defaults to **Fit** mode (small images scale up to 120% max), with a quick switch to **100%** native pixel view in the zoom menu to inspect fine detail;
- The details panel supports one-click **Reuse parameters**, partial text selection (`Ctrl+C` copies only the highlighted prompt text), one-click send to Img2Img / Vibe Transfer / Precise Reference / Reference library, or right-click **Place on canvas**. Dragging an image onto the Generation page opens an import checklist so you pick exactly what to apply (Seed is unchecked by default).

---

## 2. Native Codex Atlas (Find Styles, Check V5 Fidelity, Build Artist Mixes)

<img src="../../images/readme/en/online-codex.webp" alt="Online Gallery · Codex Atlas" width="100%">

Switch the source in the top-left of Online Gallery (`Ctrl+3`) to **Codex Atlas** to browse **15 community-curated QuickTagCloud codices** natively inside Studio—including single-artist atlases, artist-mix compilations, lighting & framing volumes, and atmosphere/scene lexicons:

- **Illustrated book shelf & style tree**: A cover-art book picker with version metadata, style-category tree browsing, sorting by popularity or source, an "originals only" filter, unified search across all 15 codices, and built-in tag glosses;
- **Deep Single-Artist Inspector**:
  - Inspect style notes, Danbooru post count, and **typical median weight** (know right away whether an artist usually sits around `0.6` or `1.2` before risking overfitting);
  - **V5 fidelity rating**: Tells you upfront how well NovelAI V5 recognizes that artist (Close match / Similar / Uncertain), saving trial-and-error Anlas;
  - **Multi-model example comparison**: Flip in place between example renders of the same artist across codices or between V5 and V4.5, toggle full originals, and inspect original generation metadata directly;
  - **Mix reverse-lookup & up to 20 similar artists**: See which artists others commonly pair with this one, plus up to 20 stylistically close alternatives or partners.
- **Bottom Tag Relay Dock (Live Artist-Mix Workbench)**:
  - `Ctrl+Click` (`⌘` on macOS) or `Shift+Click` favorite artists or tags to send them down to the Relay Dock;
  - Manage multiple presets, separate positive/negative channels, nudge individual weights (`+` / `-`), reorder left/right, deduplicate in one click, and switch output syntax freely between **NAI / SD / Plain tags**;
  - When ready, **overwrite or append** straight to your Generation page, or **save directly as a block** and send it into [Style Evolution](style-explore.md) for multi-generation breeding.

---

## 3. Online Gallery (Four Online Booru Sources)

<img src="../../images/readme/en/online.webp" alt="Online Gallery" width="100%">

Online Gallery supports five sources—**Codex Atlas, AI TAG, Danbooru, Safebooru, and Gelbooru**—automatically sorted by recent use and restored to your last active source on restart:

- **Tag search & rankings**: Reuses Ctrl Tag Expansion search, plus daily/weekly/monthly rankings and popular feeds;
- **Offline bookmarks & creator following**: Bookmark posts locally without logging into any site account; AI TAG supports favoriting creators and browsing their full paginated portfolio (automatically restoring your previous filter when you return);
- **Exact per-page metadata on multi-image posts**: When flipping pages inside a multi-image post, the right-hand inspector and full-size viewer sync strictly to the **current page's** prompt, character positions, and generation settings—copying, hover-translating, and sending to Generation all match the active page;
- **Blocklist & batch download**: Hide unwanted tags in one click and multi-select for batch downloads; hover translations for tags and prompts run strictly on demand without background requests;
- **NAI Agent integration**: [NAI Agent](nai-agent.md) can also inspect the online post you're viewing or query specific pages' metadata to draft Prompt Set cards or download images into your library.

Danbooru login and Gelbooru API credentials are stored locally on your machine only.
