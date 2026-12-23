[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# Prompt translation

Prompt translation adds a reading layer to the English prompt. Copying and generation use the original. For a single tag, you can also use the offline wiki.

## Lightweight translation

Lightweight translation is on by default. Click the translation icon to show or hide exact local matches below each tag. Translation blocks still support model translation and two-way editing.

Try `1girl, 1.2::blue eyes::, long hair`. The editor treats `blue eyes` and `blue_eyes` as the same tag. It leaves unmatched phrases as typed and makes no model requests. The bundled dictionary supplies Chinese labels. Other languages use locally saved tag names.

## Set up a model for translation blocks

**1.** In model and API settings, add your provider, endpoint and credentials and choose a text model. A running local Ollama instance also works.

**2.** Assign the model to prompt translation. Tag and wiki translation have separate selectors. A remote provider receives the text to translate and bills according to its plan.

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="Model assignments" width="100%"></a>

## Using translation blocks

- **Translation blocks** · Switch via the menu beside Translate. Click the translation to edit both directions. Convert a description into English, check names, numbers and weights, then apply. Middle-click toggles the two views.

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="Prompt translation" width="100%"></a>

The screenshot shows an earlier interface. To translate whole sentences in context, switch to translation blocks.

**Next**　[Autocomplete and Tag Wiki](tags-wiki.md) · [Prompt blocks](blocks.md) · [NAI Agent for images](nai-agent.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
