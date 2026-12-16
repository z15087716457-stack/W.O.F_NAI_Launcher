[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# Prompt translation

Prompt translation adds a reading layer to the English prompt. Copying and generation use the original. For a single tag, you can also use the offline wiki.

## Set up translation

**1.** In model and API settings, add your provider, endpoint and credentials and choose a text model. A running local Ollama instance also works.

**2.** Assign the model to prompt translation. Tag and wiki translation have separate selectors. A remote provider receives the text to translate and bills according to its plan.

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="Model assignments" width="100%"></a>

## Try both modes

- **Inline** · Choose lightweight translation in the toolbar. Translate `rain, warm light, wet pavement`. Change `warm` to `cold` and refresh only new or changed text. Unchanged translations stay in place.

- **Translation blocks** · Switch via the menu beside Translate. Click the translation to edit both directions. Convert a description into English, check names, numbers and weights, then apply. Middle-click toggles the two views.

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="Prompt translation" width="100%"></a>

Automatic updates start off. When enabled they check the cache and translate edits after a pause. For a misread artist name, check category, aliases and matched glossary terms. For an empty result, check assignment and provider errors.

## Read a weighted prompt without losing its syntax

Translate `1.2::warm light, window light::`. Compare the number, double colons and group boundaries with the source. Change the second term and refresh. For an artist name that resembles a common word, verify its category in the wiki and keep its spelling.

## Try a short exercise

Translate “she watches the person in the glass” twice. Is it a stranger beyond the pane or her own reflection? Check head count, gaze and which side of the glass holds the figure. Settle these relations before adding emphasis.

[Creative Lab](../../lab/en/README.md) · [06 World draw](../../lab/en/06-world-draw.md) · [08 Camera](../../lab/en/08-camera.md)

**Next**　[Autocomplete and Tag Wiki](tags-wiki.md) · [Prompt blocks](blocks.md) · [NAI Agent for images](nai-agent.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
