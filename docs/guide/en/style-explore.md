> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Style Evolution (Style Explore)

The hardest part of dialing in an art style isn't finding artists—it's figuring out **"out of hundreds of artists, which two or three mixed at what weights hit my exact taste?"** Style Explore turns that needle-in-a-haystack hunt into a visual **direct breeding workflow**: draw an initial pool of candidates, pick the ones that catch your eye as parents, pin or exclude specific artist genes, and steadily steer the style toward your ideal aesthetic generation by generation.

<img src="../../images/readme/en/explore-main.webp" alt="Style Explore" width="100%">

Open from **Style Explore** in the left navigation bar. Style Explore shares the base prompt and settings with the Generation page; evolution draws automatically inherit a locked seed from the editor (ideal for comparing pure style changes on an identical composition) while isolating temporary main-canvas enhance or upscale parameters.

## Setup: Add an Evolution Target Block

Insert a Random (or Sequential) [block](blocks.md) into your prompt—such as an artist pool containing 20–50 artists—and enable **Include in evolution** on its chip card:

```text
1girl, solo, silver hair, starry sky, night, {Artist Pool · Sample}, very aesthetic, masterpiece
```

> Tip: For a pure "same composition, different style" comparison, **lock a fixed seed** on the Generation page before entering Style Explore. To test how a style generalizes across varied compositions, leave the seed on Random.

## Step 1: Draw Initial Candidates

Click the draw button at the bottom-left (each click draws 1 image so you build your initial pool at your own pace; estimated Anlas updates in real time and the button turns red if your balance is insufficient):

- **Click to inspect genes**: The right inspector immediately displays which artists were drawn, their exact weights, and the full prompt; offspring also highlight genes replaced or removed during mutation;
- **Fast sorting**: Click the heart to favorite, or press `1`–`9` to assign quick groups (right-click to rename groups or evolution lineages);
- **Full-size rapid triage**: Double-click to open the viewer, flip with arrow keys, press `Esc` to close, and hit **`Space`** to toggle candidates in or out of your breeding pool.

## Step 2: Direct Breeding & Fine-Grained Gene Control

Select several favorite candidates, click **Start evolution**, and switch to the **Evolution** tab:

<img src="../../images/readme/en/explore-evolution.webp" alt="Direct breeding and gene panel" width="100%">

1. **Direct breeding (no tedious pairwise tournament rating)**: Simply select the offspring you like from the current generation—and keep any standout parents from the previous round if you want—to form the next parent pool.
2. **Add custom "Text Parents"**: Want to inject a favorite artist from outside your pool into the current lineage? Click to add a custom text parent (for example, `0.9::artist:sample_alpha::, artist:sample_delta`), or remove any parent dragging the look off course.
3. **Gene Panel (Normal / Pinned / Excluded)**: The panel tallies how often each artist appears across the current parents. Click any gene chip to cycle through three states:
   - **Normal**: Participates normally in crossover, weight tuning, and mutation;
   - **Pinned (purple lock)**: Confirms this artist is the core soul of your style—guaranteed to stay in every subsequent offspring;
   - **Excluded (red ban)**: Spotted an artist that keeps warping faces or muddying the palette? Exclude it so both the current draw and future generations strip it out.
4. **Three Evolution Strategies**:
   - **Explore**: Best early on—higher mutation range and fresh artist injection to help break out of local ruts;
   - **Balanced**: Steady progress, balancing shared backbone preservation with subtle variation;
   - **Refine**: Best in later rounds—focuses on reinforcing shared genes and fine-tuning exact weights.
   During crossover, shared genes are preserved with blended weights, and newly injected artists preferentially replace existing slots so artist strings don't bloat indefinitely.
5. **Review the generation first, then generate**: Clicking **Breed next generation** creates an empty generation first so you can double-check your parents and pin/exclude settings, then choose how many images to draw for this batch (1–32) and start. Made a mistake? Click **Undo generation** to roll back cleanly.

## Step 3: Cross-Generation Backtracking, Extra Draws & Branching

- **Revisit any earlier generation**: Reached Generation 4 and feel it drifted? Expand Generation 2, tweak your pinned/excluded genes, and **draw additional offspring** from that generation's original parent list. Collapsed generations still display how many candidates are selected;
- **Cross-generation breeding**: Standout offspring or parents from earlier rounds in the same lineage can be brought into the current generation and bred alongside newer picks;
- **Spawn a parallel branch**: From the right inspector, fork any promising child into a brand-new parallel evolution lineage so you can explore two style directions independently.

## Step 4: Harvest Your Results

Once you find a winning look, click **Save as block**:
- **Drawn artists only**: Saves an artist block (selecting multiple candidates automatically merges and deduplicates artists);
- **Full positive prompt**: Available when a single candidate is selected, bundling composition and lighting alongside the style.

## Practical Power Combos

1. **The Golden Pipeline: Codex Atlas → Style Evolution**: Drawing blindly from hundreds of artists converges slowly. Start in the [Native Codex Atlas](gallery.md#2-native-codex-atlas-find-styles-check-v5-fidelity-build-artist-mixes), pick one anchor artist you love, check their **up to 20 similar artists** along with **V5 fidelity ratings**, send 15–20 compatible artists into the Tag Relay Dock, save them as a block, and drop that block into Style Evolution—you'll often converge on a stunning signature mix in just 2–3 generations.
2. **"Anchor + Supporting Cast" strategy**: Add your single favorite lead artist as a Text Parent and **Pin** them, then put 30 lighting/coloring specialists into your Random pool to discover who pairs best with your anchor.
3. **Fixed-seed weight fine-tuning**: Lock a seed and switch to **Refine** mode to inspect subtle brushstroke and shading differences between weights like `0.7` and `1.1` on the exact same composition, then save the winner as a full [Style Block](blocks.md#style-blocks-bundle-positive-negative-and-generation-settings-together) with attached settings.

## FAQ

- **Why is the Evolve button disabled?** Make sure your prompt contains an enabled Sequential or Random block with **Include in evolution** checked.
- **Does deleting an explore run delete my original images?** No. Deleting only removes the explore run record and its candidate copies—originals in Local Gallery remain untouched. You can also delete multiple old runs straight from the list without opening them.
- **Will Style Explore mess up my Generation page draft?** No. Evolution lineages run in isolated data and never alter block locks or active samples on the main Generation page.

Algorithmic inspiration drawn from [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio) (GPL-3.0); implemented independently in Dart for this project.
