[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/rag.md">简体中文</a> · <a href="../zh-TW/rag.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/rag.md">日本語</a> · <a href="../ko/rag.md">한국어</a></p>

# Local semantic and image search

Remember an orange streetlight on a rainy night but not the filename? A gallery index supports visual search. Filename search and tag completion work without it.

## Start with one source

**1.** Open semantic search settings. On Windows choose CUDA for compatible NVIDIA hardware or start with CPU. Apple silicon uses the managed environment. Intel Macs can point to a compatible Python. Run the environment check.

**2.** Install EmbeddingGemma 2 or select its existing directory. Wait for verification. Enable search, choose Build index for Gallery, review scope and count and start.

**3.** Pause large jobs and try the indexed subset. Resume to keep progress. Rebuild starts over. Clearing a source removes its search index and leaves original files in place.

<a href="../../../docs/images/readme/en/settings-rag.webp"><img src="../../../docs/images/readme/en/settings-rag.webp" alt="Semantic search and index status" width="100%"></a>

## Choose what should match

- Choose visual search from the gallery RAG menu and try “orange streetlight on a rainy night”. For similar compositions, select an example image as the query.

- Use parameter search for known prompt details, combined search for both signals and visual search for images without metadata.

Tags, wiki, blocks and gallery have separate indexes. If results are missing, check the source and indexed count. Embeddings run locally. Materials shared with a remote assistant go to the selected model.

## Break a vague mood into three searches

For “the last days of summer together”, try three visual queries. Look for an empty classroom at sunset, white curtains blowing and a letter on a desk. Use each favorite as a visual query and see if the matches form a wide shot, medium shot and close-up.

## Try a short exercise

Hide the filename of a known target. Search by visible details, recorded prompt fragment and a similar picture. Note which queries put it in the first ten. If image search succeeds alone, check for missing metadata and the active search mode.

[Creative Lab](../../lab/en/README.md) · [24 Revival](../../lab/en/24-revival.md) · [25 Exhibition](../../lab/en/25-exhibition.md)

**Next**　[Local Gallery and parameter reuse](gallery.md) · [Autocomplete and Tag Wiki](tags-wiki.md) · [NAI Agent for images](nai-agent.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
