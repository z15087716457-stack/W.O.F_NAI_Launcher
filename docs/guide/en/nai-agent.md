> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# NAI Agent

NAI Agent is the AI creative assistant built right into Studio on top of **Pi 1.8.0**. Describe what you want in natural language, and it invokes Studio's full native toolset on your behalf: reading your draft, inspecting the canvas and local images, searching tags, Tag Wiki, and Online Gallery, running local RAG semantic search, splitting complex prompts into temporary blocks, organizing blocks and gallery folders, configuring references, drafting multi-scene Prompt Set cards, and preparing generation quotes. **Every change is shown in a transparent card, and almost every edit supports one-click single or batch undo.**

<img src="../../images/readme/en/gen-agent.webp" alt="NAI Agent on the generation page" width="100%">

## Quick Setup

1. Add an LLM provider in **Settings → Models & APIs** (supports OpenAI-compatible APIs, OpenAI Responses, Anthropic, Gemini, local Ollama, and native Pi OpenCode Go routing), and pick a model with vision and tool-calling support;
2. Click the **NAI Agent** button at the top of the Generation or Style Explore page to open the right sidebar (you can also enable **Open Agent sidebar on startup** under **Settings → Overview → Quick toggles**);
3. Choose your model, thinking level, and permission mode at the bottom of the sidebar, and start collaborating.

NAI Agent runs on your own configured model provider; chat token costs are billed directly by that provider.

## Deep Integrations & Practical Workflows (What It Can Do for You)

Don't treat NAI Agent like a chatbox that only spits out a few English tags—chain it with Studio's other modules to build a complete high-efficiency creative pipeline:

### 1. Pair with Local Semantic Search (RAG): Turn Your Gallery & Blocks into Agent Memory

Once you build local vector indexes in [Settings → Semantic search](rag.md), the agent automatically unlocks **`studio_search`**, a cross-library semantic retrieval tool covering all four sources (`gallery`, `blocks`, `wiki`, `tags`):

- **Find visually similar past images & study their metadata**: *"Search my gallery visually for 5 favorited night scenes closest to the current canvas mood, read their lighting tags and sampler parameters, and summarize how to apply them to this draft."* (`studio_search(source="gallery", mode="visual")` + `image_read`)
- **Dig up niche, precise tags with low popularity weight**: *"Find 10 English tags for 'wet asphalt reflecting neon lights after rain', avoid overly generic terms, and exclude anything already in my prompt."* (The agent can lower `popularity_weight` per query to unearth niche tags without changing your global settings.)
- **Pull matching blocks by meaning from hundreds of saved items**: *"Check my block library for anything with film grain or warm vintage lighting, show me the matches, and insert the best one into the main prompt."* (`studio_search(source="blocks")` + `block_query`)
- **Find and attach references automatically**: *"Find two side-lit white-haired girl images in my gallery and attach them as style references for the current draft."*

### 2. Prompt Set Cards for Storyboards, Outfit Try-Ons, and Framing Matrices

Ask the agent to design multiple prompts at once—a 6-scene short story, 8 outfits for the same OC, dawn-to-midnight lighting studies of one setting, or varied camera angles—and it builds a structured **Prompt Set card** right in chat:

<img src="../../images/readme/en/agent-card-promptset.webp" alt="Prompt Set card" width="460">

- **Per-scene independent editing**: Each scene holds its own positive prompt, negative prompt, multi-character prompts, character positions, and optional generation parameters. Expand **Generation settings** to inspect details—shared settings appear muted while scene-specific overrides are highlighted.
- **One-click single-image Generate per scene**: Clicking **Generate** on a scene card imports that scene and directly confirms **1 image** with no redundant popup; click again anytime to reroll. Every generated result is archived under that scene's thumbnail strip (marked with a green dot) and persists across app restarts.
- **Incremental revisions & save as block**: Say *"Change scene 5 to a bright crisp morning"* and the agent updates the card in place as `v2 · 1 changed` (with yellow dots marking revised scenes). When happy, use the `⋯` menu to save the entire set as a Sequential or Random [block](blocks.md).

### 3. Surgical Edits on Complex Prompts with Temporary Blocks

Staring at a tangled 150-tag wall of text? Start by telling the agent:

> "Split my current main prompt into temporary blocks by style, character appearance, outfit, pose, and lighting/scene. Keep the exact wording, separators, and weights untouched—just organize the structure."

