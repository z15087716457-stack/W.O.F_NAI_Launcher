> [← Back to Home](../../../README.en-US.md) · [Guides](README.md)

# Prompt Translation (Lightweight Translation & Translation Blocks)

Staring at a wall of unfamiliar English tags, weight syntax, V5 natural-language prose, or XML sections—and worried about breaking formatting if you edit it? Studio offers two bilingual reading modes: **Lightweight translation (default)** and **Translation blocks**. **Generation and copying always use the original English text**—translations exist purely to help you read, audit, and back-translate without polluting your prompt or spending extra Anlas.

<img src="../../images/readme/en/translation.webp" alt="Lightweight translation and translation blocks" width="100%">

## Choosing Between the Two Modes

Switch freely from the dropdown menu next to the Translate button on the prompt toolbar (your choice is remembered; new drafts default to **Lightweight translation**, while existing drafts containing translation blocks keep block mode):

| Mode | How It Looks | Best For |
| --- | --- | --- |
| **Lightweight translation (default)** | Displays read-only compact translations directly beneath each English segment while leaving the English box fully editable—type, select, paste, and use IMEs like a normal text field | Everyday creation, quickly reading long shared prompts, and editing V5 mixed prose + XML sections in place |
| **Translation blocks** | Folds segments into clickable pill chips; middle-click toggles original vs. translation, left-click opens a two-way editor | Writing ideas in your native language and converting them into English tags (`↑ Translation to original`), or collapsing long prompt sections to save space |

## Lightweight Translation in Detail

After enabling Lightweight translation and clicking Translate:

- **Smart layout that never blocks editing**: Short tags stay in compact two-line pairs (weight syntax is stripped from the translation line for clean reading). Long semantic clauses, natural-language sentences, and V5 XML blocks (`<character>`, etc.) wrap naturally in full without truncating or overlapping.
- **Direct editing + wrench "Needs update" indicator**: Add, delete, or tweak English words directly in the text box—unchanged segments keep their translations intact, while any segment you edit is marked with a **wrench "Needs update"** badge. Click **Translate new / changed text** in the menu to re-translate only those modified parts, saving both time and tokens.
- **Optional "Auto-translate changes" (off by default)**: Available below the divider in the translation dropdown. When enabled, once you pause typing and finish IME composition, Studio checks the local shared glossary cache first and incrementally translates newly added text quietly in the background—without touching your original text or adding undo history steps.
- **Hide or clear anytime**: Translations are strictly a reading overlay. Hiding, clearing, or pressing `Ctrl+C` always gives you the clean English original.

## Translation Blocks & Two-Way Editor

When switched to **Translation blocks**, each translated segment becomes an interactive chip:

| Action | Effect |
| --- | --- |
| **Middle-click a chip** | Instantly flip between original English and translation (great for quick spot checks) |
| **Left-click original text** | Place the cursor to edit English directly |
| **Left-click translated text** | Open the Translation block editor |
| **Nested inside Temporary blocks** | Works inside [Temporary blocks](blocks.md#temporary-blocks-restructure-prompts-without-cluttering-your-library) with single or multi-segment translations—left/middle-click toggles view while generation still uses the original text |

Inside the Translation block editor, beyond editing the English text directly, you can:
- **`↑ Translation to original`**: Write your visual idea in your own language and let the model convert it into standard English tags using the matched local glossary;
- **`↓ Original to translation`**: Refresh the translation after editing the English text;
- **Append refinements / Split / Merge**: Break an overly long block into smaller chips or merge scattered chips back together—every adjustment supports undo.

## How It Avoids Mistranslations: The Local Matched Glossary

Danbooru tags are full of literal-translation traps: a single word might be an artist name, a series title, a character name, or a specific framing term. Before every translation request, Studio **scans your prompt locally** and bundles a matched glossary alongside the request:

| Glossary Field | Local Source |
| --- | --- |
| Canonical tag name & category | Local tag database (distinguishing Artist / Copyright / Character / General, etc.) |
| Known localized name | Local shared translation cache |
| Short definition | Local Tag Wiki (localized summary when available, falling back to the original English Wiki excerpt) |

Built-in guardrails keep results accurate and predictable:
- **Exact full-tag matching only**: Everyday words inside natural-language sentences won't be misread as Danbooru tag entries;
- **Local database is the source of truth for categories**: Artist / Copyright / Character badges only trust verified local database records, never model guesses;
- **Separated name & definition caches**: When the local Wiki updates, stale definitions expire automatically;
- **100% local lookup, zero extra API calls**: The same matched glossary also powers `↑ Translation to original`, tag translation, and Wiki translation.

## Practical Workflows & Ideas

1. **Dissect long "wall-of-text" shared prompts**: Import parameters from Online Gallery or an old local image, then click Lightweight translation—instantly understand 100+ tags and their weight hierarchy, delete or swap out the outfit/weather parts you don't want, and run **Translate new / changed text** to verify before generating.
2. **Bilingual polish for V5 natural-language prose**: V5 lets you mix full English sentences with tags. With Lightweight translation on, seeing full sentence translations right underneath immediately catches misplaced modifiers or awkward subject-verb phrasing.
3. **Draft from native-language ideas fast**: Unsure how to phrase a complex pose or fabric texture in English? Write it in your native language inside a translation block with **`↑ Translation to original`** so the model leverages the local glossary to output standard tags, then double-check its visual meaning in [Tag Expansion](tags-wiki.md) with illustrated mini-Wiki previews—far more accurate than a generic translator.

## Configuring a Translation Model

Translation uses your own LLM provider configured in **Settings → Models & APIs** (OpenAI-compatible APIs, Responses, Anthropic, Gemini, local Ollama, etc.):

<img src="../../images/readme/en/settings-models.webp" alt="Models and APIs settings" width="100%">

1. Add a provider and select a model in **Settings → Models & APIs**;
2. Under **Feature assignment**, pick a fast, lightweight model for **Prompt translation** (on the same page you can also assign models for Prompt interrogation, Tag translation, and Wiki translation).

API keys are stored securely in your OS credential store and used only locally; API usage is billed by your chosen provider.
