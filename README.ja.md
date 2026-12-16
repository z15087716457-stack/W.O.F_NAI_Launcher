<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 画像生成ランチャー</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 をダウンロード</b></a>　·　<a href="docs/guide/ja/README.md"><b>チュートリアル一覧</b></a>　·　<a href="docs/guide/ja/quick-start.md"><b>初めての生成</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>変更履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

**W.O.F NAI Studio** は Windows と macOS で使える非公式の NovelAI 画像生成クライアントです。プロンプトの編集、作家タグの調整、キャラクターの参照、部分修正、原画像の管理をひとつのウィンドウで行えます。

**初めての方へ**　オンライン生成には NovelAI アカウントまたは互換サービスが必要です。ゲストでも画像の閲覧、タグ検索、ブロック整理ができます。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="画像生成と無限キャンバス" width="100%">
</picture>

<p align="center"><sub>左でモデル・プロンプト・人物を設定し、中央で画像を比較。右から履歴を開けます。</sub></p>

## 画像生成の主な機能

| 機能 | できること |
| --- | --- |
| **[テキストからの生成と人物](docs/guide/ja/generation.md)** | V5 または V4.5 で背景と各人物の容姿・動作・位置を分けて指定。送信前に消費量を確認できます。 |
| **[プロンプトとブロック](docs/guide/ja/blocks.md)** | 補完、意味の確認、翻訳、重み付けに対応。人物・衣装・背景を別々に保存し、固定・順番・ランダムで組み合わせます。 |
| **[作家タグと画風探索](docs/guide/ja/style-explore.md)** | 作例を見て複数の作家タグを組み合わせます。気に入った結果を選び、作家を固定・除外して次の候補を作れます。 |
| **[参照と仕上げ](docs/guide/ja/references.md)** | 元絵の構図を使い、V4・V4.5 の Vibe で色調を、精密参照で人物や衣装を指定。部分修正、線画抽出、背景除去、拡大もできます。 |
| **[キャンバスとギャラリー](docs/guide/ja/gallery.md)** | 複数回の結果を並べ、日付・プロンプト・類似画像で検索。生成情報が残っている画像から設定を戻せます。 |
| **[NAI Agent](docs/guide/ja/nai-agent.md)** | タグ調査、長いプロンプトの整理、絵コンテの案出しを依頼し、変更点とクラウド処理の費用を確認できます。 |

## テキストからの生成・人物配置・翻訳

**雨の駅で電車を待つ2人を描く。** 共通欄に駅、天気、人数、構図を書き、左の人物に赤いコート、右の人物に青い傘を指定します。位置はドラッグで決めます。知らないタグは意味・関連語・作例を調べたり、原文に訳を添えたりできます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ検索と関連語・作例" width="100%"></a><br><sub>タグ検索と関連語・作例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="プロンプト翻訳" width="100%"></a><br><sub>プロンプト翻訳</sub></td>
  </tr>
</table>

[生成設定と複数のキャラクター](docs/guide/ja/generation.md) · [入力補完とタグ百科](docs/guide/ja/tags-wiki.md) · [プロンプト翻訳](docs/guide/ja/translation.md)

## ブロックと画風探索

**同じ人物に3着を試す。** 外見は固定ブロックに入れます。レインコート、セーター、制服を順番ブロックに入れると、リクエストごとに着替えます。画風を比べるときは衣装をロックし、作家のブロックをランダムにします。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a><br><sub>作例付きブロック一覧</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="法典図鑑とタグ中継ドック" width="100%"></a><br><sub>法典図鑑とタグ中継ドック</sub></td>
  </tr>
</table>

**好みの組み合わせを保存。** 法典図鑑から作家タグを中継ドックに送り、重みを調整します。シードを固定して候補を比較し、好みの画像から次の世代を作ります。作家タグ、除外したい要素、設定をまとめて画風ブロックに保存できます。

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="候補と系統、作家の重み" width="100%"></a>

[プロンプトブロック](docs/guide/ja/blocks.md) · [法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md) · [画風探索と選抜](docs/guide/ja/style-explore.md)

## 参照画像・部分修正・拡大

