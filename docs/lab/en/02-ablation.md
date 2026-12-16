[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/02-ablation.md">简体中文</a> · <a href="../zh-TW/02-ablation.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/02-ablation.md">日本語</a> · <a href="../ko/02-ablation.md">한국어</a></p>

# 02 · Artist ablation · Which omission clouds the glass?

Remove and restore tags to separate individual contributions from effects that appear only in a pair.

**Controls and setup**　[Style exploration and selection](../../guide/en/style-explore.md) · [Prompt blocks](../../guide/en/blocks.md) · [Canvas and history](../../guide/en/canvas.md)

## Set up

Restore settings from an original and save the complete recipe. Call four artist tags A through D in their original order. The letters are notebook labels. Use the still life below if needed.

### Prompt ingredients

~~~text
still life, glass bottle, striped cloth behind glass, single pear, plain wall, morning light
~~~

## Run the comparison

**1.** Split the four into temporary blocks. Lock the seed and keep the full mix. Define transparency before comparing. Can you see the stripes behind the bottle displaced through the glass?

**2.** From the full mix disable A, restore it, then disable B. These two tests are enough for a first pass. Pin each image and compare the center and rim at equal zoom.

**3.** If both lose refraction, start with C and D, then add A and B back in order. Repeat the strongest contrast on a second seed. Preserve order, brackets and adjacent weights.

<details>
<summary>Locked selection</summary>

<a href="../../images/readme/en/blocks-locked.webp"><img src="../../images/readme/en/blocks-locked.webp" alt="Locked selection" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

If ABCD and BCD refract but ACD and CD do not, compare B alone with no artist next. The mix implicates B. Its solo effect remains untested.

### What to check if it goes wrong

If removing A removes the bottle, record a composition change and simplify the background. If seeds disagree, keep the conditions with the finding and avoid a general claim.

### One more variation

Replace the glass with wet tiles. If only bright specks remain, you may have isolated a highlight treatment. Record separate hypotheses for refraction and glints.

**[What to record](README.md#sheet)**　Resolved artist mix and weights / pair IDs / traits that travel to new subjects

## Related experiments

- [03 Find what shifts before the lines get heavier](03-weights.md)
- [04 Eight scenes to test a style beyond portraits](04-transfer.md)

---

[← Previous](01-breed.md) · [Style research](README.md#g1) · [Creative Lab](README.md) · [Next →](03-weights.md)
