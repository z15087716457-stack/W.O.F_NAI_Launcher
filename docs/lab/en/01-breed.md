[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/01-breed.md">简体中文</a> · <a href="../zh-TW/01-breed.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/01-breed.md">日本語</a> · <a href="../ko/01-breed.md">한국어</a></p>

# 01 · Breed a style from scratch along two lineages

Use one pool to pursue crisp contours and luminous shadows separately. Keep two style cards you can use on other subjects.

**Controls and setup**　[Style exploration and selection](../../guide/en/style-explore.md) · [Codex Atlas and online galleries](../../guide/en/codex.md) · [Prompt blocks](../../guide/en/blocks.md)

## Set up

Pick three artists for linework and three for color in Codex Atlas. Give each a separate entry. The greenhouse below puts straight window frames, pale sleeves and dense foliage in one test.

### Prompt ingredients

~~~text
1woman, botanist, white shirt, greenhouse, metal window frames, potted ferns, side light, medium shot
~~~

## Run the comparison

**1.** Lock the seed. Insert a random block drawing two artists at fixed weights and select “Mark as genetic target”. Draw one candidate at a time in Style Exploration. Check the actual pair in the inspector and pause after four usable images.

**2.** Hide the names. At thumbnail size pick two with readable window grids as parents for Lines. At full size pick two from the original pool with color in the shaded sleeve for Light. A picture may qualify twice.

**3.** Try Explore for a new direction, then Balanced to recheck. Pin a recurring favorite. Use Refine once the lineup works. Mark the first generation where the desired stroke appeared and keep it available.

<details>
<summary>Candidates, lineage and artist weights</summary>

<a href="../../images/readme/en/explore-evolution.webp"><img src="../../images/readme/en/explore-evolution.webp" alt="Candidates, lineage and artist weights" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Suppose A has crisp panes but gray sleeves and B has luminous sleeves but muddy leaves. Put A in the line group and B in the light group. If C inherits both strengths, retest the original angle before changing scenes.

### What to check if it goes wrong

If both lines converge, reopen the marked generation and draw again. If sharper frames also put black rims on every leaf, return to the earlier parents and lower that artist’s weight while keeping lighting fixed.

### One more variation

Move to a winter laundromat. Look for the linework on washer rims and the shadow color on towels. Save one preview per block and note which subjects suit each.

**[What to record](README.md#sheet)**　Resolved artist mix and weights / pair IDs / traits that travel to new subjects

## Related experiments

- [02 Artist ablation · Which omission clouds the glass?](02-ablation.md)
- [04 Eight scenes to test a style beyond portraits](04-transfer.md)

---

[Style research](README.md#g1) · [Creative Lab](README.md) · [Next →](02-ablation.md)
