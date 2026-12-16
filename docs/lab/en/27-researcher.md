[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/27-researcher.md">简体中文</a> · <a href="../zh-TW/27-researcher.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/27-researcher.md">日本語</a> · <a href="../ko/27-researcher.md">한국어</a></p>

# 27 · Style research · Where does the glow come from?

Separate visible features, recorded tags and hypotheses worth testing.

**Controls and setup**　[NAI Agent for images](../../guide/en/nai-agent.md) · [Style exploration and selection](../../guide/en/style-explore.md) · [Codex Atlas and online galleries](../../guide/en/codex.md)

## Set up

Label four favorites and two rejects A–F from one subject. Show images first to a vision model, then share sanitized prompt excerpts preserving order and weights.

### A request to copy

> Review in two passes. First describe hair rim light, nose-shadow edges and background blur by image ID with visual evidence. After I provide prompts, list verbatim tags, co-occurrences and counterexamples separately. Propose two single-tag removals and what would disprove each hypothesis. Mark unknowns, avoid attribution and generate nothing.

## Run the comparison

**1.** Audit one claim manually. If A, C and E supposedly say backlighting, check originals. Count painted rims and literal tags separately.

**2.** Ask which image least fits. If the softest lacks the candidate artist, keep it as a counterexample and test lighting first.

**3.** Choose a recoverable mix for ablation. Compare with predictions and mark supported, conflicting or inconclusive.

<details>
<summary>Tag search results</summary>

<a href="../../images/readme/en/agent-card-tags.webp"><img src="../../images/readme/en/agent-card-tags.webp" alt="Tag search results" width="460"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

If an artist gets credit for glow, ask how many examples remain once backlighting tags are excluded. If none, seek a sample without backlight.

### What to check if it goes wrong

If all six share a batch, repeat on a different subject before adopting the recipe.

### One more variation

Keep the strongest counterexample alongside the recipe for future checks.

**[What to record](README.md#sheet)**　Inputs / original request / verifiable evidence / corrected inference / accepted items

## Related experiments

- [02 Artist ablation · Which omission clouds the glass?](02-ablation.md)
- [21 A taste journal without artist names](21-taste.md)

---

[← Previous](26-direction.md) · [Working with Agent](README.md#g6) · [Creative Lab](README.md) · [Next →](28-curator.md)
