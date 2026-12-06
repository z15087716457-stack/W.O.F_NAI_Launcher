> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Local semantic search (RAG)

Standard search matches literal keywords; semantic search matches **meaning**. Once enabled, searching “rainy neon street” finds related tags (`rain`, `wet street`, `umbrella`), blocks, Wiki entries and similar images from your gallery.

**Everything runs strictly on your computer—nothing is uploaded.** RAG is optional and leaves all other features unaffected when off.

<img src="../../images/readme/en/settings-rag.webp" alt="Semantic search settings" width="100%">

## Where it works

| Source | What it does |
| --- | --- |
| Tag search & recommendations | Find tags by natural description; empty boxes fall back to local co-occurrence |
| Wiki search | Semantic search across Danbooru Wiki with exact name matches prioritized |
| Prompt blocks | Search saved blocks by meaning (titles, tags and text) |
| Multimodal gallery | Search Local Gallery by visual content or find visually similar images; NAI parameters get a separate text index |

Each source builds its own index and becomes searchable immediately once built under a single master RAG switch. Regular typing autocomplete still uses fast local name/alias matching with no model needed. NAI Agent uses `studio_search` for RAG, while `tag_query` and `tag_related` work offline without RAG.

## Setup

Open **Settings → Semantic Search** and follow the steps in order:

1. **Runtime:** On Windows, pick **CUDA** (NVIDIA GPU) or **CPU** (automatically falls back to mirror indexes if the official PyTorch index fails); Apple silicon Macs use the managed runtime with Auto / CPU options; Intel Macs can point to an existing compatible Python. This step installs Python and inference libraries only.
2. **Embedding model:** Only **EmbeddingGemma 2** is required for both text and images. Click **Download** for **one-click install** (with progress, size, speed, verification, cancel and resume), or point to an existing model folder.
3. **Turn on the master RAG switch** and click **Build index** on any source you want. Preview the scope and click **Start** manually—unbuilt sources never start on their own.

Indexing can be paused at any time with completed entries usable immediately, and updates incrementally thereafter. Clearing a source removes only derived vectors, leaving your files and models intact.

Try choosing **Visual only** in Local Gallery's RAG menu and searching “neon reflections on a rainy street,” or click **Find similar by image**.

## Settings

- **Device:** Auto, CUDA or CPU on Windows; Auto or CPU on macOS.
- **Python interpreter:** Uses the managed isolated runtime by default, or any compatible local `python.exe`.

## Upgrades & retries

Legacy tag indexes display an explicit upgrade option. After building and verifying the new index, only retired tag vectors are cleaned up while Wiki, blocks, gallery and translations stay intact. Interrupted builds keep partial progress—use **Resume / Retry**; only **Rebuild** clears existing vectors.

## FAQ

- **First build takes a while:** Hundreds of thousands of tags or thousands of images take time initially; pause and resume anytime.
- **Preparing step seems still:** Loading the model and existing vectors takes a moment.
- **No NVIDIA GPU?** CPU mode works too, just slower.
- **Are my images uploaded?** Never. Network access is only used when downloading the runtime or model.
