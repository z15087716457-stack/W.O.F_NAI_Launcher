# Third-Party Notices

## Geist Typography

The bundled Geist and Geist Mono fonts are licensed under SIL OFL 1.1.
The full notice is in `assets/licenses/Geist-OFL.txt` and on the app's license page.
`GeistMono-Prototype600.ttf` and `GeistMono-Prototype700.ttf` are derived from
the bundled Medium font by `tool/fonts/build_prototype_weights.py`. Only SFNT
weight metadata and checksums change; all glyphs, metrics, kerning, hinting and
name tables remain unchanged. These two files retain the same OFL license.

## Native Local Upscaling

The bundled unmodified Real-ESRGAN NCNN/Vulkan v0.2.0 engine and default
Real-ESRGAN x4plus Anime model use the MIT license. Full engine, NCNN,
libwebp and glslang notices, official sources and runtime dependencies
are included under `assets/local_upscale/`. The compiled manifest pins
the engine and model archive versions, SHA-256 hashes and file sizes.
See `assets/local_upscale/THIRD_PARTY_NOTICES.md` and `windows/LICENSE`.

## Danbooru/e621 Tag Data

The bundled `assets/databases/tag_catalog.db` is generated from the complete
`danbooru_e621_merged.csv` snapshot distributed by
[ComfyUI-Lora-Manager](https://github.com/willmiao/ComfyUI-Lora-Manager).
The tag data originates from
[DraconicDragon/dbr-e621-lists-archive](https://github.com/DraconicDragon/dbr-e621-lists-archive).
Both Danbooru categories `0`, `1`, `3`, `4`, and `5` and e621 categories `7`
through `12`, `14`, and `15` are imported. The source snapshot, URL, SHA256,
expected record counts, and included category set are locked in
`tool/tag_catalog/source_lock.json`.

The source data is dedicated to the public domain under the Unlicense:

> This is free and unencumbered software released into the public domain.
> Anyone is free to copy, modify, publish, use, compile, sell, or distribute
> this software, either in source code form or as a compiled binary, for any
> purpose, commercial or non-commercial, and by any means.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
> ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
> WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

ComfyUI-Lora-Manager is GPL-3.0 licensed. Only its pinned copy of the
Unlicense tag dataset is used here; no Python, JavaScript, or other GPL
implementation code from that project is included in this application.

## DanbooruSearchOnline Chinese Semantic Data

`assets/databases/tag_semantics.db` is an independent Chinese semantic
supplement derived from the `origin_database/tags_enhanced.csv` snapshot in
[SuzumiyaAkizuki/DanbooruSearchOnline](https://github.com/SuzumiyaAkizuki/DanbooruSearchOnline),
commit `4e99f95adfcd53a8cabd1eb097294b1c7af069a6`.
The upstream repository declares GPL-3.0. This imported data retains that
notice; it is not relicensed under the application code's MIT license.
The complete upstream license is included as
`assets/licenses/DanbooruSearchOnline-GPL-3.0.txt` and registered on the
application's license page.

The original GBK CSV is retained unchanged in `tool/tag_semantics/sources/`.
`tool/tag_semantics/source_lock.json` records the pinned URL, size, SHA-256,
license and expected counts; `build_profiles.py` is this project's converter.
It parses Chinese synonyms, derives the first synonym as the core term,
and keeps the supplied short explanation separate from the full Wiki.
Three anomalous source rows are preserved in a review table instead of
being used as canonical tags. No upstream application implementation is copied.
See `tool/tag_semantics/README.md` for the conversion and coverage boundaries.

The tag-search reference corpus in `tool/rag/danbooru_tags.csv` is a separate,
unchanged UTF-8 snapshot from the DanbooruSearch Hugging Face Space, revision
`f50d563d8b40f126e1509c1291977afd73b173dc` (48,308 rows). Its checksum and source
are recorded in `tool/rag/danbooru_tags.source.json`. This data retains the same
upstream GPL-3.0 notice and bundled license; the application's independently
written retrieval implementation is not copied from the upstream engine.

## Danbooru Co-occurrence Data

The bundled `assets/databases/cooccurrence.db` is generated only from
`danbooru_tags_cooccurrence.csv` in the
[newtextdoc1111/danbooru-tag-csv](https://huggingface.co/datasets/newtextdoc1111/danbooru-tag-csv)
dataset. The upstream README declares the dataset under the MIT License. The
pinned revision, source URL, SHA256, output hash, and record count are recorded
in `tool/database/cooccurrence_source_lock.json`. The dataset's separate base
tag CSV is not used by this application.

## OpenCC Dictionaries

`tool/l10n/opencc/` contains dictionaries exported from
[OpenCC](https://github.com/BYVoid/OpenCC) 1.4.2 (`s2twp` chain). They are used
only at development time to generate the Traditional Chinese (Taiwan) interface
text and are not packaged with the application. OpenCC is licensed under the
Apache License 2.0; the full license text is in `tool/l10n/opencc/LICENSE`.

## Writing Studio title fonts

[Noto Serif SC](https://github.com/google/fonts/tree/main/ofl/notoserifsc)
and [Cormorant Garamond](https://github.com/google/fonts/tree/main/ofl/cormorantgaramond)
are unmodified variable fonts licensed under the SIL Open Font License 1.1.
Copyright notices and license texts are included in
`assets/licenses/NotoSerifSC-OFL.txt` and `assets/licenses/CormorantGaramond-OFL.txt`.

## Pretendard

`assets/fonts/Pretendard-*.otf` are the unmodified Regular, Medium, SemiBold
and Bold static fonts from [Pretendard](https://github.com/orioncactus/pretendard)
1.3.9, bundled as the Korean fallback after HarmonyOS Sans SC. Pretendard is
Copyright (c) 2021 Kil Hyung-jin, with Reserved Font Name Pretendard, and is
licensed under the SIL Open Font License 1.1; the full text is in
`assets/licenses/Pretendard-OFL.txt` and on the app's license page.

## Pica

This project contains a pure Dart port of the Lanczos3 resize pipeline from
[Pica](https://github.com/nodeca/pica).

The MIT License

Copyright (C) 2014-2017 by Vitaly Puzrin

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

## PromptCard-Studio (algorithm reference)

The style-exploration deep-iteration mutation engine
(`lib/core/utils/explore_mutation_engine.dart`) is a pure Dart
reimplementation whose *algorithm design* is inspired by
[monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)
(`backend/app/style_explore_algorithm.py`, `generate_deep_candidates`).
PromptCard-Studio is licensed under GPL-3.0. No source code from that
project is copied into this application; the Dart implementation follows
the same high-level semantics (per-parent fairness guarantee, random
injection quota, weighted-parent crossover, dedup attempts) with
intentional, documented deviations for this app's prompt-block model.

---

## Text Studio Built-in Soundscape & Foley Audio Assets

All 68 built-in OGG Vorbis audio assets under `assets/sounds/text_studio/` are
loudness-normalized, trimmed, and seamless-loop mastered from open-licensed
recordings (see full per-file ledger in `assets/licenses/TextStudio-Audio-LICENSES.md`):

- **Meta Open Sound / Oculus Audio Pack** — Licensed under
  [Creative Commons Attribution 4.0 International (CC-BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
  Source: https://github.com/facebookincubator/Meta-open-sound/tree/main/corpora/oculus-audio-pack
  Changes made: trimmed, loudness-normalized, seamless-loop crossfaded, and encoded to OGG Vorbis.
- **Kenney RPG Audio & Casino Audio** — CC0 1.0 Universal (Public Domain).
- **Wyzowl SFX Kit** (`wyzowl/sfx-kit`) — CC0 1.0 Universal (Public Domain).
- **OpenGameArt CC0 Assets** — CC0 1.0 Universal (Public Domain).
- **Blanket** (`rafaelmardojai/blanket`) — Strictly CC0 1.0 / Public Domain tracks only (`wind`, `fireplace`, `coffee-shop`, `summer-night`).
- **Moodist** (`remvze/moodist`) — CC0 / Pixabay Content License.
- **Better SFX** (`devhims/better-sfx`) — Better SFX License 1.0 (commercial and open-source redistribution permitted without attribution).
- **flutter_soloud** (SoLoud audio engine wrapper) — MIT / Zlib.

## Phosphor Icons

MIT License

Copyright (c) 2023 Phosphor Icons

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.


## Reading paper textures

Paper textures in assets/images are bundled unchanged. Studio tints and layers them at runtime. These textures and their adaptations retain CC BY-SA 3.0.
Transparent Textures (Mike Hearn) · https://www.transparenttextures.com/
Subtle Patterns · https://www.toptal.com/designers/subtlepatterns/
Handmade Paper · Le Marquis · https://www.transparenttextures.com/patterns/handmade-paper.png
Cream Paper · Devin Holmes · https://www.transparenttextures.com/patterns/cream-paper.png
Rice Paper #3 · Atle Mo · https://www.transparenttextures.com/patterns/rice-paper-3.png
Black Paper · Atle Mo · https://www.transparenttextures.com/patterns/black-paper.png
CC BY-SA 3.0 · https://creativecommons.org/licenses/by-sa/3.0/
