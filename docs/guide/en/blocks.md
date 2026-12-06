> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Blocks (Prompt Block System)

Prompt Blocks (simply called **Blocks** in the UI) are the core system for turning reusable prompting assets into modular building pieces. Far more than a plain snippet clipboard, a single block can bundle **multiple positive entries, paired negative tags, generation settings, and multiple croppable, reorderable preview images**—with Fixed, Sequential, and Random sampling modes, per-slot locking, and tight integration with Style Evolution, Codex Atlas, RAG, and NAI Agent.

<img src="../../images/readme/en/blocks-library.webp" alt="Prompt Blocks library" width="100%">

## Where Blocks Live

- **Prompt Blocks page**: Open **Prompt Blocks** in the left sidebar. Supports nested folders (drag between rows along the blue guide line to reorder or nest), collections, in-place collapse/expand for large groups, Grid / List / Waterfall views, and RAG semantic search.
- **Generation & Style Explore block dock**: Shares the exact same folder order, expands per hierarchy level, and remembers its open state per page—click to insert at the cursor, or drag into the prompt for exact placement.
- **Floating Block Pad**: A lightweight always-accessible overlay for your highest-frequency blocks that stays open without blocking clicks or drag-and-drop on the page underneath.
- **Detached Resource Window**: Pop the block library out into an always-on-top mini window so you can browse large previews and drag blocks straight into your main workspace.

<img src="../../images/readme/en/blocks-dock.webp" alt="Block library dock" width="70%">

## Creating Blocks & Multi-Image Previews

- **Create**: Press `Ctrl+N` in the Prompt Blocks library, or highlight text in a prompt box and right-click **Save as block**;
- **Drag images to create & multi-image covers**: Drag a finished artwork directly into the block library to create a new block with a preview; drag additional images into an open block editor to attach multiple previews. Each preview thumbnail along the bottom supports **independent crop framing** and **drag-to-reorder** (the first image automatically serves as the card cover)—hover cards to flip through how the block performs across different scenes;
- **Multi-entry formatting**: Newlines or commas split automatically into separate entries. To keep a multi-tag phrase with commas together as **one single entry**, wrap it in `1::…::` (for example, `1::sunrise, on a hill, wind::`—weight `1` leaves strength unchanged), put one entry per line, and paste all at once.

## Temporary Blocks: Restructure Prompts Without Cluttering Your Library

Temporary blocks live only inside your current draft, making them ideal for tidying tangled long prompts or customizing a library block on the fly without altering the original:

