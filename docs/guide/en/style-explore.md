> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Style evolution (Style Explore)

Style Explore answers a simple question: **which artists mix best together?** Draw candidates from a random artist pool, pick your favorites, and let crossover, mutation and injection produce the next generation. With direct breeding and gene controls, the style converges toward what you want generation by generation.

<img src="../../images/readme/en/explore-main.webp" alt="Style Explore" width="100%">

Open **Style Explore** from the left navigation bar. It shares your prompt and parameters with the generation page; evolution draws inherit any locked seed from the editor while isolating temporary canvas upscale/enhance settings.

## Preparation: add a random block

Insert a random (or sequential) block such as a pool of dozens of artists (see [Blocks](blocks.md)):

```
1girl, solo, silver hair, starry sky, night, {Artists · Sample}, very aesthetic, masterpiece
```

Configure the pool to draw 2–3 items with random weights and enable **Evolution target**.

## Step 1: draw candidates

Click the draw button at the bottom left (one candidate per click, letting you build your starting pool at your own pace). Estimated Anlas cost displays beside the button and turns red if your balance is insufficient.

Once candidates arrive:

- Click a card to inspect **which artists were drawn**, the seed and the full prompt; offspring also highlight genes added or removed during mutation.
- Favorite cards or press `1`–`9` to assign groups (right-click to rename candidate groups and evolution lines).
- Adjust card size or double-click to open the full viewer (arrow keys navigate, `Esc` closes, and `Space` toggles selection for the breeding pool).

## Step 2: direct breeding & gene control

Select a few favorites and click **Start evolution**, then open the **Evolution** tab:

<img src="../../images/readme/en/explore-evolution.webp" alt="Direct breeding and gene panel" width="100%">

1. **Direct selection:** Check favorite offspring and optionally keep parents from the current generation—the selected members become the next generation's parents (no pairwise scoring step needed). You can toggle membership from the inspector or full viewer as well.
2. **Custom text parents:** Add custom artist strings directly as text parents (e.g., `0.8::artist:sample_alpha::, artist:sample_beta`), or remove individual parents from the current generation.
3. **Gene panel (Pin / Exclude):** View how often each artist appears across current parents and toggle any gene between:
   - **Normal:** Participates in crossover and mutation as usual.
   - **Pinned:** Always kept in upcoming offspring.
   - **Excluded:** Blocked from current-generation draws and future convergence.
4. **Three strategies:**
   - **Diverge:** Encourages broader exploration with stronger mutation and fresh artist injection.
   - **Balanced:** Balances shared style retention with controlled variation.
   - **Converge:** Reinforces shared genes to lock in a cohesive style.
   Crossover preserves shared genes and blends weights; injection replaces existing genes first so artist strings do not bloat endlessly across generations.
5. **Create generation first, then generate:** Clicking **Breed next generation** creates an empty generation first so you can review parents and gene pins before generating (1–32 images per batch). Click **Undo generation** on an empty generation to step back and adjust picks.

## Step 3: cross-generation history & extra draws

- **Expand past generations:** Open any historical generation in the line to adjust its pinned/excluded genes and draw extra offspring using its original parents. Collapsed generations still show how many items are selected.
- **Cross-generation mixing:** Pull historical offspring or parents into the current generation, or breed them alongside current picks.
- **Branch new lines:** Start a fresh evolution line directly from any offspring in the inspector.

## Step 4: harvest your style

When you find a style you love, click **Save as block**:

- **Drawn artists only:** Saves an artist block (multi-selecting merges and deduplicates).
- **Full positive prompt:** Available when a single candidate is selected.

Saved blocks are immediately ready back on the generation page.

## FAQ

- **Why is the evolve button disabled?** Your prompt needs an active sequential or random block marked as an evolution target.
- **Does deleting an exploration delete my gallery images?** No. Deleting removes only the exploration record and candidate copies; Local Gallery originals remain untouched. You can delete explorations directly from the list even when none is open.
- **The first generation looks rough:** Completely normal. Switch to **Diverge** for a couple of rounds and **Exclude** artists pulling the style off-target.
- **Will Style Explore alter my generation draft?** Evolution runs in isolated state and does not overwrite your locked block rolls.

Algorithmic inspiration from [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0); implemented independently in Dart with no copied source code.
