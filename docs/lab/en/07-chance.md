[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/07-chance.md">简体中文</a> · <a href="../zh-TW/07-chance.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/07-chance.md">日本語</a> · <a href="../ko/07-chance.md">한국어</a></p>

# 07 · Hide an unlikely event in an ordinary scene

Let a second moon occasionally appear over a familiar corner. Turn a chance detail into the opening of a story.

**Controls and setup**　[Prompt blocks](../../guide/en/blocks.md) · [Canvas and history](../../guide/en/canvas.md) · [Local Gallery and parameter reuse](../../guide/en/gallery.md)

## Set up

Put line one in the base. Put the remaining three grouped entries in a random event block, one per draw. Adjust appearance probability separately from emphasis.

### Prompt ingredients

~~~text
quiet street corner, closed bakery, evening sky, reflective windows
1::two moons, pale sky::
1::paper fish floating in the air::
1::a single glowing footprint, sidewalk::
~~~

## Run the comparison

**1.** Start at full probability. Check the text preview and isolate one event before testing whether the model follows it. Leave ample sky for the moons.

**2.** Try 15% for the whole block. A selected tag may still be absent from the image. Log two columns, present in prompt and visible in image.

**3.** Lock the double moon when it appears. Move to the shop window and try to show the extra moon only in reflection. Open the bakery next morning with a single clue from the night.

<details>
<summary>Block sidebar</summary>

<a href="../../images/readme/en/blocks-dock.webp"><img src="../../images/readme/en/blocks-dock.webp" alt="Block sidebar" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Assuming independent redraws, a 15% block misses ten times with probability 0.85¹⁰ ≈ 19.7%. With three equally likely items, two moons reaches the text only 5% of the time. Images in one request share the draw.

### What to check if it goes wrong

A short run can miss every event. Fix an entry to inspect it. Pool mutually exclusive ideas so separate blocks cannot all compete for attention.

### One more variation

For a spot-the-difference pair, keep the ordinary original and inpaint one anomaly. Save the event block as “Look again”.

**[What to record](README.md#sheet)**　Fixed block / varied line or draw / expected scene / first thing seen

## Related experiments

- [06 Design a working harbor in a city without a sea](06-world-draw.md)
- [26 Art direction · A year at the floating post office](26-direction.md)

---

[← Previous](06-world-draw.md) · [Prompt design](README.md#g2) · [Creative Lab](README.md) · [Next →](08-camera.md)
