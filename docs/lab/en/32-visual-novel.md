[Home](../../../README.en-US.md)　/　[All guides](../../guide/en/README.md)　/　[Creative Lab](README.md)

<p align="center"><a href="../zh-CN/32-visual-novel.md">简体中文</a> · <a href="../zh-TW/32-visual-novel.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/32-visual-novel.md">日本語</a> · <a href="../ko/32-visual-novel.md">한국어</a></p>

# 32 · A visual novel in one ferry terminal

Build a replayable choice with one background, two sprites and a ferry horn.

**Controls and setup**　[Game library and workshop](../../guide/en/games.md) · [Inpainting, Director Tools and upscaling](../../guide/en/image-tools.md) · [Canvas and history](../../guide/en/canvas.md)

## Set up

Create a small workshop project. The player needs the last ferry. A clerk dozes and another passenger watches the clock. Leave the lower area free for dialogue.

### Prompt ingredients

~~~text
empty ferry terminal, evening, wall clock, empty foreground, wide shot
sleepy ticket clerk, navy uniform, waist up, plain background
anxious traveler, yellow coat, looking up, waist up, plain background
~~~

## Run the comparison

**1.** Treat each line as an art request. Put the clock between the figures. Fit assets one at a time. Align gaze to the clock and keep the window visible.

**2.** Link entrance, wake clerk, follow passenger and gate. Award a ticket-exchange clue after waking the clerk. Gate the receipt option on it. The other route sees the ferry leaving and hints at a replay.

**3.** Save before the fork. Play both ways. Cue the horn at the gate, then mute and verify departure still reads. Start a new game after sending to the local library.

<details>
<summary>Story graph</summary>

<a href="../../images/studio/workshop-graph.png"><img src="../../images/studio/workshop-graph.png" alt="Story graph" width="100%"></a>

<sub>Screenshots show the 3.0 interface with sample artist names, prompts, balances and chats.</sub>

</details>

### A worked notebook example

Gate test. A fresh start following the traveler hides the receipt. Reload and wake the clerk to reveal it and reach the cabin. Repeat the first path to catch stale state.

### What to check if it goes wrong

For stale rules check save version and starting point. If both routes have the receipt, inspect the node granting the clue.

### One more variation

Let returning players discover that the clock runs five minutes ahead.

**[What to record](README.md#sheet)**　Image ID and version / chapter or scene / state before and after / reading or playtest notes

## Related experiments

- [13 Three readings of “I know”](13-expressions.md)
- [33 An interactive picture book for a lost moon](33-picture-book.md)

---

[← Previous](31-illustrated.md) · [Projects across workspaces](README.md#g7) · [Creative Lab](README.md) · [Next →](33-picture-book.md)
