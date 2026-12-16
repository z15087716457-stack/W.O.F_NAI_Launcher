[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/04-transfer.md">简体中文</a> · <a href="../zh-TW/04-transfer.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/04-transfer.md">日本語</a> · <a href="../ko/04-transfer.md">한국어</a></p>

# 04 · Eight scenes to test a style beyond portraits

Give a style block a range card distinguishing a lucky frame, a specialty and repeatable traits.

**Controls and setup**　[Style exploration and selection](../../guide/en/style-explore.md) · [Canvas and history](../../guide/en/canvas.md) · [NAI Agent for images](../../guide/en/nai-agent.md)

## Set up

Duplicate the style block. Keep artists and medium. Check exclusions for people, scenery or objects and move scene-specific conditions into a disabled block.

### Prompt ingredients

~~~text
1::portrait, plain white background, freckles::
1::full body, standing, long coat, boots::
1::two adults, passing a folded map::
1::city street, night, neon reflections::
1::mountain valley, layers of fog::
1::still life, brass kettle, linen::
1::runner, mid stride, low angle::
1::minimal poster, paper boat, large empty space::
~~~

## Run the comparison

**1.** Use each line as a sequential entry. Start with portrait, night street and kettle. Keep format and model fixed and issue separate requests. If you cannot name a shared trait, revisit the source before continuing.

**2.** Write three observations per frame. How hard are edges? What hue fills shadows? How is empty space treated? Circle traits shared by portraits and objects before choosing the remaining tests.

**3.** Repeat the strongest and weakest subjects with a second seed. Save a representative cover, a strength and a failure case as previews. Record model, size and test conditions.

<details>
<summary>Block library with previews</summary>

<a href="../../images/readme/en/blocks-library.webp"><img src="../../images/readme/en/blocks-library.webp" alt="Block library with previews" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Suppose portraits and kettles share blue-gray shadows while neon turns streets purple. Test the foggy valley next to check whether large shadow planes retain blue-gray.

### What to check if it goes wrong

If the handoff fails, try two people standing together. For cluttered posters inspect detail tags. Record failures to follow the scene separately from style drift.

### One more variation

Shuffle the previews with two older near matches. Ask a friend how they grouped them. Their first visual cue may give the block its name.

**[What to record](README.md#sheet)**　Resolved artist mix and weights / pair IDs / traits that travel to new subjects

## Related experiments

- [01 Breed a style from scratch along two lineages](01-breed.md)
- [12 A coat with three owners](12-wardrobe.md)

---

[← Previous](03-weights.md) · [Style research](README.md#g1) · [Creative Lab](README.md) · [Next →](05-collisions.md)
