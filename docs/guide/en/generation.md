[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/generation.md">简体中文</a> · <a href="../zh-TW/generation.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/generation.md">日本語</a> · <a href="../ko/generation.md">한국어</a></p>

# Generation settings and characters

Make a two-person platform scene. Put a red coat on the left and a blue umbrella on the right. Work on placement before refining clothes.

## Separate scene and character prompts

**1.** **Base prompt** · Describe the count, place, time, framing and style. Use a landscape size to give both people room.

~~~text
2girls, train station, rainy night, full body, wide shot
~~~

**2.** Add two characters, one prompt each. Change positioning from AI to Custom. Drag the two markers to opposite sides of the position board. Grid mode snaps each one to a cell center.

~~~text
girl, short black hair, red coat, hands in pockets
girl, long brown hair, holding blue umbrella, white jacket
~~~

**3.** Put global exclusions such as `text, watermark` in the negative prompt. Keep person-specific exclusions with that person. Generate one test and inspect colors, overlap and placement.

<p align="center"><sub>The assistant’s position preview is shown below. For manual placement, open the position board in the editor.</sub></p>

<a href="../../../docs/images/readme/en/agent-card-position.webp"><img src="../../../docs/images/readme/en/agent-card-position.webp" alt="Position preview in the assistant" width="440"></a>

## Change one setting per test

- **Seed** · Reuse a good result and lock its seed. Keep the model, size and sampler, then change one tag. Framing may still shift when the prompt changes.

- **Weight** · Select `red coat` and adjust slightly with Alt and the wheel. If both people turn red, check the base prompt for color terms or try a character reference.

- **Size, steps and count** · Start with default steps and one image. Size affects framing and batch limits. Recheck V5 battery and Anlas estimates after changing steps, references or count.

## Place an object with a character slot

Try a still life. Put overhead view, a wooden table and window light in the shared prompt. Choose Other and place `open book` at lower left, then put `cup of coffee` at upper right. Swap them and compare shadows. Anchors guide placement. For precise spacing, sketch the layout and use image to image.

## Try a short exercise

Save a draft with a red coat and a blue umbrella. Swap only the two anchors. Does each color move with its owner or stay on its original side? If both hold blue umbrellas, check the shared prompt for a holding action before editing character fields.

[Creative Lab](../../lab/en/README.md) · [14 Relationships](../../lab/en/14-distance.md) · [15 Consistency](../../lab/en/15-continuity.md)

**Next**　[Autocomplete and Tag Wiki](tags-wiki.md) · [Image to image, Vibe and Precise Reference](references.md) · [Canvas and history](canvas.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