Once split, you can click any individual temporary block to tweak it yourself, or tell the agent *"Only rewrite the 'Outfit' temporary block into a winter coat—don't touch any other block."* Save keepers via **Save as new block**, or compare / restore back to plain text anytime. See [Temporary Blocks](blocks.md#temporary-blocks-restructure-prompts-without-cluttering-your-library).

### 4. Online Gallery & Local Gallery Batch Assistant

- **Per-page Online Gallery metadata inspection**: Both the built-in agent and external agents share the `online_gallery` tool, allowing them to inspect the artwork you are currently browsing, search posts, read character positions and full generation parameters for a **specific page** of multi-image posts, download originals into the workspace or Local Gallery, and turn them straight into Prompt Set cards.
- **Batch folder organization for Local Gallery**: *"Find all landscape scenery images I generated last week, move them to the 'Background Assets' folder, and send low-resolution rejects to the trash pool."* Batch actions from the same turn are consolidated into a single gallery card showing thumbnails, progress, and breakdown—**with full batch undo**, and deletions only move files to the recoverable trash pool.

### 5. Review-and-Refine Critique Loop

Send a freshly generated image (or drag in any reference image) to the agent: *"Check this image's hands, lighting, and proportions, adjust the positive and negative prompts to fix the issues, and prepare a generation quote."* (Images in earlier turns are automatically downscaled to lightweight copies after their initial high-res read, keeping visual precision high while keeping long-session context lean.)

---

## Transparent Cards in Chat

NAI Agent never edits your workspace silently—every action appears as an inspectable card:

### Thinking & Tool Steps

<img src="../../images/readme/en/agent-card-thinking.webp" alt="Thinking and tool steps" width="460">

Model reasoning is collapsed by default, with every tool call listed in execution order (you can freely expand or collapse steps even while the model is still streaming).

### Tag Search Results

<img src="../../images/readme/en/agent-card-tags.webp" alt="Tag search results" width="460">

Matched canonical tags, localized names, and post counts from `tag_query` or `studio_search` attach right beneath the step, with Wiki summaries on hover.

### Prompt & Parameter Diff Cards

<img src="../../images/readme/en/agent-card-diff.webp" alt="Prompt and parameter changes" width="460">

Green additions and red removals make edits obvious at a glance, with parameter changes listed cleanly as old → new. Multiple edits in one turn roll up into **Changes · N** with **Undo all** or per-card undo; if you manually edit the draft afterward, undo automatically locks to avoid overwriting your newer changes.

### Character Positions, Settings Changes & Gallery Batch Cards

<table>
  <tr>
    <td width="33%"><img src="../../images/readme/en/agent-card-position.webp" alt="Character positions"></td>
    <td width="33%"><img src="../../images/readme/en/agent-card-settings.webp" alt="Settings change"></td>
    <td width="33%"><img src="../../images/readme/en/agent-card-gallery.webp" alt="Gallery actions"></td>
  </tr>
</table>

- **Character Position Board**: A mini aspect-ratio grid showing each character's exact coordinates;
- **Settings Change Card**: Lists old → new values with one-click undo and a shortcut straight to that settings section;
- **Gallery Action Card**: Displays affected thumbnails and item counts with one-click batch undo.

### Clarifying Questions & Action Approvals

<table>
  <tr>
    <td width="50%"><img src="../../images/readme/en/agent-card-ask.webp" alt="Clarifying question"></td>
    <td width="50%"><img src="../../images/readme/en/agent-approval.webp" alt="Action approval card"></td>
  </tr>
</table>

When a request is ambiguous, the agent presents selectable option cards to clarify; in **Ask** mode, editing, deleting, moving, or running commands displays a detailed parameter approval card first.

### Before Spending Anlas: Single-Request Price Confirmation Card

<img src="../../images/readme/en/agent-card-gate.webp" alt="Price confirmation card" width="460">

**v2.8.0 strict confirmation boundary**:
- Before the agent initiates any generation, variation/enhance, or cloud image tool request, it always opens a price confirmation card showing the model, resolution, single-request image count (respecting the dynamic canvas pixel cap, with no automated looping), unit cost, reference encoding cost, total cost, and current balance;
- **Every permission mode—including Full access and 0-Anlas free requests—requires your explicit click on each price confirmation card.** There is no unattended auto-generation;
- Clicking the **Generate** button yourself on a Prompt Set card directly confirms that single image generation for that scene.

### Generated Outputs & Turn Summary

<img src="../../images/readme/en/agent-card-images.webp" alt="Turn outputs" width="460">

Generated images appear directly in the thread and in the **Outputs** tab, alongside duration, Anlas spent, edit count, tool calls, and token usage. Long sessions load only the recent turns around the latest compaction point first—scroll up or use the history panel to jump to older turns without lag.

---

## Permission Modes

| Mode | Behavior |
| --- | --- |
| **Read-only** | Reads, analyzes, searches tags, and discusses only—never edits drafts or initiates generation |
| **Ask** | Requests approval before editing drafts/blocks/gallery, running commands, or invoking unfamiliar tools |
| **Auto** | Performs routine workspace edits directly; **generation and cloud image operations still require explicit confirmation on each price card** |
| **Full access** | Runs files, commands, and other local tools directly; **generation and cloud image operations still require explicit confirmation on each price card** |

> The agent cannot escalate its own permission mode via any tool—permissions are always controlled manually by you. Clicking Stop in the Agent sidebar or on the main toolbar immediately cancels an in-flight generation.

## Skills, MCP, CodeMode & External Bridge

<img src="../../images/readme/en/settings-agent.webp" alt="NAI Agent settings" width="100%">

- **Skills**: On-demand playbooks loaded into the agent. Built-in skills include `nai-studio` (full Studio tool conventions) and `nai-prompt` (V4 / V4.5 / V5 prompting best practices). You can write custom skills for your OC sheets, preferred style workflows, or naming rules in `agent-data/skills/` (global) or workspace `skills/` (workspace takes priority) and invoke them anytime with `/skill:name`.
- **Slash commands & shortcuts**: Type `@` to reference files or images, `/` to browse commands and skills; run `/compact` in long threads to summarize earlier context (you can keep typing your next draft while compaction runs); also supports next-message suggestions, prompt-cache warmth indicator, edit-and-resend, and regenerate.
- **MCP & CodeMode**: Add external MCP servers in **Settings → NAI Agent** (supports stdio, Streamable HTTP, and OAuth with encrypted credential storage). Built-in **CodeMode** lets the agent orchestrate multiple Studio tool calls inside a single sandboxed script turn, dramatically cutting back-and-forth latency.
- **External Agent integration (External MCP / `studio-bridge` / Krita)**: You can expose Studio's tools, enabled Skills, and guidance to external AI coding or creative clients via `external-mcp` or `studio-bridge`. External agents can read/write drafts, search tags/gallery/blocks, and send Prompt Set cards directly to the sidebar (which opens automatically), **but v2.8.0 has removed direct generation endpoints from the external bridge—all actual image generation and inpainting are initiated by you directly inside Studio**.
