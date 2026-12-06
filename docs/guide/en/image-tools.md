> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Image tools

## Vibe Transfer & Precise Reference

- **Vibe Transfer:** Transfer the style and mood of one or more images with adjustable strength and information extracted. Encode once and reuse freely without spending extra Anlas.
- **Precise Reference (V4.5 / V5):**
  - V4.5 supports Character, Style and Character + Style references.
  - **Full V5 support:** Adds the V5-exclusive **Outfit** type and an **Include outfit** toggle on Character / Character + Style references; supports 0–5.0 strength and up to **16** active references. Drafts retain original images with separate V4.5 / V5 request caches. Precise references pause automatically during V5 inpainting, and Turbo switches to V5 Full when active references are attached.
- When both are present, Precise Reference takes precedence and Vibes are skipped (indicated in the UI).

Manage both libraries from **Vibe Library** and **Precise Reference Library** in the left navigation bar—or pop them out into pinned independent resource windows.

<img src="../../images/readme/en/refs-vibe.webp" alt="Reference library" width="100%">

## Director Tools

<img src="../../images/readme/en/tools-director.webp" alt="Director Tools" width="100%">

Seven tools: Remove Background, Declutter, Line Art, Sketch, Colorize, Emotion and local Pixel Alignment. Most are free within 1 MP for Opus subscribers (Remove Background always costs Anlas). Copy, save, queue or send results straight to img2img.

## Inpainting & image editor

<img src="../../images/readme/en/tools-inpaint.webp" alt="Inpainting editor" width="100%">

Full-screen editor with brush, eraser, fill, magic wand (optional Smart Object mode downloads a ~133 MB model on first use), selection, lasso, clone stamp, blur, layers, canvas resize and HSL adjustments.

Click **Apply** or **Apply & Generate** once your mask is ready, then hold Space on the canvas to compare with the original.

## Upscaling

<img src="../../images/readme/en/tools-upscale.webp" alt="Upscaling" width="100%">

| Method | Notes | Requirements |
| --- | --- | --- |
| NovelAI Cloud | 2× cloud upscale priced by size; unavailable above the 3 MP source limit (shown clearly in the UI) | Signed in |
| Local · Real-ESRGAN | Built-in engine & models (Anime Quality, Anime Fast, General Photo), 1–4×, preserves transparency, 0 Anlas | Vulkan-capable GPU |
| Local · RTX | Fast NVIDIA RTX Video upscaling (~64 MB runtime download) | NVIDIA RTX GPU |
| Local · SeedVR2 | High-fidelity 3B / 7B / 7B Sharp models (3.4–8.2 GB) with color correction and VRAM offload controls | NVIDIA GPU (Turing+ for INT8) |

Download local runtimes and models on demand in **Settings → Local Upscale** (with stage, speed and proxy support). You can also pick a local upscaler under **Enhance** on the generation page to upscale outputs automatically on your machine.
