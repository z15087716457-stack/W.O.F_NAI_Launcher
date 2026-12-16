[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/references.md">简体中文</a> · <a href="../zh-TW/references.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/references.md">日本語</a> · <a href="../ko/references.md">한국어</a></p>

# Image to image, Vibe and Precise Reference

Drag a file into the generation window. Decide what should carry over. Choose metadata import if all you need is the original prompt and settings.

## Pick a mode by goal

- **Image to image** · Load a sketch or photo as a starting composition. Describe the desired scene and adjust strength in small increments. Higher strength can move farther from the original shapes.

**Model support** · V4 supports Vibe. V4.5 supports either Vibe or Precise Reference. V5 supports Precise Reference, including outfits. Vibe is unavailable on V5.

- **Vibe Transfer** · Pick a sample for palette and brushwork. Check its encoding for the selected model and adjust information extraction and strength. Initial encoding may cost credits. Save compatible encodings to reuse them.

- **Precise Reference** · V4.5 offers character, style or both. V5 adds an outfit type and a clothing option for character references. Check each image’s type and enabled state.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-vibe.webp"><img src="../../../docs/images/readme/en/refs-vibe.webp" alt="Vibe library" width="100%"></a><br><sub>Vibe library</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-precise.webp"><img src="../../../docs/images/readme/en/refs-precise.webp" alt="Precise Reference types and strength" width="100%"></a><br><sub>Precise Reference types and strength</sub></td>
  </tr>
</table>

## Example · Change into a raincoat

**1.** Select V5. Set the first reference to character with clothing off. Add the raincoat as a separate outfit reference.

**2.** Describe pose and setting and remove conflicting clothing terms. Check the face and collar in one result. To refine the coat, change only its reference strength.

## When a reference seems inactive

Precise Reference takes priority over Vibe. V5 inpainting pauses precise references. An active reference may switch Turbo to Full. Check the selected mode, pause indicators, active inputs and revised estimate.

## Isolate which reference is taking over

Compare no reference, character only, clothing only and both with the same model, prompt and seed. Record face, hair, collar and cuffs separately. If only the combined case drifts, check clothing on the character reference and adjust one strength. Try a neutral pose on a clean background if the pose carries over too strongly.

## Try a short exercise

Log the desired trait, unwanted carryover and active type for each reference in order. To borrow cool light, use a wall and spoon to catch unwanted neon signs. After switching models recheck active states before comparing strength.

[Creative Lab](../../lab/en/README.md) · [12 Wardrobe](../../lab/en/12-wardrobe.md) · [16 Vibe recipes](../../lab/en/16-vibe.md)

**Next**　[Inpainting, Director Tools and upscaling](image-tools.md) · [Generation settings and characters](generation.md) · [Local Gallery and parameter reuse](gallery.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
