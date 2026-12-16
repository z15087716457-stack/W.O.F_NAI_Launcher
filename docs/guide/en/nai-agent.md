[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/nai-agent.md">简体中文</a> · <a href="../zh-TW/nai-agent.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/nai-agent.md">日本語</a> · <a href="../ko/nai-agent.md">한국어</a></p>

# NAI Agent for images

NAI Agent is the image assistant in the generation workspace. Studio 3.0 bundles Pi 1.9.0. Start with a read-only analysis, then review a proposed edit.

## Connect a model and choose permissions

**1.** Add a model that supports tool calls in model settings. Image analysis also needs vision support. The model service and NovelAI image account have separate setup and billing.

**2.** Open NAI Agent on the generation or style page. Select the model and Read only at the bottom. Drop in an image or attach it with @. Ask which three terms influence lighting and request analysis only.

<a href="../../../docs/images/readme/en/gen-agent.webp"><img src="../../../docs/images/readme/en/gen-agent.webp" alt="Image assistant beside the canvas" width="100%"></a>

## Review changes before sending

> Keep the character, artist tags and framing. Create a Prompt Set card with dawn, noon and dusk lighting. Wait before generating.

**1.** Switch to Ask and send the request above. Review characters, negatives and lighting in each entry and import one. Check the active model and references separately because importing prompts leaves them in place.

**2.** For a long prompt, request temporary blocks for character, setting and light. Check deletions, weights and character assignment in the diff. Return to read-only mode for advice.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-promptset.webp"><img src="../../../docs/images/readme/en/agent-card-promptset.webp" alt="Prompt Set card" width="100%"></a><br><sub>Prompt Set card</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-diff.webp"><img src="../../../docs/images/readme/en/agent-card-diff.webp" alt="Prompt diff" width="100%"></a><br><sub>Prompt diff</sub></td>
  </tr>
</table>

Import sends the prompts to the editor. Generate on an individual scene requests one image for that scene. Ask to revise only a named entry and check its version marker. Save the set as a sequential block from the card menu for later use.

## Check cost and tool access

Auto allows routine workspace changes. Full access also permits file and command operations. For each generation or cloud image action, review the action, count, balance and estimate on its price card. Even a zero estimate needs confirmation.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-gate.webp"><img src="../../../docs/images/readme/en/agent-card-gate.webp" alt="Action review" width="100%"></a><br><sub>Action review</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-images.webp"><img src="../../../docs/images/readme/en/agent-card-images.webp" alt="Generated results" width="100%"></a><br><sub>Generated results</sub></td>
  </tr>
</table>

Use / for commands and skills, or `/compact` to shorten long context. Configure MCP tools in settings. Review bridge permissions for external agents or Krita. A bridge can prepare the draft. Start image generation in Studio.

## Ask for a critique you can test

> Compare these two images. Separate visible differences, possible causes and subjective preferences. Give three independent tests, starting with one that requires no new generation.

Try a tighter crop and a neutral backdrop before repainting. Turn your review sequence into a custom Skill for consistent checks.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-ask.webp"><img src="../../../docs/images/readme/en/agent-card-ask.webp" alt="Assistant questions" width="100%"></a><br><sub>Assistant questions</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-settings.webp"><img src="../../../docs/images/readme/en/agent-card-settings.webp" alt="Settings review" width="100%"></a><br><sub>Settings review</sub></td>
  </tr>
</table>

## Try a short exercise

Ask for two ways to make the station feel emptier while protecting the person and blue umbrella. Request proposed removals and what might be lost. Start read-only, then pick one suggestion for a diff. If identity changes, narrow the edit.

[Creative Lab](../../lab/en/README.md) · [26 Art director](../../lab/en/26-direction.md) · [29 Storyboard](../../lab/en/29-storyboard.md)

**Next**　[Prompt blocks](blocks.md) · [Local semantic and image search](rag.md) · [Costs, backups and troubleshooting](faq.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
