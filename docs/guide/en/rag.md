> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Local Semantic Search (RAG)

Standard keyword search expects you to remember exact English spelling; semantic search finds results by **visual meaning and concept**. Once enabled, you can type a natural-language phrase like "rainy neon alley" or drop in a reference image to find matching English tags, Wiki entries, saved blocks, and similar past artworks locally.

**All vector computation and retrieval run completely offline on your machine—no images or prompts are ever uploaded.** This is an optional module and turning it off has zero impact on the rest of Studio.

<img src="../../images/readme/en/settings-rag.webp" alt="Semantic search settings" width="100%">

## What Each of the Four Vector Indexes Does

| Source | Indexed Content | Everyday Experience |
| --- | --- | --- |
| **Tag semantic search & recommendations** | Complete local tag library (English names + aliases + semantic glosses + Wiki definitions) | `Ctrl+Click` inside a prompt to open Tag Expansion and search by visual mood or concept in natural language (powered by DanbooruSearch four-way recall and exact matrix scoring); automatically falls back to local co-occurrence pairings when the query is empty |
| **Wiki semantic search** | Local Danbooru Wiki body text | Look up usage notes by concept inside Tag Wiki, while exact tag name matches stay pinned at the top |
| **Prompt blocks** | Saved block titles, tags, and positive/negative text | Search blocks by *meaning* in both the Prompt Blocks library and the generation page's block dock—never lose track of a block just because you forgot its name |
| **Gallery multimodal** | Local Gallery image embeddings + NAI generation metadata text index | Supports **Visual content only** (find images by scene description), **Choose an image to find similar** (reverse image search), and **Combined / Parameters** cross-modal search |

Each source is indexed and maintained independently; once the master toggle is on, any indexed source is immediately ready to use. Regular typing autocomplete still uses instant local name/alias matching and does not depend on RAG.

## After Indexing: Both NAI Agent and External Agents Unlock `studio_search`

Many users assume RAG is just an upgrade for search boxes—in reality, **once your indexes are built, both the built-in NAI Agent and external MCP agents immediately unlock the `studio_search` cross-library semantic retrieval tool**, turning your entire tag library, Wiki, block collection, and local gallery into your AI assistant's long-term memory:

- **Automatic tool routing for tag lookup**: The agent uses `tag_query` for known English names or prefixes, `tag_related` for frequent co-occurring tags, and `studio_search(source="tags")` whenever you want to express a mood or composition without knowing the exact tag name. It can even adjust `popularity_weight` per call (lowering popularity to unearth niche, high-precision tags), restrict categories (`General`, `Artist`, etc.), or switch tokenization strategy—without changing your global settings.
- **Reverse image search & metadata review across your gallery**: Ask in chat: *"Find 5 favorited images in my gallery that match the current canvas composition and mood, then inspect the lighting tags and parameters I used back then."* The agent runs `studio_search(source="gallery", mode="visual")` to retrieve visually similar past works, then calls `image_read` to read their metadata for reference—or attaches them directly as Vibe / V5 Precise References.
- **Intent-based lookup across your block library**: Have hundreds of saved blocks and can't recall their names? Tell the agent: *"Find a few blocks in my library with cyberpunk night vibes or cinematic lighting, compare them, and insert the best fit into the draft."* It uses `studio_search(source="blocks")` to surface the right blocks immediately.
- **Semantic Wiki verification**: When unsure whether a niche framing or camera term has a real Danbooru tag, the agent uses `studio_search(source="wiki")` to locate the right entry and read the full Wiki text instead of inventing invalid tags.

> Building, upgrading, and clearing indexes are always triggered manually by you in **Settings → Semantic search**. The agent only reads existing vectors and never builds or deletes indexes on its own. If a source hasn't been indexed yet, the agent will clearly let you know so you can index it in Settings.

## Creative Workflows & Ideas

1. **"Mental Picture → Exact Tags" with zero friction**: Picturing an "abandoned glass dome greenhouse overgrown with glowing moss"? No need to open an external translator—type the scene description straight into Tag Expansion and click in the matched `overgrown`, `conservatory`, `bioluminescence`, and `sunbeam` tags.
2. **Revive your back-catalog style assets**: Once your gallery grows into the thousands, pick **Visual content only** in the Local Gallery RAG menu and search for "warm window on a snowy night", or pick a favorite piece and click **Choose an image to find similar**. Instantly pull up past artworks sharing the same palette and lighting, extract their artist strings into a new block, or feed them into [Style Evolution](style-explore.md).
3. **Curate visual reference collections with NAI Agent**: Ask the agent to use `studio_search` to surface every "backlit silhouette" or "red traditional outfit" artwork across your gallery, then batch-organize them into a new collection using the gallery tool (with one-click undo).
4. **Rich, non-repetitive scene dressing for multi-beat sets**: When drafting a multi-scene [Prompt Set card](nai-agent.md#2-prompt-set-cards-for-storyboards-outfit-try-ons-and-framing-matrices), have the agent use semantic search to pick distinct environmental details and camera language for every scene instead of repeating generic `cinematic lighting` six times.

## Setup & Indexing

Open **Settings → Semantic search** and follow the three steps in order:

1. **Runtime environment**:
   - **Windows**: Choose **CUDA** for NVIDIA GPUs, or **CPU** without a discrete NVIDIA GPU (supports retrying from a backup mirror if the official PyTorch index fails);
   - **Apple Silicon Mac**: Uses an automatically installed standalone environment; choose **Auto / CPU**;
   - **Intel Mac**: Can detect and point to an existing compatible local Python installation.
   This step only installs Python and inference dependencies—it does not download the model yet.
2. **Embedding model**: Everything runs on a single unified model, **EmbeddingGemma 2** (handles both text and images). Click **One-click download & install** to monitor progress, file size, speed, and checksum verification, with mid-download cancellation and resume support; you can also point directly to an already downloaded local model folder.
3. **Enable the master toggle and build indexes**: Click **Build index** on any source row you want to use, review the item count preview, and click **Start**.

Indexing can be paused at any time, and everything indexed so far becomes searchable right away. Newly generated images and edited blocks are updated incrementally. Clearing a source index only removes derived vector files—never your original images, blocks, or models.

## Upgrades & Recovery

- **Upgrading legacy tag indexes**: When an older tag index is detected, the UI provides an explicit upgrade action. Once the new index finishes and passes verification, only retired tag data for that model is cleaned up—Wiki, blocks, gallery indexes, and your custom translations remain intact.
- **Resuming after interruptions**: If a download or indexing run fails partway through, keep your progress and click **Resume / Retry** to continue from where it stopped; data is only wiped if you explicitly choose **Rebuild**.
- **No discrete GPU?**: CPU mode works out of the box. Initial indexing takes longer, so pausing and resuming in batches is recommended.
