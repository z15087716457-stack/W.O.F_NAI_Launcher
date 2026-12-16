[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/21-taste.md">简体中文</a> · <a href="../zh-TW/21-taste.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/21-taste.md">日本語</a> · <a href="../ko/21-taste.md">한국어</a></p>

# 21 · A taste journal without artist names

Practice reading color on three public samples, then compare your favorites and rejects.

**Controls and setup**　[Local Gallery and parameter reuse](../../guide/en/gallery.md) · [Local semantic and image search](../../guide/en/rag.md) · [Canvas and history](../../guide/en/canvas.md)

## Set up

Look for three seconds per image. Mark first fixation, figure size and brightest area. Vote separately for the one to hang on a wall and the one to borrow from for your next piece.

### A close look at public artwork

<table>
  <tr>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c01.jpg"><img src="../../../assets/images/explore-example-c01.jpg" alt="Small figure in mint ruins" width="100%"></a><br><sub>A · Small figure in mint ruins</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c04.jpg"><img src="../../../assets/images/explore-example-c04.jpg" alt="White dress by dark blue water" width="100%"></a><br><sub>B · White dress by dark blue water</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c12.jpg"><img src="../../../assets/images/explore-example-c12.jpg" alt="Foreshortening against pink" width="100%"></a><br><sub>C · Foreshortening against pink</sub></td>
  </tr>
</table>

These are existing style exploration samples from the repository. They differ in subject and framing. Use them for observation. They cannot establish the effect of a tag or reference strength.

<details>
<summary>Open after looking · Reproduce two pixel counts</summary>

In A, B and C, pixels with every RGB channel at least 200 account for 12.6%, 1.3% and 12.5%. Pixels whose highest and lowest channels differ by at least 96 account for 0.8%, 22.1% and 68.1%. These thresholds are arbitrary aids for this exercise. Neither count measures beauty or perceptual brightness.

Run Python with Pillow at the repository root. Each row gives the image ID, light share and high-spread share in percent.

~~~python
from PIL import Image

for number in ('01', '04', '12'):
    with Image.open(f'assets/images/explore-example-c{number}.jpg') as src:
        rgb = src.convert('RGB')
        pixels = list(rgb.get_flattened_data() if hasattr(rgb, 'get_flattened_data') else rgb.getdata())
    light = sum(min(p) >= 200 for p in pixels)
    spread = sum(max(p) - min(p) >= 96 for p in pixels)
    print(number, round(100 * light / len(pixels), 1), round(100 * spread / len(pixels), 1))
~~~

</details>

## Run the comparison

**1.** A’s slopes dwarf the figure. B’s white dress stands out against deep blue water. In C a foreshortened leg cuts across pink. Cover the figures and vote again. Does the order change?

**2.** Open the measurement notes. A and C have similar light-pixel shares but very different channel spreads. Refine “bright” into pale expanses, lights on dark, or bold color clashes.

**3.** Pair six favorites with six unsaved peers of similar date and subject. Hide settings, pick from each pair and give a reason. Only then read tags and count that trait on both sides.

<details>
<summary>Local Gallery and metadata</summary>

<a href="../../images/readme/en/gallery.webp"><img src="../../images/readme/en/gallery.webp" alt="Local Gallery and metadata" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

A for the wall and C for practice could mean space for display, motion for study. Try C’s low angle in A’s ruins. Does scale overwhelm momentum?

### What to check if it goes wrong

Unstarred may mean overlooked. Set ambiguous pairs aside and repeat on another subject before generalizing.

### One more variation

Predict something falsifiable, such as picking a white glint on navy even without a person. Keep one deliberate counterexample.

**[What to record](README.md#sheet)**　Source and selection filter / reason to keep / counterexample / collection or next brief

## Related experiments

- [23 Do you love what you draw most?](23-habits.md)
- [27 Style research · Where does the glow come from?](27-researcher.md)

---

[← Previous](20-pixel.md) · [Gallery and taste](README.md#g5) · [Creative Lab](README.md) · [Next →](22-salvage.md)
