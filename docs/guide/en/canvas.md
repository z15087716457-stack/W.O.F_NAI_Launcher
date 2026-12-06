> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Infinite canvas, frosted docks & visual backdrops

## Infinite canvas

The center of the generation page is an infinite canvas where each batch of results is laid out cleanly.

| Action | Control |
| --- | --- |
| Pan | Scroll vertically, `Shift+scroll` horizontally, or middle-drag / `Shift+left-drag` |
| Zoom | `Ctrl+scroll` |
| Navigate | `W A S D` |
| Fit all | `Ctrl+0` |
| Compare original | For inpainting/img2img results, hold mouse button, Space or Enter to view the source image and mask region (marked `OLD`) |

- Generating places a slot and glides to the newest batch, displaying live previews and final images in place. Switching to Local Gallery, Blocks or Settings while generating will not cancel or lose active runs.
- Pin favorite images to the canvas so they stay visible even if history is cleared.
- Pick a transparency backdrop (checkerboard, solid color, etc.) for transparent PNGs—display-only, never baked into files.
- Toggle **Fit to canvas**, **Reduce motion** and **Lock canvas camera** under **Canvas display**.

History defaults to **Linked preview**: single-clicking a thumbnail selects it on the canvas; double-clicking opens the full viewer. **Scale up to fit canvas** is enabled by default so focused images can exceed 100% proportionally to fill the viewport; disable it to cap auto-fit at 100%. The full viewer keeps its own [fit mode](gallery.md#local-gallery).

## Collapsible sidebars & frosted floating docks

<img src="../../images/readme/en/hero-collapsed.webp" alt="Collapsible sidebars and frosted floating docks" width="100%">

Drag either the left or right divider past the collapse threshold (“Release to collapse”) to reclaim the full window for viewing artwork or admiring the canvas backdrop:

- **Left frosted dock:** Quick expand, model switcher, seed lock and Generate / Stop button—keep rolling without reopening the full prompt panel.
- **Right frosted dock:** Shows total history count and the 4 most recent thumbnails you can click to open immediately.

## Visual backdrops: 19 animated themes

<img src="../../images/readme/en/channel-themes.webp" alt="19 Canvas Backdrop Themes" width="100%">

Visual backdrops turn the generation workspace into an atmospheric stage with subtle mouse parallax and click ripples—**continuously animated even while generating**. Pair them with the **Sidebar transparency** slider for frosted-glass side panels.

Open via the bottom-left gear icon → **Canvas display** → **Visual channel** (or **Settings → Canvas**).

<img src="../../images/readme/en/channel.webp" alt="Canvas display settings" width="100%">

- **14 GPU real-time shader worlds:** Backrooms Lv.0, Fogbound Beacon, Conservatory, 03:33 Broadcast, Eldritch Gaze, Unseen Titan, Sea Rail, Lantern Drift, Giant Moon, Nuclear Winter, Cistern Hall, Brutalist Dam, O'Neill Colony and Sunken City. **O'Neill Colony** (Overlook ⇄ Zenith) and **Sunken City** (Cruise ⇄ Hover) include dedicated alternate view toggles.
- **5 ASCII / glyph art themes** (vector-baked glyph atlas): Pelagic, Nimbus Dusk, Cumulus Sky, Aurora Snowfield and Acoustic Strata.
- **Modes:** Off, Fixed, or Shuffle on startup (enabled by default on fresh installs/upgrades, avoiding repeats from the previous session; click **Shuffle** anytime to switch).
- **Controls:** Intensity (Soft / Standard / Strong), Sidebar transparency slider, Batch time ruler (timestamps and day dividers) and Idle motion (automatically pauses when OS “Reduce motion” is active).
