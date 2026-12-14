<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.en-US.md">English</a> ·
  <strong>日本語</strong> ·
  <a href="README.ko.md">한국어</a>
</p>

<h3 align="center">一枚の絵から、一冊の本へ。物語を遊べる冒険に</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89&color=2f80ed" alt="ダウンロード"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E8%A1%A8%E7%A4%BA%E8%A8%80%E8%AA%9E-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="5 つの表示言語">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/readme/en/hero.webp" alt="W.O.F NAI Studio の画像生成ページ" width="100%">
</p>

W.O.F NAI Studio は Windows と macOS に対応した非公式の NovelAI デスクトップクライアントです。よく使うプロンプトをブロックに保存し、無限キャンバスで試した絵をゲームに使えます。ローカルの Markdown フォルダーを開いて原稿を推敲し、本棚に並べることもできます。

> 非公式プロジェクトであり、NovelAI とは関係ありません。ご自身の NovelAI アカウントを使用し、[NovelAI 利用規約](https://novelai.net/terms)を遵守してください。

## ダウンロード

[Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) からお使いの環境に合った最新版をダウンロードします：

| ファイル | 向いている方 |
| --- | --- |
| `WOF_NAI_Studio_Windows_<version>_Setup.exe` | **ほとんどの Windows ユーザーにおすすめ。** 管理者権限不要でユーザーフォルダにインストールされ、スタートメニューとデスクトップのショートカットを作成します。 |
| `WOF_NAI_Studio_Windows_<version>_Portable.zip` | 任意のフォルダや USB メモリで持ち運びたい場合。展開して `nai_launcher.exe` を実行します。 |
| `WOF_NAI_Studio_macOS_<version>_Portable.zip` | macOS 13.5 以降の Apple シリコン / Intel Mac 対応ユニバーサル版。 |

Windows の両版はアプリ内更新に対応します。macOS ではデータを Application Support に保存し、更新時に Finder でアプリを置き換えます。 更新前に Windows の実行ファイルと同じ場所にある次のフォルダーと、外部の原稿をバックアップしてください。 `user-data/` · `agent-data/` · `text-agent-data/` · `writing-studio-data/`

> **未署名ビルドについて**：Windows 版・macOS 版ともに正式なコード署名／Apple 公証は未取得です。Windows の初回起動で警告が出た場合は「詳細情報 → 実行」を選んでください。macOS はアプリを右クリックして「開く」（または「システム設定 → プライバシーとセキュリティ」から許可）で起動します。各リリースに SHA-256 チェックサムを添付しています。
>
> **Windows ポータブル版 2.2.3 以前からの初回アップグレード**：アプリを完全終了し、`user-data/` と `agent-data/` · `text-agent-data/` · `writing-studio-data/` を残したまま新版を上書き展開してください。2.2.4 以降はアプリ内更新がそのまま使えます。

## 3.0 リリース候補版

ここでは 3.0 の機能を紹介します。上のダウンロードリンクは最新の正式版を開きます。 [3.0 の変更点](CHANGELOG.md#300-rc1---2026-12-14)

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="執筆工房" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="自分の本棚" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>執筆工房</b><br>フォルダー全体でも一冊単位でも作業できます。執筆と資料調査を分担し、章ごとに修正を確認して TXT や EPUB に書き出せます。</td>
    <td valign="top"><b>自分の本棚</b><br>表紙と用紙を選び、しおりや読んでいた位置を本ごとに保存できます。</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="ゲーム工房" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="アドベンチャー" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>ゲーム工房</b><br>標準 RP ですぐに始めるか、場面やルール、画面を設計します。必要なイラストはキャンバスやギャラリーから選べます。</td>
    <td valign="top"><b>アドベンチャー</b><br>セーブした場面から再開したり、別の分岐を試したりできます。事前に分岐を書いた作品はオフラインでも遊べます。</td>
  </tr>
</table>

<sub>3.0 の画面はサンプルデータを使った中国語表示です。画像作業画面の一部は以前のバージョンです。</sub>

内蔵の Pi 1.9.0 を使うほか、画像・執筆・ゲームの各画面で外部 Agent への引き継ぎ手順をコピーできます。Krita との接続は個別に設定できます。

## 画像生成の 3 ステップ

1. **ログイン**：NovelAI API Token（推奨）、アカウント情報、または互換サードパーティ API でログイン。ゲストモードでローカル機能を先に試すこともできます。
2. **生成**：左側にプロンプトを書いて `Ctrl+Enter`。結果は中央の無限キャンバスにバッチ単位で並びます。左右の境界を端へドラッグするとフロストドックに折りたたまれ、キャンバスを広く使えます。
3. **蓄積**：定番の絵師ストリングや品質タグをブロック保存し、法典図鑑からも手軽に配合。生成画像は自動でローカルギャラリーに保存され、ワンクリックで設定を再利用できます。

詳しい手順は [クイックスタート](docs/guide/ja/quick-start.md) を参照してください。

## できること

### 無限キャンバス・フロストドック・19 種のビジュアル背景

<img src="docs/images/readme/en/channel-themes.webp" alt="19 種のキャンバス背景テーマ一覧" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="左右折りたたみとフロスト浮島ドック"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="キャンバス表示設定"></td>
  </tr>
  <tr>
    <td>
      <b>折りたたみフロストドック</b>：左右パネルを端へドラッグして折りたたむと、半透明のフロスト島が表示されます。左島ではモデル切替・シード固定・生成、右島では枚数確認と直近 4 枚のサムネイル閲覧が可能です。
    </td>
    <td>
      <b>19 種の動的背景</b>：14 種の GPU リアルタイム世界と 5 種の記号アートテーマを収録。起動時ランダム、サイドバー透過調整、タイムスタンプ表示に対応し、生成中も滑らかに動き続けます。
    </td>
  </tr>
</table>

生成結果は無限キャンバス上に整理されます（ホイールで移動、`Ctrl+ホイール` で拡大縮小、WASD 移動、Space 長押しでインペイント元画像と比較）。→ [キャンバスガイド](docs/guide/ja/canvas.md)

### ブロック：一度作って何度でも再利用

<img src="docs/images/readme/en/blocks-library.webp" alt="ブロックライブラリ" width="100%">

絵師プール、品質タグ、ネガティブ、衣装リストなどを「ブロック」として保存し、クリックやドラッグで挿入できます。**ネガティブ・生成パラメータ・複数枚の切り抜き／並び替え可能なプレビュー画像**もまとめて「画風ブロック」化でき、画像をドラッグするだけで新規作成やプレビュー追加が可能。3 つのモードを備えています：

- **固定**：毎回そのまま挿入。品質タグやネガティブに最適。
- **順番**：生成ごとに次の項目へ進む。衣装テストや複数シーンの物語展開に便利。
- **ランダム**：抽出数・出現確率・ウェイト分布を指定して抽選。当たりが出たら**ロック**して他だけ再抽選できます。

長文プロンプトを部分編集・比較・保存できる**一時ブロック**や意味検索にも対応。→ [ブロックガイド](docs/guide/ja/blocks.md)

### 画風の遺伝：直接選抜と遺伝子コントロール

<img src="docs/images/readme/en/explore-evolution.webp" alt="画風探索と直接選抜" width="100%">

相性のよい絵師の組み合わせを探したいときに、ランダム絵師プールから候補を引いて好みの作品から進化ラインを作成できます：

- **直接選抜**：気に入った子世代にチェックを入れ、現世代の親を残したりカスタムテキスト親を追加して次世代を構築。遺伝子を確認してから生成を開始できます。
- **遺伝子パネルと 3 戦略**：各絵師の出現頻度を見ながら**固定**や**除外**を指定し、**発散／バランス／収束**で交差・変異・注入の強さを制御します。
- **世代をまたぐ調整**：過去世代を展開して固定／除外を変更したり追加抽選でき、過去世代の候補を次世代に混ぜることも可能。完成した画風ストリングはワンクリックでブロック保存できます。

→ [画風遺伝ガイド](docs/guide/ja/style-explore.md)

### ネイティブ法典図鑑：絵師検索・V5 再現度・Tag 配合

<img src="docs/images/readme/en/online-codex.webp" alt="オンラインギャラリー・法典図鑑" width="100%">

オンラインギャラリーにネイティブ統合された**法典図鑑**から、15 冊のコミュニティ法典（単体絵師、画風ストリング集、光影・構図集など）を閲覧できます：

- **単体絵師インスペクタ**：画風解説、作品数、常用ウェイト中央値、**V5 再現度評価**、モデル別サンプル比較、収録ストリング逆引き、最大 20 名の類似絵師を確認。
- **Tag リレードック**：選んだ絵師やタグを下部ドックに集め、ウェイト調整・並び替え・重複除去・NAI／SD 記法切替を行い、ワンクリックで生成ページへ**置換または追記**、あるいはブロック保存できます。

→ [ギャラリー＆法典ガイド](docs/guide/ja/gallery.md)

### 軽量翻訳・タグ拡張・タグ百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="プロンプト対訳表示"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ拡張"></td>
  </tr>
  <tr>
    <td>
      <b>軽量翻訳＆翻訳ブロック</b>：原文のすぐ下に項目ごとの対訳を表示（V5 XML セクション・散文・任意の自動追従翻訳に対応）しつつ原文を直接編集可能。従来の中クリック切替ブロックも利用できます。生成は常に原文を使い、ローカル辞書・Wiki の用語集で誤訳を防ぎます。→ <a href="docs/guide/ja/translation.md">ガイド</a>
    </td>
    <td>
      <b>スマート補完＆タグ拡張</b>：短い要約サイドバーとローカルスペル修正付きの入力補完を提供。<code>Ctrl+クリック</code>（Mac は <code>⌘</code>）でローカル検索、<code>Ctrl+ドラッグ</code>で共起タグ確認、挿絵付きミニ百科もその場で参照できます。→ <a href="docs/guide/ja/tags-wiki.md">ガイド</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="タグ百科" width="100%">

**タグ百科**はオフライン Danbooru Wiki を同梱し、意味・共起タグ・カテゴリ階層・オンデマンド参考画像を確認してワンクリックでブロック追加できます。英語・日本語・韓国語 UI では各言語キャッシュや英語原版要約を自然に表示します。

### ローカル意味検索（RAG）：意味から探す

<img src="docs/images/readme/en/settings-rag.webp" alt="意味検索設定" width="100%">

任意導入コンポーネント。**EmbeddingGemma 2 のワンクリック導入**（進捗・検証・レジューム対応）を備え、有効化するとタグ推薦・タグ百科・ブロック庫・ローカルギャラリーがすべて意味検索に対応します。「雨のネオン街」のような自然な表現や類似画像検索に加え、**索引構築後は NAI Agent や外部 Agent でも `studio_search` ツールが有効化**され、類似作品からの設定再利用やニッチタグ発掘までローカル完結で行えます。→ [意味検索ガイド](docs/guide/ja/rag.md)

### NAI Agent：細かな作業を AI アシスタントへ

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/en/gen-agent.webp" alt="生成ページ内の NAI Agent"></td>
    <td width="38%"><img src="docs/images/readme/en/agent-approval.webp" alt="Agent 操作確認カード"></td>
  </tr>
</table>

**Pi 1.9.0** を内蔵した AI アシスタントを生成ページや画風探索の右側にドッキングできます。ご自身で設定した LLM サービスを使い、プロンプト改稿、一時ブロック分割、タグ／百科／オンラインギャラリー調査、ブロック・ギャラリーの一括整理、参照設定、生成準備をチャットで行えます：

- **可視化＆元に戻せる操作**：変更は差分カード・パラメータカード・キャラ位置ミニマップ・ギャラリー一括カードで表示され、個別または一括で取り消せます。
- **厳格な確認境界**：権限は読み取り専用／確認／自動／フルの 4 段階。**Agent による生成・クラウド画像ツールは 0 コストやフル権限を含め毎回価格カードでの手動確認が必須**です。
- **プロンプトセットカード**：複数幕のストーリーや衣装案を一括作成し、各幕のプロンプト・キャラ位置・生成パラメータを個別編集。カードの「生成」ボタンから 1 枚ずつ直接確認して生成できます。
- **拡張性と長文セッション高速化**：Skill、MCP サーバー、CodeMode、長会話のオンデマンド読み込みに対応。

→ [NAI Agent ガイド](docs/guide/ja/nai-agent.md)

### ローカルギャラリーとオンラインギャラリー

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="ローカルギャラリー"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="オンラインギャラリー"></td>
  </tr>
</table>

- **ローカルギャラリー**：閲覧ソースと保存先フォルダを分離管理し、移動した画像のカテゴリ・お気に入りを自動引き継ぎ。ジャスティファイ／グリッド／メイソンリー表示、日付スクラバー、プロンプト全文＆意味検索、ネスト可能なコレクション、スライドショー、2 枚比較、ゴミ箱復元、ワンクリック設定再利用に対応。
- **オンラインギャラリー**：ネイティブ**法典図鑑**に加え、**AI TAG・Danbooru・Safebooru・Gelbooru** に対応。複数画像作品のページ別メタデータ読み取り、ランキング、お気に入り作者、ブラックリスト、生成ページ送信を備えます。

→ [ギャラリーガイド](docs/guide/ja/gallery.md)

### 参照画像・ディレクターツール・インペイント・拡大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="インペイントエディタ"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="アップスケール"></td>
  </tr>
</table>

- **Vibe 転送＆V5 精密参照**：専用ライブラリで Vibe と精密参照を一元管理。V5 専用の**衣装**参照、「衣装も同時に参照」、強度 0–5.0、最大 16 枚同時参照、V4.5／V5 独立キャッシュに完全対応。
- **ディレクターツール**：背景除去、線画抽出、クリーンアップ、スケッチ化、着彩、表情修正、ローカルのピクセル整列。
- **インペイントエディタ**：ブラシ、スマート自動選択、選択範囲、クローンスタンプ、レイヤー完備のフルスクリーン編集からそのまま「適用して生成」。
- **クラウド＆ローカル拡大**：NovelAI クラウド 2× 拡大（3MP 上限を正確表示）、または Anlas 消費なしのローカル GPU 拡大（**Real-ESRGAN / NVIDIA RTX Video / SeedVR2**）。

→ [画像ツールガイド](docs/guide/ja/image-tools.md)

### その他の機能

- **全 NovelAI モデル対応**：V1〜V4.5、V5（Full / Curated）、マルチキャラ＆座標指定、透過背景、リアルタイム Anlas 見積もり、高コスト警告、互換サードパーティ API 検出。
- **独立リソース小窓**：ローカルギャラリー・ブロック・Vibe・精密参照を別窓で最前面固定、ワンクリック復帰、ドラッグ＆ドロップ対応。
- **統計**：制作カレンダー、モデル別出力、絵師集計、Anlas 消費グラフから当日の作品へジャンプ。
- **ローカルブリッジ＆外部 Agent**：`studio-bridge`・外部 MCP・Krita 連携を同梱し、下書き読み書きやツール／Skill 呼び出しに対応（生成実行は Studio 本体で行います）。
- **デスクトップ快適機能**：80%–150% 統一 UI スケーリング、Windows 自動起動・旧フォルダ移行、`F1` ショートカット編集、5 言語 UI、ライト／ダークテーマ。

## プライバシーとネットワーク

- アカウント Token・パスワード・各社 LLM API キーは OS の安全なストレージに保存され、ローカルのみで使用されます。
- 通信が発生するのは NovelAI（または設定した互換 API）へのアクセス、自身で設定した翻訳／Agent モデル、オンラインギャラリー／法典図鑑の閲覧、更新確認、および手動で開始した任意コンポーネントのダウンロード時のみです。
- 意味検索・ローカル拡大・ギャラリー整理はすべてローカル完結です。
- 自動翻訳は初期値オフ。任意の Danbooru オンライン関連タグ検索は該当タグのみ送信し、プロンプト全文は送信しません。

詳しくは [よくある質問](docs/guide/ja/faq.md) をご覧ください。

## ガイド一覧

| ガイド | 内容 |
| --- | --- |
| [クイックスタート](docs/guide/ja/quick-start.md) | 導入、ログイン、初回生成、フロストドック、データ保存先 |
| [ブロック](docs/guide/ja/blocks.md) | 一時ブロック、固定／順番／ランダム、ロック、画風ブロック、複数プレビュー |
| [画風の遺伝](docs/guide/ja/style-explore.md) | 候補抽選、直接選抜、遺伝子固定／除外、過去世代追加抽選、ブロック保存 |
| [プロンプト翻訳](docs/guide/ja/translation.md) | 軽量翻訳、自動追従、翻訳ブロック、用語集による誤訳防止 |
| [タグ拡張とタグ百科](docs/guide/ja/tags-wiki.md) | 補完、Ctrl タグ拡張、挿絵付きミニ百科、オフライン百科 |
| [ローカル意味検索](docs/guide/ja/rag.md) | EmbeddingGemma 2 ワンクリック導入、索引構築、類似画像検索 |
| [NAI Agent](docs/guide/ja/nai-agent.md) | モデル設定、権限と価格確認カード、プロンプトセット、Skill・MCP |
| [無限キャンバスと背景](docs/guide/ja/canvas.md) | 無限キャンバス、フロストドック、14 リアルタイム世界＆5 記号アート |
| [ギャラリーと法典図鑑](docs/guide/ja/gallery.md) | ローカルギャラリー整理、法典図鑑＆Tag リレー、オンラインギャラリー |
| [画像ツール](docs/guide/ja/image-tools.md) | Vibe・V5 精密参照、ディレクターツール、インペイント、拡大 |
| [よくある質問](docs/guide/ja/faq.md) | 未署名起動、バックアップ・移行、Anlas 計算、プライバシー |

<details>
<summary><b>ソースからビルド</b></summary>

Windows は Windows 10/11 x64、Flutter 3.47.7（`tool/flutter-sdk.json` 参照）、Visual Studio 2022「C++ によるデスクトップ開発」、Git LFS、NuGet CLI が必要です。macOS ユニバーサル版のビルド手順は [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包) を参照してください。

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

パッケージ化は Windows が `scripts/package_windows_release.ps1`、macOS が `scripts/build_macos.sh --release` および `scripts/package_macos_release.sh` です。開発規約は [DEVELOPMENT.md](DEVELOPMENT.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) を参照してください。

</details>

## 謝辞とライセンス

- 本プロジェクトは [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）からフォークしています。原作者のオープンソース活動に感謝します。本フォークは上流とは独立しており、不具合報告はこのリポジトリの Issues へお願いします。
- macOS 対応・ギャラリー・生成改善などの PR と検証を提供してくださった [Miint-Sunny](https://github.com/Miint-Sunny) 氏に感謝します。
- 画風遺伝のアルゴリズム着想は [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）を参考にした独自の Dart 実装であり、ソースコードは複製していません。
- ネイティブ法典図鑑はコミュニティ管理の QuickTagCloud 法典データを利用しています。すべての整備者に感謝します。
- NAI Agent は [Pi](https://github.com/earendil-works/pi)（MIT）を基盤としています。
- 本プロジェクトは [MIT License](LICENSE) で公開されています。同梱データ・フォント・コンポーネントのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) をご確認ください。

この README の画面画像は、隔離されたサンプルデータを用いて本番 UI ウィジェットから描画したものです（内蔵の静的背景サムネイル合成を含む）。プロンプト例や絵師名はすべて架空です。
