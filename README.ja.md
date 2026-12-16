<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="240">
</p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a></p>

<h3 align="center">好きな画風を残して、物語にもう一つの結末を</h3>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 をダウンロード</b></a>　·　<a href="docs/guide/ja/quick-start.md"><b>はじめに</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>変更履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-2366a8?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-333333?style=flat-square" alt="macOS Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-397464?style=flat-square" alt="MIT"></a>
</p>

**W.O.F NAI Studio** は Windows と macOS で使える非公式の NovelAI デスクトップクライアントです。キャンバスで画風を比べ、ローカルの画像を整理し、Markdown の原稿を推敲できます。描いた背景や立ち絵をゲーム工房に持ち込めば、読者の選択で物語が分かれる作品も作れます。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="無限キャンバスにキャラクターの設定画や光の違う絵を並べて比較" width="100%">
</picture>

## 手元にあるものから始めよう

| 手元にあるもの | 開く場所 | 最初に試すこと |
| --- | --- | --- |
| お気に入りの一枚 | ローカルギャラリー | 生成情報のある原画で「パラメーターを再利用」を選び、天気だけを変える。 |
| 好きな作家のタグ | 画風探索 | 人物・構図・シードを固定して、タグの組み合わせを比べる。 |
| 書きかけの原稿 | 物語工房 | フォルダーを開き、気になる段落を選んで推敲を頼む。 |
| 冒頭の一行 | ゲームライブラリ → 標準 RP | 一度先へ進んでから、同じ場面で別の返事をしてみる。 |

