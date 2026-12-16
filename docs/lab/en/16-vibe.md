[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/16-vibe.md">简体中文</a> · <a href="../zh-TW/16-vibe.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/16-vibe.md">日本語</a> · <a href="../ko/16-vibe.md">한국어</a></p>

# 16 · Vibe recipes · Night market light at breakfast

Isolate cool reflections and paper grain to see what each reference contributes.

**Controls and setup**　[Image to image, Vibe and Precise Reference](../../guide/en/references.md) · [Canvas and history](../../guide/en/canvas.md) · [Generation settings and characters](../../guide/en/generation.md)

## Set up

Use V4 or V4.5 with Precise Reference off. Pick a blue neon market for A and warm textured paper art for B. Check encoding for the current model, information extraction and cost. Retain reusable encodings.

### Prompt ingredients

~~~text
breakfast table, white ceramic plate, boiled egg, stainless steel spoon, linen napkin, plain wall
~~~

## Run the comparison

**1.** Start at a fixed seed without references. Add A. Look for blue streaks on the spoon and unwanted signs on the wall. Record strength and lower it one step.

**2.** Switch to B alone. Inspect napkin and wall. If grain turns the egg to stone, reduce B. Combine both at their individually chosen strengths.

**3.** Temporarily exclude one image. Do glints and grain disappear independently? Log model, extraction, strength and inclusion per image plus seed and a thumbnail.

<details>
<summary>Vibe library</summary>

<a href="../../images/readme/en/refs-vibe.webp"><img src="../../images/readme/en/refs-vibe.webp" alt="Vibe library" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Use a grid. Top row baseline and market, bottom row paper and both. If the plate turns purple only in the last cell, flag an interaction and reduce paper strength next.

### What to check if it goes wrong

Test extraction separately and check for re-encoding charges. V5 lacks Vibe. Establish a new baseline if switching to a style reference.

### One more variation

Try a mailbox in snow. If glints survive without stalls, keep the recipe for winter scenes.

**[What to record](README.md#sheet)**　Original ID / pass order and strength / detail view / check at intended size

## Related experiments

- [17 Build a station from jellyfish light](17-material.md)
- [24 Revive a style from a chat thumbnail](24-revival.md)

---

[← Previous](15-continuity.md) · [Image experiments](README.md#g4) · [Creative Lab](README.md) · [Next →](17-material.md)
