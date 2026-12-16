<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 画像生成ランチャー</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 をダウンロード</b></a>　·　<a href="docs/guide/ja/README.md"><b>チュートリアル一覧</b></a>　·　<a href="docs/guide/ja/quick-start.md"><b>初めての生成</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>変更履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

**W.O.F NAI Studio** は Windows と macOS 向けの非公式 NovelAI 画像生成アプリです。プロンプトの作成から画風探し、画像の比較、細部の修正まで一つの画面で進められます。気に入ったキャラクターや画風は次の一枚にも使えます。

画像生成にはご自身の NovelAI アカウントまたは互換サービスが必要です。生成前に消費量の目安を確認できます。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="画像生成と無限キャンバス" width="100%">
</picture>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

<a id="ideas"></a>

<a id="images"></a>

## 一人のキャラから連作へ

**場面を描く**　数文字で[タグや作例](docs/guide/ja/tags-wiki.md)を探せて、長いプロンプトにも[対訳](docs/guide/ja/translation.md)を表示できます。雨のバス停なら[人物ごとに外見、動作、位置を指定](docs/guide/ja/generation.md)して、左で傘を差す人と右から駆け込む人を描けます。

<a id="mixes"></a>

**[プロンプトブロック](docs/guide/ja/blocks.md)**　キャラクター、服装、しぐさ、風景、さらには画風まで、別々のブロックに保存できます。お気に入りはそのままに、ほかの要素を順番に替えたり、運に任せたりできます。

- **一人に何着も、同じ一着を何人にも。** 同じ子にスタジャン、ドレス、大きなレインコートを着せれば衣装集に。逆に、うちの子たち全員におそろいのエプロンを着せて並べると、喫茶店の壁に飾るスタッフ紹介写真のようです。
- **旅の写真に、ときどき飛び入り。** 朝は花市場、昼は海辺、夜は電車。行き先は決まっていても天気はランダムで、たまに茶トラの猫が写り込みます。もしその猫が彼女について終電に乗り込んだら、続きが気になりませんか。
- **物語の始まりをくじ引きで。** 職業、場所、行動を一つずつ引いたら「騎士」「深夜のコンビニ」「おでんを選ぶ」。鉄のこてをはめたままトングで大根をつかもうとする姿が目に浮かびます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ検索と関連語・作例" width="100%"></a><br><sub>タグ検索と関連語・作例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a><br><sub>作例付きブロック一覧</sub></td>
  </tr>
</table>

<a id="styles"></a>

## 画風探索で、絵を見ながら好みを探す

この作家の線と、あの作家の色づかいが好き。そんなときは[法典図鑑](docs/guide/ja/codex.md)で作例を見ながら、二人のタグを組み合わせてそれぞれの強さを変えられます。作家名を覚えていなくても、[画風探索](docs/guide/ja/style-explore.md)で好きな絵を何枚か選ぶと、Studio がその絵に使われた作家タグを新しく組み合わせてくれます。

- **同じ海辺の絵が、こんなに変わる。** 浜辺に座る女の子。淡い水彩なら旅の日記の一ページ、太い線と鮮やかな色なら夏の炭酸飲料の広告。深い青と紫を塗り重ねると、今度はアルバムのジャケットのようです。
- **やっぱり最初の一枚も捨てがたい。** 最初の絵は毛先に透ける光がきれいで、何度か選んだ先の絵は夕焼けが魅力的。そんな二枚を一緒に選び直して、作家タグを組み替えられます。お気に入りの一人だけ残して、組む相手を替えていく楽しみもあります。
- **自分だけの画風見本帳。** 「何を描いても昔の映画みたい」「もふもふの動物ならこれ」。お気に入りの組み合わせはプレビュー付きのブロックに。新しいキャラができたら、見本をめくって似合う画風を探せます。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄緑の遺跡と小さな人" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="紺の水辺と白い服" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="ピンクと大胆な遠近" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio 収録の画風サンプル</sub></p>

<a id="archive"></a>

<a id="editing"></a>

## 絵を選び、手直しして、続きを描く

**並べて選ぶ**　[無限キャンバス](docs/guide/ja/canvas.md)にお気に入りを固定して新しい絵を横に並べます。引いて全体の配色を、寄って目元や髪の細部を比べられます。

**好きな部分を残す**　[参照画像](docs/guide/ja/references.md)でキャラの顔立ちを保ったり、手だけを描き直したりできます。縦絵の[左右を描き足して壁紙にしたり、背景を抜いて立ち絵にしたり](docs/guide/ja/image-tools.md)もできます。

**前の絵を探す**　ギャラリーの索引を作れば、「夜に明かりのついたコンビニ」という言葉やチャットの縮小画像から[似た絵を検索](docs/guide/ja/rag.md)できます。元の絵にプロンプトや設定が残っていれば[生成画面に呼び戻せます](docs/guide/ja/gallery.md)。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="部分修正エディター" width="100%"></a><br><sub>部分修正エディター</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="拡大画面の設定と再利用ボタン" width="100%"></a><br><sub>拡大画面の設定と再利用ボタン</sub></td>
  </tr>
</table>

<a id="assistant"></a>

<a id="stories"></a>

## 絵の中の人物から物語を作る

**間の一枚を考える**　駅に駆け込む女の子と、終電に乗った姿。どれほど急いでいたかを伝える一枚を [NAI Agent](docs/guide/ja/nai-agent.md) に相談し、プロンプトにできます。ベンチに忘れた傘から、まだ水が滴っている。そんな一枚でも伝わります。

**小説やゲームにする**　傘を拾ったのは誰でしょう。[創作工房](docs/guide/ja/writing.md)で続きを書いて自分の本棚で読めます。駅の背景と立ち絵を[ゲーム工房](docs/guide/ja/games.md)に入れ、会話と音を添えれば、持ち主を探すか、駅員に傘を預けるかをプレイヤーに選んでもらえます。

<sub>AI アシスタントには別途モデルサービスの設定が必要で、料金は利用先によります。</sub>

<a id="desktop"></a>

<a id="guide"></a>

<a id="install"></a>

## ダウンロードと利用方法

**[リリースを入手](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[料金・バックアップ・トラブル対処](docs/guide/ja/faq.md)　·　[ソースからビルド](DEVELOPMENT.md)

Windows 10 / 11 x64 はインストール版とポータブル版、macOS 13.5 以降は Apple シリコンと Intel に対応します。Mac 版は Apple の公証を受けていません。初回起動前に配布元とチェックサムを確認してください。

## 謝辞とライセンス

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）から独立して開発しているフォークです。macOS 対応、画像生成、ギャラリーの改善とテストに貢献された [Miint-Sunny](https://github.com/Miint-Sunny) 氏に感謝します。問題は[このリポジトリ](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)へお寄せください。

画風の選抜は [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）の考え方を参考に Dart で独自に実装しました。図鑑を整備された QuickTagCloud コミュニティに感謝します。アシスタントには [Pi](https://github.com/earendil-works/pi)（MIT）を使用しています。[MIT ライセンス](LICENSE) · [同梱データ、フォント、部品のライセンス](THIRD_PARTY_NOTICES.md)
