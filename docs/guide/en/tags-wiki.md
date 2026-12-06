> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Tag Expansion, Smart Autocomplete & Tag Wiki

Studio ships with a complete offline Danbooru / e621 tag library, alias table, offline co-occurrence dataset, multilingual semantic glosses, and the local Danbooru Wiki. Look up tags, explore frequent pairings, and read definitions completely offline—and load illustrated Wiki section examples on demand when online.

## 1. Typing Autocomplete (Look Up as You Type)

Enabled by default in both the main prompt box and character prompt boxes (can be turned off individually in Settings):

- **Quiet & non-intrusive**: Triggers only when you actively type (starts from the first typed character; importing, pasting, or moving the cursor never pops it up accidentally, and IMEs wait until composition commits);
- **Up to 80 candidates + short definition sidebar**: Popup entries wrap cleanly without truncation, with post counts right-aligned on a single line. Selecting any candidate displays its short definition in the side panel so you never have to guess from English alone;
- **Local typo correction**: Misspell an English tag or alias and Studio offers instant spelling suggestions—press `Tab` or click to accept while `Enter` continues to insert a newline, and weighted tags automatically preserve their weight syntax;
- **Native multilingual adaptation**: The English UI shows original Danbooru English summaries and aliases offline; Japanese and Korean interfaces prioritize target-language caches with a clean fallback to English summaries.

## 2. Ctrl Tag Expansion: Search + Related Sidebar + Mini-Wiki + Illustrated Examples

When you want to dig deeper for tags or expand a simple concept into a rich scene, trigger **Tag Expansion** inside any prompt box (`Ctrl` on Windows, `⌘` on macOS):

<img src="../../images/readme/en/tag-expansion.webp" alt="Tag Expansion workbench: main search, related sidebar, mini-Wiki, and illustrated preview" width="100%">

As shown above, one unified popup connects four tools into a complete tag workbench:

1. **Main Search Bar (top-left)**: `Ctrl+Click` an existing tag (or trigger on empty space) to open. Searches English names, localized names, and aliases. With [Local Semantic Search (RAG)](rag.md) enabled, type any natural-language scene description (such as "starlit flower field at night") to recall matching tags by mood. The popup automatically avoids your cursor and selection, expanding upward or downward based on available space.
2. **Related Tags Sidebar (right)**: `Ctrl+Drag` to select a stretch of prompt text—or click the link icon on any search candidate—to open **co-occurring related tags** on the right. Color-coded category dots (General / Character / Copyright / Artist, etc.) and right-aligned post counts show at a glance what elements real artworks pair most often with your selection; press `Tab` or `Enter` to append them directly.
3. **Inline Mini-Wiki (bottom)**: Click any candidate to expand the **mini-Wiki** underneath—the top header cleanly lists core names, aliases, and a short summary, while the area below the divider preserves the full Wiki body and clickable links to related entries.
4. **Section Example Images & Full-Size Lightbox**: The mini-Wiki header includes an image toggle button. Open it to browse reference illustrations organized by real Wiki sections (Examples / Non-examples, etc.) with captions; click any thumbnail to open a high-resolution preview panel to the right (or below on narrow windows) with arrow-key navigation and zoom—**verify what a tag actually draws without ever switching to a browser**.

> Local Gallery search, Online Gallery search, blocklists, and Prompt Block editors all reuse this same `Ctrl` tag search.

## 3. Full Tag Wiki Page

<img src="../../images/readme/en/wiki.webp" alt="Tag Wiki" width="100%">

Open from **Tag Wiki** in the left navigation bar.

- Browse the official grouped category tree, or search entries by keyword / RAG semantic search; filter by **Has definition / No definition** and sort by popularity or name;
- Switch body view freely among **Translated / Original / Side-by-side** (requires configuring a Wiki translation model; auto-translation is off by default, and translations also include the [local matched glossary](translation.md#how-it-avoids-mistranslations-the-local-matched-glossary) so artist names aren't confused with everyday words);
- **Often appears with** lists high co-occurrence tags: left-click to jump to that entry, or **`Shift+Click` to collect the tag straight into a block**;
- Supports bookmarks, bookmark collections, and a pre-filled **Add to block** dialog; example images load strictly on demand only when you choose to view them.

Useful shortcuts: `/` focus search · `↑↓` switch entry · `Enter` add to block · `B` bookmark · `Alt+←/→` history back/forward.

## Practical Workflows: Snowball a Whole Scene from One Tag

1. **Expand a sparse prompt in three steps**: After writing your base subject `1girl, starry sky`, `Ctrl+Drag` across it to open the **Related Tags sidebar**, click in 3–4 high-co-occurrence accents like `milky way`, `shooting star`, `light particles`, and `lens flare`, then toggle the **mini-Wiki example images** for `lens flare` to make sure it won't blow out your highlights.
2. **Diagnose why generations keep drifting**: Some Danbooru tags sound harmless but are strongly correlated with a specific outfit or pose in training data. Whenever unwanted details keep sneaking into your canvas, `Ctrl+Click` the suspect tag to check its mini-Wiki definition and example images—you'll usually spot the culprit in seconds.
3. **Build reusable theme blocks while browsing**: Tour a few Tag Wiki category folders (lighting, composition, textures, expressions) and **`Shift+Click`** standout tags into a "Camera & Lighting" or "Material Textures" random [block](blocks.md) you can reuse in any future project.

## Data Sources & Updates

- Bundles merged offline Danbooru / e621 tag and alias datasets, an offline co-occurrence database, and ~54,000 multilingual semantic gloss entries;
- Optional online Danbooru related-tag lookup (sends only the target tag, never your full prompt; can be disabled in **Settings → Dictionaries & cache**);
- Manually check for tag & Wiki snapshot updates and inspect/clear caches in **Settings → Dictionaries & cache**—updates never download silently and always preserve your personal translations.