**人物を残して上着を替える。** V5 で設定画と服の資料を人物・衣装の参照に分けます。袖口だけを直すなら、そこだけマスクして描き直し、スペースで元絵と比較。最後に端末またはクラウドで拡大できます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="精密参照の種類と強度" width="100%"></a><br><sub>精密参照の種類と強度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="部分修正エディター" width="100%"></a><br><sub>部分修正エディター</sub></td>
  </tr>
</table>

[画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) · [インペイント・ディレクターツール・拡大](docs/guide/ja/image-tools.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md)

## 過去の画像と生成設定の活用

**過去の1枚から再開。** 日付で移動するか、ローカル索引で似た絵を探します。原画像から生成設定を読み込み、アシスタントに光の表現を3案出してもらい、変更点を確認して1案を試せます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="ローカルギャラリーと設定の再利用" width="100%"></a><br><sub>ローカルギャラリーと設定の再利用</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="キャンバス横の画像アシスタント" width="100%"></a><br><sub>キャンバス横の画像アシスタント</sub></td>
  </tr>
</table>

[ローカルギャラリーと設定の再利用](docs/guide/ja/gallery.md) · [ローカル意味検索と類似画像検索](docs/guide/ja/rag.md) · [画像アシスタント NAI Agent](docs/guide/ja/nai-agent.md)

## その他の機能

3.0 では Markdown 原稿の編集、個人用本棚、EPUB 出力にも対応。自作の立ち絵と背景でセーブ可能な分岐物語も作れます。

[執筆と本棚](docs/guide/ja/writing.md) · [ゲームライブラリと制作](docs/guide/ja/games.md)

<a id="guide"></a>

## チュートリアル一覧

**[すべてのガイドと読む順番](docs/guide/ja/README.md)**

| 機能 | ガイド |
| --- | --- |
| **最初の1枚を作る** | [インストールと初回生成](docs/guide/ja/quick-start.md) · [生成設定と複数のキャラクター](docs/guide/ja/generation.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md) |
| **プロンプトと画風** | [入力補完とタグ百科](docs/guide/ja/tags-wiki.md) · [プロンプト翻訳](docs/guide/ja/translation.md) · [プロンプトブロック](docs/guide/ja/blocks.md) · [法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md) · [画風探索と選抜](docs/guide/ja/style-explore.md) |
| **参照・修正・作品管理** | [画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) · [インペイント・ディレクターツール・拡大](docs/guide/ja/image-tools.md) · [ローカルギャラリーと設定の再利用](docs/guide/ja/gallery.md) · [ローカル意味検索と類似画像検索](docs/guide/ja/rag.md) |
| **アシスタントと追加機能** | [画像アシスタント NAI Agent](docs/guide/ja/nai-agent.md) · [執筆と本棚](docs/guide/ja/writing.md) · [ゲームライブラリと制作](docs/guide/ja/games.md) |
| **更新とサポート** | [料金・バックアップ・トラブル対処](docs/guide/ja/faq.md) |

<a id="install"></a>

## ダウンロードと更新

**[リリースを入手](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[料金・バックアップ・トラブル対処](docs/guide/ja/faq.md)

| 環境 | ファイル名の末尾 | 使い方 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推奨。現在のユーザー用にインストールします。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 専用フォルダーに展開し、`nai_launcher.exe` を起動します。 |
| macOS 13.5 以降、Apple シリコン・Intel | `_macOS_3.0.0_Portable.zip` | アプリケーションへ移動。更新時は終了して Finder で置き換えます。 |

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

Git LFS と Flutter 3.47.7 を使用します。Windows では Visual Studio 2022 の C++ デスクトップ開発と NuGet も必要です。[開発ガイド](DEVELOPMENT.md)

## 謝辞とライセンス

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）から独立して開発しているフォークです。macOS 対応、画像生成、ギャラリーの改善とテストに貢献された [Miint-Sunny](https://github.com/Miint-Sunny) 氏に感謝します。問題は[このリポジトリ](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)へお寄せください。

画風の選抜は [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）の考え方を参考に Dart で独自に実装しました。図鑑を整備された QuickTagCloud コミュニティに感謝します。アシスタントには [Pi](https://github.com/earendil-works/pi)（MIT）を使用しています。[MIT ライセンス](LICENSE) · [同梱データ、フォント、部品のライセンス](THIRD_PARTY_NOTICES.md)