1. Ask [NAI Agent](nai-agent.md#3-surgical-edits-on-complex-prompts-with-temporary-blocks) to split a long prompt into temporary blocks (Style / Character / Outfit / Scene) with every word and weight preserved verbatim;
2. Click any temporary block to edit it on its own—even add single or multi-segment translations inside—and hit **Apply changes**;
3. Happy with your revision? Click **Save as new block** to archive it into your library. Temporary blocks derived from a library block can **Compare with original** or **Restore original** anytime, and clicking **A** at the bottom of the card losslessly flattens it back into plain text.

## Three Sampling Modes: Fixed, Sequential, Random

Inserted blocks appear as color-coded chips inside your prompt. Click any chip to configure how that instance behaves (the same block inserted in two places can use different settings):

| Mode | Behavior | Typical Use |
| --- | --- | --- |
| **Fixed** | Inserts every entry as-is on every generation | Quality tags, negative presets, fixed OC appearance sheets |
| **Sequential** | Advances one entry per generation request and loops | Stepping through a wardrobe list, multi-beat stories, time-of-day/season progressions |
| **Random** | Samples entries by count, trigger chance, and weight distribution | Discovering artist mixes, randomizing backdrops, lighting, or camera angles |

### Sequential Mode: Story Progression & Wardrobe Try-Ons

<img src="../../images/readme/en/blocks-sequential.webp" alt="Sequential mode" width="60%">

Advances by one entry each time you start a generation (if a single request produces multiple images, the whole batch shares the current entry and advances on the next request). Use `←` / `→` on the chip card to jump back and redraw any beat, or lock it to pause progression.

```text
Block name: Rainy Night Home (Sequential)
1::train station, night, rain, holding umbrella, waiting::
1::walking, wet street, neon lights, reflection::
1::convenience store, warm light, buying drink::
1::apartment door, looking back, smile, rain stopped::
```

### Random Mode & Advanced Weight Distributions

<img src="../../images/readme/en/blocks-random.webp" alt="Random mode" width="60%">

- **Count**: How many entries to draw each time (supports ranges like `2–3`);
- **Trigger chance**: Below 100%, the block appears probabilistically—great for occasional flourishes like floating petals, lens flare, or weather accents;
- **Random weight**: Automatically wraps drawn entries in `0.8::…::` syntax with configurable min / mode / max values;
- **Instant preview**: Click **Sample 4 times** to inspect how your rules feel without spending a single Anlas.

<img src="../../images/readme/en/blocks-rules.webp" alt="Weight distribution" width="60%">

Expand **Advanced** for finer curve control:
- **Focused / Balanced / Wide** plus **left / right spread**: Decide whether weights cluster near your target center or boldly explore low/high extremes;
- **Soft balance**: When drawing multiple artists at once and the random weights happen to roll all-high or all-low, Soft balance gently nudges the group back into a comfortable total range—preserving relative ratios between artists while preventing blown-out overfitting.

### Lock, Reroll & Disable

<img src="../../images/readme/en/blocks-locked.webp" alt="Locking a block" width="60%">

- **Lock**: Hit a magical artist or pose roll? Lock that chip to freeze its current draw while continuing to reroll every other block;
- **Reroll**: Manually roll a fresh sample while unlocked;
- **Disable**: Temporarily mute a block without deleting it so you can re-enable it in one click.

## Style Blocks: Bundle Positive, Negative, and Generation Settings Together

Beyond positive entries, any block can store **paired negative tags** and **generation settings** (model, steps, CFG/guidance, rescale, sampler, noise schedule):

- Inserting the block drops positive text at your cursor and automatically routes negative tags to the matching negative box (main prompt → main negative, character prompt → that character's negative);
- Click **Use current** while editing to capture your current generation page settings in one click;
- **No accidental overwrites**: Inserting a block never silently overwrites your active parameters—whenever you want its saved settings, click **Apply attached settings** from the chip card or right-click menu.

## Power Combos & Cross-Module Loops

1. **Layered Gacha Matrix**:
   `{Artist Pool (Random 2–3, Soft balance)} + {OC Appearance (Fixed)} + {Wardrobe List (Sequential)} + {Atmosphere Accents (Random 1, 40% chance)}`
   The moment you land an incredible artist combo, **lock the Artist Pool** and run through the entire wardrobe and weather lineup effortlessly.
2. **Visual "Style Palette" Album**:
   Pack each tuned artist string + negative tags + recommended settings into a Style Block, and drag 4 test renders (night scene, daylight, close-up, wide shot) into its preview strip in order. Choosing a style becomes as intuitive as flipping through an artbook—one click brings the entire setup in.
3. **Full Cross-Module Loop**:
   - Assemble an artist mix in the [Codex Atlas](gallery.md#2-native-codex-atlas-find-styles-check-v5-fidelity-build-artist-mixes) Tag Relay Dock → save as a block in one click;
   - Mark that artist pool block as an evolution target in [Style Evolution](style-explore.md) → harvest the evolved winning mix back into your library;
   - Browse category trees in [Tag Wiki](tags-wiki.md) → `Shift+Click` favorite tags straight into blocks;
   - Enable [Local Semantic Search (RAG)](rag.md) → search and call your blocks by visual mood in both the library and [NAI Agent](nai-agent.md).
