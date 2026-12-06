> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Image Tools (References, Director Tools, Inpainting & Upscaling)

From borrowing another artwork's style or dressing your character in a specific outfit to fixing hands, removing backgrounds, and running free local GPU upscaling, Studio connects the entire pre- and post-generation toolkit natively inside the desktop app.

## 1. Vibe Transfer & V5 Precise Reference

<img src="../../images/readme/en/refs-vibe.webp" alt="Reference library" width="100%">

- **Vibe Transfer**: Captures the brushwork, color palette, and mood from one or more images with adjustable reference strength and information extraction. **Encode once and save to your Vibe Library to reuse indefinitely without paying encoding Anlas again**—includes per-model encoding status, grouped search, and full pack import/export.
- **Precise Reference (Full V4.5 / V5 Support)**:
  - **V4.5**: Supports **Character**, **Style**, and **Character + Style** reference types;
  - **V5 upgrades**: Adds the V5-exclusive **Outfit** reference type, plus a **Prefer same outfit** toggle under Character and Character + Style; expands strength range up to **0–5.0** and supports up to **16 active references** in a single request. Drafts keep original images while caching V4.5 and V5 request payloads separately; V5 automatically pauses Precise References during inpainting, and Turbo mode automatically switches to V5 Full whenever active references are attached so they take effect properly.
- When both reference types are attached at once, Precise Reference takes priority and Vibe Transfer is not sent (clearly indicated in the UI).

### Precise Reference Creative Workflows
1. **Exact Outfit Try-On for Your OC (Character + Standalone Outfit Reference)**: On V5, attach your OC's sheet in slot 1 as **Character** (with **Prefer same outfit** unchecked), and attach a clothing illustration or fashion photo in slot 2 as **Outfit**. Your OC wears the target outfit reliably without having to spell out intricate lace or tailoring in text.
2. **Multi-Angle Character Consistency**: Attach 2–3 Precise References of the same character (front view + profile + full body) and pair them with a [Prompt Set card](nai-agent.md#2-prompt-set-cards-for-storyboards-outfit-try-ons-and-framing-matrices) to generate story beats one by one with dramatically higher visual consistency.
3. **Detached Resource Window Drag-and-Drop Flow**: Pop the Vibe Library or Precise Reference Library out into an always-on-top mini window so you can tweak prompts in the main window while dragging reference images directly into the left slots (the mini window automatically yields to import dialogs and returns on top afterward).

---

## 2. Director Tools

<img src="../../images/readme/en/tools-director.webp" alt="Director Tools" width="100%">

Integrates all 6 NovelAI cloud Director Tools (**Remove Background, Declutter, Line Art, Sketch, Colorize, Fix Emotion**) alongside a **zero-Anlas local Pixel Snap** tool. Most cloud operations within 1 MP are free for Opus subscribers (Remove Background is always billed).

**Practical chains**:
- Finished a rough sketch → run **Line Art / Declutter** → run **Colorize** to test color palettes on hand-drawn linework rapidly;
- Character expression feels stiff → run **Fix Emotion** to adjust mood while preserving background and framing;
- Making transparent character standees or pixel-art sprites → use **Remove Background** for clean alpha transparency, or run local **Pixel Snap** to align AI-generated pseudo-pixel art onto a crisp pixel grid.

---

## 3. Inpainting & Full-Screen Image Editor

<img src="../../images/readme/en/tools-inpaint.webp" alt="Inpainting editor" width="100%">

Built-in full-screen layered image editor with a complete toolset: Brush, Eraser, Fill, Magic Wand (with an optional **Smart Object mode** for one-click character/object cutouts—downloads a ~133 MB local model on demand on first use), Rectangle/Lasso selection, Clone Stamp, Blur, multi-layer management, canvas expand/crop, and Hue/Saturation adjustments.

- Finish painting your mask and click **Apply & Generate** right away;
- Back on the canvas, **hold `Space`, `Enter`, or the mouse button** on any inpainted result to compare it in place against the original image and masked region (labeled `OLD`)—verifying hand or face fixes takes a split second;
- **Outpainting & manual touch-ups**: Expand the canvas outward with the resize tool, mask the newly added margins, and inpaint for low-cost widescreen outpainting—or fix glaring artifacts manually with Clone Stamp / Hue-Saturation before running a low-strength polish pass.

---

## 4. Cloud & Local GPU Upscaling (0-Anlas High-Res)

<img src="../../images/readme/en/tools-upscale.webp" alt="Upscaling" width="100%">

| Option | Highlights & Best For | Requirements |
| --- | --- | --- |
| **NovelAI Cloud Upscale** | Fast 2× cloud upscale billed by resolution; accurately warns when the source exceeds the **3 MP (3,000,000 px)** limit | Signed-in account |
| **Local · Real-ESRGAN** | Built-in engine & models (Anime Quality, Anime Fast, General Photo), 1–4×, preserves alpha transparency, **0 Anlas** | Vulkan-capable GPU |
| **Local · NVIDIA RTX Video** | Blazing-fast hardware upscaling (~64 MB runtime), ideal for everyday batch high-res, **0 Anlas** | NVIDIA RTX GPU |
| **Local · SeedVR2** | Diffusion-grade texture-enhancing super-resolution in 3B / 7B / 7B Sharp (3.4–8.2 GB) with color correction, VAE tiling, and VRAM CPU-offload layer tuning, **0 Anlas** | NVIDIA GPU (Turing+ for INT8) |

All local runtimes and models download on demand under **Settings → Local upscale** (with stage progress, speed, cancel, proxy support, and custom `.bin`/`.param` NCNN model import). Pick a local upscaler inside the Generation page's **Enhance** menu to automatically upscale new renders for free on your own machine and save substantial Anlas.
