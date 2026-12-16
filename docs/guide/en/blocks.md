[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/blocks.md">简体中文</a> · <a href="../zh-TW/blocks.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/blocks.md">日本語</a> · <a href="../ko/blocks.md">한국어</a></p>

# Prompt blocks

A block is a reusable part of a prompt. Build a rainy commute series with a consistent person, rotating outfits and a random backdrop.

## Make three blocks

**1.** Select `short hair, green eyes` and use Save as block. Name it Commuter. You can also create it in the block library. Insert it and set the card to Fixed to include all entries.

**2.** Create Outfits. Paste the three lines below. Commas usually split items, so wrap each outfit in `1::…::` to keep it together. Insert into the character prompt and choose Sequential.

~~~text
1::yellow raincoat, rain boots::
1::white sweater, long skirt::
1::school uniform, blue ribbon::
~~~

**3.** Save `train station`, `bus stop` and `crosswalk` as separate items in a background block. Put it in the base prompt. Choose Random, count 1 and probability 100%. Check the resolved text.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-sequential.webp"><img src="../../../docs/images/readme/en/blocks-sequential.webp" alt="Sequence and next entry" width="100%"></a><br><sub>Sequence and next entry</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-random.webp"><img src="../../../docs/images/readme/en/blocks-random.webp" alt="Random draw options" width="100%"></a><br><sub>Random draw options</sub></td>
  </tr>
</table>

## Control the next draw

- Sequential blocks advance per **request**. Four images in a single batch share an outfit. Use the arrows to go back, lock a favorite and reroll the background. Lower probability to omit it sometimes.

- Random blocks also have weight ranges. Sampling controls which entries appear. Weight controls their emphasis. Start with a fixed weight so you can judge the choices separately.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-locked.webp"><img src="../../../docs/images/readme/en/blocks-locked.webp" alt="Locked selection" width="100%"></a><br><sub>Locked selection</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-dock.webp"><img src="../../../docs/images/readme/en/blocks-dock.webp" alt="Block sidebar" width="100%"></a><br><sub>Block sidebar</sub></td>
  </tr>
</table>

## Keep the source and save a style

Insert plain text for a one-off edit. Use a temporary block to try changes in a draft, compare with the source or restore it. Save a new style block with artist tags, negatives and settings. Drop examples into the editor and reorder the cover and previews.

<a href="../../../docs/images/readme/en/blocks-library.webp"><img src="../../../docs/images/readme/en/blocks-library.webp" alt="Block library with previews" width="100%"></a>

## Tune randomness without losing the baseline

Try a minimum of 0.6, typical 0.9 and maximum 1.3. Compare four previews for a tight distribution with a wider one. Increase spread on the upper side for occasional strong linework. Try soft balancing if several artists draw high at once. These are starting values for the exercise.

<a href="../../../docs/images/readme/en/blocks-rules.webp"><img src="../../../docs/images/readme/en/blocks-rules.webp" alt="Weight distributions and preview" width="100%"></a>

Lock the artists and reroll the background. Then reverse the experiment. Save two favorites with notes on what was fixed and what varied.

## Try a short exercise

Put day and midnight in a time block. Bundle lit streetlights and a dark sign as one candidate. Inspect several previews for conflicts. Keep inseparable terms in one phrase and save the actual resolved text of lucky draws.

[Creative Lab](../../lab/en/README.md) · [06 World draw](../../lab/en/06-world-draw.md) · [07 Rare events](../../lab/en/07-chance.md)

**Next**　[Style exploration and selection](style-explore.md) · [Prompt translation](translation.md) · [NAI Agent for images](nai-agent.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
