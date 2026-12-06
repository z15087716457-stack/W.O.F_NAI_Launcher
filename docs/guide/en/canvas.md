> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Infinite Canvas, Frosted Docks & Visual Channel

## Infinite Canvas

The center of the Generation page is an infinite pannable canvas where every generation batch lays out smoothly in space.

| Action | Control |
| --- | --- |
| Pan | Scroll vertically, `Shift+Scroll` horizontally; or middle-click / `Shift+Left-drag` |
| Zoom | `Ctrl+Scroll` |
| Navigate | `W A S D` |
| Overview all | `Ctrl+0` |
| Compare original | On inpainted or derived results, hold mouse button, `Space`, or `Enter` to reveal the original image and edit mask (badged `OLD`) |

- Starting a generation drops a placeholder and flies smoothly to the newest group, rendering live previews and final output right in place—switching to Local Gallery, Prompt Blocks, or Settings mid-generation never interrupts or loses your result;
- **Pin** favorite renders to the canvas so they remain visible even after you clear generation history;
- Transparent-background images support switchable backdrop swatches (checkerboard, solid colors, etc.) for display only without altering saved files;
- Open **Canvas display** to toggle **Enlarge to fit canvas**, Reduce Motion, or Lock Canvas Camera.

The generation history strip uses **Linked preview** by default: single-click selects and focuses that image on the canvas, while double-click opens the full-size details viewer. **Enlarge to fit canvas** is on by default, scaling newly focused or historical images above 100% if needed to fill the viewport cleanly; turning it off caps automatic fitting at 100%. The full-size image viewer keeps its own independent [Fit mode](gallery.md#1-local-gallery).

## Collapsible Sidebars & Frosted Glass Docks

<img src="../../images/readme/en/hero-collapsed.webp" alt="Collapsible sidebars and frosted glass docks" width="100%">

Want the entire window dedicated to viewing artwork or enjoying your animated backdrop? Drag either the left or right splitter past the collapse threshold (until **Release to collapse** appears):

- **Left Frosted Dock**: Keeps the expand toggle, quick model switcher, seed lock, and Generate / Stop button within reach so you can keep iterating without reopening the panel;
- **Right Frosted Dock**: Shows the total history count alongside the 4 most recent clickable thumbnails for instant switching between fresh renders.

## Visual Channel: 19 Animated Backdrops

<img src="../../images/readme/en/channel-themes.webp" alt="Overview of all 19 canvas visual channel themes" width="100%">

The **Visual channel** transforms your generation canvas into a living ambient stage with gentle mouse parallax and click ripples—**flowing smoothly without pausing during generation**. Pair it with the **Sidebar opacity** slider to give both side panels a crisp translucent frosted-glass look.

How to open: click the gear icon in the canvas corner → **Canvas display** → **Visual channel** (also configurable in **Settings → Canvas**).

<img src="../../images/readme/en/channel.webp" alt="Canvas display popover" width="100%">

- **14 GPU Real-Time Worlds** (rendered live with shaders): **Backrooms Lv.0**, **Fogbound Beacon**, **Conservatory**, **03:33 Broadcast**, **Eldritch Gaze**, **Unseen Titan**, **Sea Rail**, **Lantern Drift**, **Giant Moon**, **Nuclear Winter**, **Cistern Hall**, **Brutalist Dam**, **O'Neill Colony**, and **Sunken City**. Both **O'Neill Colony** (Overlook ⇄ Zenith Dome) and **Sunken City** (Aerial Cruise ⇄ Hover Lock) include dedicated dual-camera / mode switches.
- **5 ASCII Art Animated Themes** (baked vector glyph atlases): **Pelagic**, **Nimbus Dusk**, **Cumulus Sky**, **Aurora Snowfield**, and **Acoustic Strata**.
- **Modes**: **Off**, **One theme**, or **Shuffle** (new installs and upgrades default to **Shuffle**, avoiding repeating the last theme on launch; you can also click Next anytime in the popover).
- **Controls**: Intensity (Subtle / Standard / Vivid), Sidebar opacity slider, time ruler (batch timestamps & day dividers), and subtle idle motion (automatically stills when OS "Reduce motion" is enabled).

## Immersive Review Workbench Ideas

1. **Full-screen gallery feel + floating dock draws**: Once your prompt and [Random blocks](blocks.md) are dialed in, drag both sidebars into their frosted docks, set a favorite real-time world (like **Sea Rail** or **Sunken City**), hit Generate right from the left dock, and flip through your latest 4 renders on the right dock in full unobstructed view.
2. **Pinned renders as a live mood board**: **Pin** a strong reference render or your best composition from the previous round onto the canvas—it stays put even if you wipe history, letting you compare lighting and palette side by side as new generations arrive.
3. **Layer a detached always-on-top resource window**: Keep your canvas collapsed while popping out Local Gallery, Vibe Library, or Precise References into a floating mini window—drag references in, hit Generate on the frosted dock, and stay completely in flow.
