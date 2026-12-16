[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/image-tools.md">简体中文</a> · <a href="../zh-TW/image-tools.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/image-tools.md">日本語</a> · <a href="../ko/image-tools.md">한국어</a></p>

# Inpainting, Director Tools and upscaling

Keep the original before masking a cuff. Use Director Tools for line art or background removal. Save upscaling for the final version.

## Inpaint or extend the frame

**1.** Open the inpaint editor on the original. Zoom in and mask the cuff and a little adjoining fabric. Erase any spill onto fingers or background. For larger shapes start with the lasso or magic wand.

**2.** Add `yellow raincoat, folded cuff`. Check the source, mask, strength and cost, then apply and generate. Hold Space for OLD and check seams, shadows and the edges of the fingers.

**3.** To extend sideways, widen the canvas and mask the empty area plus a narrow overlap. Describe the surrounding scene. If the seam shows, revise the original mask to avoid reworking the whole frame.

<a href="../../../docs/images/readme/en/tools-inpaint.webp"><img src="../../../docs/images/readme/en/tools-inpaint.webp" alt="Inpaint editor" width="100%"></a>

## Director Tools and local processing

For line work, clean stray marks, extract lines and color them. For cutouts, remove the background and inspect hair on a checkerboard. Sketch and emotion tools are also available. Review cloud prices first. Pixel Snap aligns pixel art locally.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-director.webp"><img src="../../../docs/images/readme/en/tools-director.webp" alt="Director Tools" width="100%"></a><br><sub>Director Tools</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-upscale.webp"><img src="../../../docs/images/readme/en/tools-upscale.webp" alt="Upscaling options" width="100%"></a><br><sub>Upscaling options</sub></td>
  </tr>
</table>

## Choose an upscaler

- **NovelAI** · Check the input size limit and estimate for cloud 2×. Try a local option for larger inputs.

- **Real-ESRGAN** · Start with the bundled anime model at 2×. Check transparent edges. Local upscaling uses no Anlas and speed depends on hardware.

- **Advanced Windows options** · Check GPU support in local upscaling settings. Compatible NVIDIA hardware can use RTX Video or SeedVR2. The latter needs additional models and VRAM. Check disk space and test one image before a batch.

## Build an expression set for dialogue

Start surprise, hesitation and relief from the same neutral image. Repeatedly editing the last expression can shift the face. Arrange them in dialogue order at game size. If hard to distinguish, adjust brows and mouth corners before adding tears or blush.

## Try a short exercise

Draft two masks for a glass in someone’s hand. Cover just the damaged rim in one and include a narrow margin in the other. Compare with OLD for fingers and reflected lines before choosing one to submit. For transparent exports check both dark and light backdrops.

[Creative Lab](../../lab/en/README.md) · [18 Sketches](../../lab/en/18-sketch.md) · [19 Alpha](../../lab/en/19-alpha.md)

**Next**　[Image to image, Vibe and Precise Reference](references.md) · [Canvas and history](canvas.md) · [Costs, backups and troubleshooting](faq.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
