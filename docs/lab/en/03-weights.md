[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/03-weights.md">简体中文</a> · <a href="../zh-TW/03-weights.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/03-weights.md">日本語</a> · <a href="../ko/03-weights.md">한국어</a></p>

# 03 · Find what shifts before the lines get heavier

Make a three-step comparison strip to find where pencil grain survives without muddy shadows.

**Controls and setup**　[Prompt blocks](../../guide/en/blocks.md) · [Codex Atlas and online galleries](../../guide/en/codex.md) · [Generation settings and characters](../../guide/en/generation.md)

## Set up

Fix one main artist and isolate the second as a weighted entry. Use just the first line as a shared subject for the artist test. The other two lines are optional follow-ups with the same pair.

### Prompt ingredients

~~~text
pencil drawing, ceramic cup, handle, folded napkin, cast shadow
pencil drawing, wire basket, white cloth, cast shadow
pencil drawing, curly hair, white collar, side light
~~~

## Run the comparison

**1.** Use the dock or prompt editor to set the second weight to 0.7, 1.0 and 1.3. Make one image per step with the same seed and size. Record the values in notes, keeping bare numbers out of the prompt.

**2.** Check the hole inside the handle, then hatching in the napkin shadow. Note when each changes. Paper grain may vanish while the handle still reads clearly.

**3.** If 1.0 is faint and 1.3 heavy, insert a single midpoint at 1.15. Set minimum, typical and maximum in a random block and preview four text draws.

<details>
<summary>Weight distributions and preview</summary>

<a href="../../images/readme/en/blocks-rules.webp"><img src="../../images/readme/en/blocks-rules.webp" alt="Weight distributions and preview" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Example log. At 0.7 the handle is open but shade is flat. At 1.0 hatching appears. At 1.3 the opening closes. For a comic test 1.0 at print size where hatching may merge.

### What to check if it goes wrong

If the strip looks uniform, check for a duplicate tag or disabled block. If the middle step looks strongest, test another seed. Visual response can be nonlinear.

### One more variation

Try the midpoint on wire and curls. If tight detail clumps, keep a gentler variant for dense textures.

**[What to record](README.md#sheet)**　Resolved artist mix and weights / pair IDs / traits that travel to new subjects

## Related experiments

- [02 Artist ablation · Which omission clouds the glass?](02-ablation.md)
- [05 Unlikely pairs · Paint a derelict factory like a picture book](05-collisions.md)

---

[← Previous](02-ablation.md) · [Style research](README.md#g1) · [Creative Lab](README.md) · [Next →](04-transfer.md)