[インストール](#install) · [画像](#images) · [執筆](#books) · [ゲーム](#games) · [エージェント](#agents) · [ガイド](#guide)

<a id="images"></a>

## 人物を変えても、昨日の光を残せる？

あの夕日の色は参照画像のおかげか、それとも最後に変えたタグの重みか。気に入った一枚と一緒に、次も使いたいプロンプトや設定を残せます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="プレビュー付きのプロンプトブロック" width="100%"></a><br><sub>プレビュー付きのプロンプトブロック</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="画風の候補と作家タグの重み" width="100%"></a><br><sub>画風の候補と作家タグの重み</sub></td>
  </tr>
</table>

1. **プロンプトを分ける。** 人物、光、衣装を個別のブロックに保存。気に入った組み合わせを固定し、衣装は順番に、作家タグはランダムに試せます。ネガティブプロンプト、設定、複数の作例も保存できます。
2. **画風を絞る。** コミュニティの図鑑で作家を探し、タグの順序と重みを調整します。候補から親を選び、特定の作家を固定したり除外したりできます。以前の世代の絵も再び候補に加えられます。
3. **並べて仕上げる。** 左右のパネルを畳み、拡大して比較。Vibe Transfer、精密参照、部分修正、アップスケールが使えます。生成前に V5 のバッテリーと消費見込みを確認できます。実際の消費量はサービス側の計算に従います。
4. **あとから見つける。** ギャラリーの時間軸を拡大して撮影日をたどるか、ローカルの検索インデックスを作り、言葉や似た画像から探します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="作家の図鑑とタグの編集" width="100%"></a><br><sub>作家の図鑑とタグの編集</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="元画像とプロンプト、設定の再利用" width="100%"></a><br><sub>元画像とプロンプト、設定の再利用</sub></td>
  </tr>
</table>

<a id="books"></a>

## 第七章を何度書き直しても、本棚には前の版を

物語工房で Markdown のフォルダーを開くと、複数の作品とプロット、設定資料を一緒に管理できます。執筆担当と資料担当に、こんな頼み方もできます。

> 「第七章で彼女は一度も海を見たことがないと言う。最初の三章から矛盾しそうな箇所を原文のまま挙げて。まだ本文は直さないで」

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="物語工房の作品と資料" width="100%"></a><br><sub>物語工房の作品と資料</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="表紙を付けて本棚に並べた作品" width="100%"></a><br><sub>表紙を付けて本棚に並べた作品</sub></td>
  </tr>
</table>

原文を引用して相談し、章ごとに差分を見て採否を決めます。保存前にディスク上の変更を確認します。読んでほしい版ができたら本棚を更新するか、TXT・EPUB に書き出します。しおりと読書位置は一冊ずつ記録されます。[リーダーを見る](docs/images/studio/reading-toc.png)

<a id="games"></a>

## 午前零時十二分、無線機のランプがついた

『十三階の怪談』の最初の場面。宿直室の窓を雨が伝い、机の上には当直日誌が開いています。先に日誌をめくりますか。それとも、誰かが話し始めるのを待ちますか。

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="宿直室で二つの行動を選べるテストプレイ" width="100%"></a>

**遊ぶなら**ゲームライブラリの標準 RP へ。自由に始めるほか、キャラクターカードの読み込みや複数の導入文に対応しています。進行役を NovelAI または Pi から選び、人物や世界設定を加えます。セーブにメモを残し、そこから別の世界線へ分岐できます。

**両方の道を作るなら**ゲーム工房へ。場面をつなぎ、選択肢の条件や時間の経過を決め、キャンバスやギャラリーから背景と立ち絵を選んで、廊下に雨音を加えます。テストプレイにはコピーを使用します。ライブラリを更新しても、以前のセーブは以前の版で続けられます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="場面の分岐と結末" width="100%"></a><br><sub>場面の分岐と結末</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="同じプロジェクトの美術素材を選択" width="100%"></a><br><sub>同じプロジェクトの美術素材を選択</sub></td>
  </tr>
</table>

あらかじめ作った分岐とローカルルールはオフラインでも遊べます。ゲームパッケージには制作メモ、デザイナーとの会話、個人のセーブを含めません。Windows ではスクリプトを含む[プロジェクトファイル](tool/game_workshop/README.md)も使えます。信頼できるものだけを実行してください。[世界線を見る](docs/images/studio/game-branches.png) · [別の場面を見る](docs/images/studio/game-play.png)

<a id="agents"></a>

## どこまで任せるかを選ぶ

画像アシスタントにはタグ検索やプロンプトの整理を、執筆・資料・ゲーム制作の各担当には原稿の調査や修正案、試作を頼めます。権限設定と提案内容を確認して進めてください。Pi 1.9.0 を同梱しています。

外部エージェントには設定画面から[ワークスペース全体の手順](docs/external-agent-session-2026-11-13.md)をコピーするか、個別のプロジェクトを指定します。Krita 連携は独立して切り替えられます。外部ブリッジで画像の下書きを準備した後、生成は Studio で手動で開始します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="キャンバスと画像アシスタント" width="100%"></a><br><sub>キャンバスと画像アシスタント</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="修正する範囲を指定" width="100%"></a><br><sub>修正する範囲を指定</sub></td>
  </tr>
</table>

<a id="install"></a>

## ダウンロードと更新

[GitHub Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) から選んでください。画面は簡体字中国語、繁体字中国語、英語、日本語、韓国語に対応しています。

| 環境 | ファイル名の末尾 | 使い方 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推奨。現在のユーザー用にインストールします。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 専用フォルダーに展開し、`nai_launcher.exe` を起動します。 |
| macOS 13.5 以降、Apple シリコン・Intel | `_macOS_3.0.0_Portable.zip` | アプリケーションへ移動。更新時は終了して Finder で置き換えます。 |

更新前にタスクトレイからも終了し、外部の原稿、画像と実行ファイルの隣にある `user-data/`、`agent-data/`、`text-agent-data/`、`writing-studio-data/` をバックアップしてください。Windows インストール版と 2.2.4 以降のポータブル版はアプリ内更新に対応しています。それ以前のポータブル版はデータを残して手動で上書きします。旧プレビュー版のライブラリは移行前に索引をバックアップします。[移行について](CHANGELOG.md#300---2026-12-16)

macOS のデータは Application Support に保存されます。Apple の公証は未取得です。初回起動が制限された場合、配布元と SHA-256 を確認し、「システム設定 → プライバシーとセキュリティ」をご覧ください。Windows でも発行元の警告が出る場合があります。

Studio は NovelAI とは独立したプロジェクトです。整理や読書はゲストで試せます。オンライン生成にはご自身のアカウントや互換サービスが必要で、料金が発生する場合があります。プロンプト、添付ファイル、原稿の一部が選択したサービスに送られることがあります。[NovelAI 利用規約](https://novelai.net/terms) と各社のデータ方針をご確認ください。

<a id="guide"></a>

## ガイドとビルド

[はじめに](docs/guide/ja/quick-start.md) · [ブロック](docs/guide/ja/blocks.md) · [画風探索](docs/guide/ja/style-explore.md) · [翻訳](docs/guide/ja/translation.md) · [タグ百科](docs/guide/ja/tags-wiki.md) · [ローカル検索](docs/guide/ja/rag.md) · [NAI Agent](docs/guide/ja/nai-agent.md) · [キャンバス](docs/guide/ja/canvas.md) · [ギャラリー](docs/guide/ja/gallery.md) · [画像ツール](docs/guide/ja/image-tools.md) · [FAQ](docs/guide/ja/faq.md)

Git LFS と Flutter 3.47.7 を使用します。Windows では Visual Studio 2022 の C++ デスクトップ開発と NuGet も必要です。[開発ガイド](DEVELOPMENT.md)

<sub>画像は 3.0 の Flutter 画面をデモ用データで描画したものです。作家名、プロンプト、残高、会話はサンプルです。執筆とゲームは中国語の画面です。</sub>

## 謝辞とライセンス

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）から独立して開発しているフォークです。macOS 対応、画像生成、ギャラリーの改善とテストに貢献された [Miint-Sunny](https://github.com/Miint-Sunny) 氏に感謝します。問題は[このリポジトリ](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)へお寄せください。

画風の選抜は [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）の考え方を参考に Dart で独自に実装しました。図鑑を整備された QuickTagCloud コミュニティに感謝します。アシスタントには [Pi](https://github.com/earendil-works/pi)（MIT）を使用しています。[MIT ライセンス](LICENSE) · [同梱データ、フォント、部品のライセンス](THIRD_PARTY_NOTICES.md)
