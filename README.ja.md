<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 画像生成ランチャー</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 をダウンロード</b></a>　·　<a href="docs/guide/ja/README.md"><b>チュートリアル一覧</b></a>　·　<a href="docs/guide/ja/quick-start.md"><b>初めての生成</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>変更履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

**W.O.F NAI Studio** は Windows と macOS で NovelAI の画像生成を使える非公式アプリです。一言のアイデアから描いたり、以前の絵で気に入った画風を使い、同じキャラクターに別の服を着せて新しい場所で描いたりできます。

画像生成にはご自身の NovelAI アカウントまたは互換サービスが必要です。ログイン前でも手元の画像整理、タグの検索、よく使うプロンプトの保存ができます。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="画像生成と無限キャンバス" width="100%">
</picture>

<p align="center"><sub>左でモデル・プロンプト・人物を設定し、中央で画像を比較。右から履歴を開けます。</sub></p>

<a id="ideas"></a>

## Studio で何が描ける？

| やりたいこと | こんな使い方ができます |
| --- | --- |
| **[思い描いた場面を描く](#images)** | 雨の夜にバスを待つ二人。片方に赤いコート、もう片方に青い傘を持たせ、立ち位置や動きを別々に指定できます。 |
| **[好きな画風を探す](#styles)** | 同じキャラクターを軽やかな漫画の線、柔らかな水彩、重厚な厚塗りで描き比べられます。 |
| **[同じキャラでシリーズを作る](#mixes)** | 外見を保存し、普段着、正装、レインコートを順に着せて衣装一覧を作れます。 |
| **[気に入った絵を仕上げる](#editing)** | 手だけを直したり、縦絵の左右を描き足して壁紙にしたり、背景を抜いて立ち絵を作ったりできます。 |
| **[前の絵の続きを描く](#archive)** | 「夜に明かりのついたコンビニ」といった記憶で絵を探し、原画に生成情報が残っていれば設定を呼び戻せます。 |
| **[次の一枚を相談する](#assistant)** | 2枚を助手に見せ、その間に何があったかを相談すると、次に描ける場面の候補が届きます。 |
| **[絵から物語を作る](#stories)** | キャラクターの小説を書いたり、手持ちの背景と立ち絵で友だちが結末を選べるゲームを作ったりできます。 |

<a id="images"></a>

## 思い描いた場面を描く

描きたい場面を言葉で入力します。雨上がりの路面に街灯を映したければ、反射に関する英語タグと意味、作例を検索。長いプロンプトにも対訳を表示できるので、夜を早朝に変えたいときも直す語が見つかります。

二人の絵なら駅と天気は共通にして、顔や服、動作、位置を別々に設定。左に赤いコートの人、右に青い傘の人を置いて、片方を振り向かせるだけで再会の場面にもなります。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ検索と関連語・作例" width="100%"></a><br><sub>タグ検索と関連語・作例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="プロンプト翻訳" width="100%"></a><br><sub>プロンプト翻訳</sub></td>
  </tr>
</table>

<details>
<summary>タグ検索と翻訳、二人の色が混ざるとき</summary>

### 「湿った空気」を絵の中のものに置き換える

「雨上がり、ホームの明かりが足元まで届く」。水たまりの反射、霧ににじむ光、レンズの雨粒でぼける遠くのヘッドライト。3通りに分けてみると、比べたいものがはっきりします。

~~~text
rain, puddle, reflection, wet pavement
mist, backlighting, light rays
water droplets, out of focus, bokeh
~~~

Ctrl（Mac では ⌘）を押しながらクリックして別名と意味を確認。範囲を選べば一緒に使われるタグが分かります。ミニ百科の用例と反例で、レンズの雨粒か髪の水滴かを見分けます。関連語を Shift クリックして集め、索引を作れば説明文でも検索できます。

**晴れた絵にも入れてみます。** 雨を外して反射を残すと、引き潮の砂浜や打ち水の道が出ることがあります。夜を外して逆光と霧を残すと朝の駅になるかもしれません。作ったブロックは夏のプールにも使えます。

### 2人の服の色が混じったら

右の人物を一度オフにします。左の人物がまだ青い傘を持つなら、共通欄や固定ブロックを見ます。2人にした時だけ混じるなら位置を離し、色と物を同じ人物欄にまとめます。物にも位置を付けられます。左に光る自販機、右に電車を待つ人、という配置も試せます。

長い文章は英語の下に訳を置き、変更した部分だけ更新できます。V5 の長文や区切りのある入力も原文を見ながら確認できます。言い換えは翻訳ブロックで英語に戻してから採用します。

</details>

[生成設定と複数のキャラクター](docs/guide/ja/generation.md) · [入力補完とタグ百科](docs/guide/ja/tags-wiki.md) · [プロンプト翻訳](docs/guide/ja/translation.md)

<a id="styles"></a>

## 好きな画風を探す

「法典図鑑」で作家ごとの作例を見られます。ある人の線と別の人の色が好きなら、二人の作家タグを一つのプロンプトに入れて、どんな絵になるか試せます。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄緑の遺跡と小さな人" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="紺の水辺と白い服" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="ピンクと大胆な遠近" width="100%"></a></td>
  </tr>
</table>

<sub>上の3枚は同梱の画風サンプルです。クリックで拡大できます。</sub>

作家名に詳しくなくても「画風探索」で好きな絵を選ぶと、使われたタグから次の組み合わせを探せます。気に入った画風は作例、プロンプト、設定と一緒に保存。次に別のキャラを描くときは絵を見ながら選べます。

<details>
<summary>作家を探して画風を組み合わせ、保存する</summary>

**作家20人から3人を選ぶだけで、順番を区別しなくても1,140通り。** 順序や重み、年代、画材、光の指定もあります。全部描くのは大変です。気に入った偶然の1枚を手掛かりに、いくつかの方法で候補を絞れます。

### 作例1枚から意外な組み合わせを探す

鉛筆のようなラフな線と、すっきりしたベタ塗りが欲しいなら、線と色を別々に探します。法典図鑑で作家別、組み合わせ、光や構図の巻をめくり、同じ作家の V4.5 と V5 の作例を比較。重みの中央値と V5 の再現評価を手掛かりに候補を絞ります。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="法典図鑑とタグ中継ドック" width="100%"></a><br><sub>法典図鑑とタグ中継ドック</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online.webp"><img src="docs/images/readme/en/online.webp" alt="オンラインの検索結果" width="100%"></a><br><sub>オンラインの検索結果</sub></td>
  </tr>
</table>

似た作家から代役を探したり、その作家を含む既存の組み合わせから相性の良い相手を見つけたりできます。候補をタグ中継ドックに集め、正負の指定、重複削除、順序、重みを編集。複数案を切り替え、NAI・SD・単語のみの形式でコピーできます。

### 組み合わせを交配し、残すものを選ぶ

作家Aが描く髪が好きなら、Aを残して他の作家をランダムに変えると、背景や色の違いを見られます。好きな絵を何枚か選び、その組み合わせから次の絵を描けます。

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="候補と系統、作家の重み" width="100%"></a>

- **発散**　交配、新しい作家、重みの変化を大きくします。まず縮小表示で色面と輪郭を見ます。手の形が気になっても、面白い画風は残しておけます。

- **均衡**　選んだ絵に共通する作家を確認します。A を固定し、別の1人を外します。急に背景が寂しくなったら、もう一度確かめる手掛かりになります。

- **収束**　作家を増減せず重みを微調整します。好きな2枚を拡大して、瞳の光、毛先、影の境界を見比べます。

**前の世代に戻るのも楽しみです。** 第4世代の人物は好みでも、第2世代の空のほうが開放的だったら、両方を選び直して別の系統を試します。モデルに渡るのは組み直したプロンプトです。どの特徴が残ったかは絵を見て確かめます。

最後にシードと人物を変え、夜景を日差しの強い通りに替えます。その1枚の魅力なら絵とシードを保存。題材を替えても面影が残るなら常用の画風にします。案ごとにデータを集めて LoRA を学習する手間をかけずに試せます。

</details>

[法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md) · [画風探索と選抜](docs/guide/ja/style-explore.md)

<a id="mixes"></a>

## 同じキャラでシリーズを作る

同じキャラを何度も描くと、髪飾りや瞳の色をつい書き忘れます。よく使う説明を「ブロック」として保存すれば、次からはワンクリックで呼び出せます。

旅の絵はがきを4枚作るなら、短い髪と赤いマフラーを残して朝の桟橋、昼の花市、夕暮れの山道、夜の宿へ。天気だけをランダムにすると、思いがけず雪が降った花市が一番のお気に入りになるかもしれません。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a><br><sub>作例付きブロック一覧</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-dock.webp"><img src="docs/images/readme/en/blocks-dock.webp" alt="ブロックサイドバー" width="100%"></a><br><sub>ブロックサイドバー</sub></td>
  </tr>
</table>

<details>
<summary>衣装と天気の切り替え、画風の保存</summary>

**同じ人物に3着を試す。** 外見は固定ブロックに入れます。レインコート、セーター、制服を順番ブロックに入れると、リクエストごとに着替えます。画風を比べるときは衣装をロックし、作家のブロックをランダムにします。

### 1人のキャラに衣装6着、天気4種類

衣装を替えるたび髪型も光も構図も変わると、設定画として比べにくくなります。次のように分けて、今回動かす部分を決めます。

- **固定**　顔、髪色、目、お守りは人物欄へ。画角、立ち方、背景色は共通欄に置きます。

- **順番**　衣装6着を1項目ずつ登録。リクエストごとに進むので、一度に4枚出せば同じ衣装で4案を比べられます。

- **ランダム**　晴れ、雨、雪、霧から1つ抽選。別に低確率の「風」を作り、なびくマフラー、浮く裾、舞う枯れ葉を入れます。

**同じブロックで2通りに描けます。** 設定画は天気を固定して衣装を1着ずつ。挿絵なら天気も抽選します。白いドレスが濃霧に溶ける感じが気に入ったら、その2つを固定してカメラだけ変えます。霧の下の靴先や、上階から見下ろす傘に寄ってみます。

全24通りなら天気を1つずつ固定して毎回衣装を一巡させます。ランダムだと重複します。まず現在のルールで4回分のテキストをプレビューできます。ここでは Anlas を使いません。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-sequential.webp"><img src="docs/images/readme/en/blocks-sequential.webp" alt="順番と次の項目" width="100%"></a><br><sub>順番と次の項目</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-rules.webp"><img src="docs/images/readme/en/blocks-rules.webp" alt="重みの分布と抽選例" width="100%"></a><br><sub>重みの分布と抽選例</sub></td>
  </tr>
</table>

### そのまま使える画風見本帳

画風ブロックには正負の語、設定、複数の作例を保存できます。昼、夜、顔のアップ、複数人の遠景をそろえ、特徴的な1枚を表紙にします。夜景を描くときは各案の黒を見比べます。暗部の細部が残るか、遠くの灯りが単色の面になるか、作例から選べます。

保存したサイズやステップも使うときは挿入後に付属設定を適用します。光の1文ならテキストで、試し書きは一時ブロックで。元の内容と比べてから別名保存できます。

</details>

[プロンプトブロック](docs/guide/ja/blocks.md)

<a id="editing"></a>

## 気に入った絵を仕上げる

表情は気に入ったのに指だけ直したい。そんなときは気になる部分を塗って、そこだけ描き直せます。縦絵の左右に窓や街並み、空を描き足してパソコンの壁紙にもできます。

ラフは構図の参考に、設定画はキャラの見た目の参考にできます。V5 なら服の画像も別に指定して、お気に入りのジャケットを自分のキャラに着せられます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="精密参照の種類と強度" width="100%"></a><br><sub>精密参照の種類と強度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="部分修正エディター" width="100%"></a><br><sub>部分修正エディター</sub></td>
  </tr>
</table>

<details>
<summary>参照選び、描き足し、背景除去、拡大</summary>

### ラフと設定画と衣装を使い分ける

俯瞰のラフ、気に入った設定画、コートの写真があれば、構図は元画像、設定画は人物参照、コートは V5 の衣装参照に割り当てます。人物側の衣装参照を切ると元のシャツの影響を抑えられます。まず小さく試して角度と大きさを確認します。

**色を別の題材に移す方法もあります。** V4・V4.5 の Vibe で雨の街を参照し、部屋の静物を描きます。グラスの縁に看板のような青い反射が残るかもしれません。街の要素が入りすぎる場合は強度や情報抽出量を下げます。

V4.5 で Vibe と精密参照は同時に有効にできません。V5 は人物・画風・両方・衣装を個別の強度で参照できます。精密参照は Turbo に影響し、部分修正では停止します。効かないときは有効な入力とモデルを確認します。

### 縦長の1枚から壁紙・アイコン・立ち絵を作る

- **壁紙**　片側に広げ、余白と継ぎ目だけをマスクします。駅の屋根や柵、電線を延ばし、アイコンの場所を残します。線が切れるならスタンプでつないでから質感を描き足します。

- **表情差分**　元絵を残し、ディレクターツールで表情を試します。眉だけならマスクを目元に絞り、元絵と切り替えて前髪や瞳の色も確認します。

- **透過立ち絵とドット絵**　背景を抜いたら市松模様で毛先を確認します。自動選択の範囲を見て、細い縁は手で修正します。拡大時にドットの大きさが揃わない絵には Pixel Snap を試せます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-director.webp"><img src="docs/images/readme/en/tools-director.webp" alt="ディレクターツール" width="100%"></a><br><sub>ディレクターツール</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-upscale.webp"><img src="docs/images/readme/en/tools-upscale.webp" alt="拡大設定" width="100%"></a><br><sub>拡大設定</sub></td>
  </tr>
</table>

布、まつ毛、文字の縁を選んで拡大結果を見ます。同梱の Real-ESRGAN に加え、対応 Windows GPU なら RTX Video や SeedVR2 も選べます。追加モデルの容量と VRAM を確認します。強いシャープ化で鉛筆の柔らかさが消えることもあるので元絵と比較します。

</details>

[画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) · [インペイント・ディレクターツール・拡大](docs/guide/ja/image-tools.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md)

<a id="archive"></a>

## 前の絵の続きを描く

以前の絵を日付、ファイル名、人物、プロンプトで検索。原画を開けば、記録されている設定を生成画面に戻せます。別のキャラを同じ画風で描くなら、作家タグだけを取り出せます。

名前を忘れても、ローカルギャラリーの索引を作れば、覚えている風景やチャットに残った縮小画像から似た絵を探せます。候補をキャンバスに並べ、拡大して目元を、縮小して全体の配色を比べられます。

<a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="ローカルギャラリーと設定の再利用" width="100%"></a>

<details>
<summary>絵で検索、並べて比較、複数画面での作業</summary>

### 生成情報が消えた絵から好みを探る

小さな人影、夕暮れ、ひとつだけ明るい窓。日付を忘れ、プロンプトに「孤独」と書いていなくても、画面の説明で検索できます。チャット用の小さな画像しか残っていなければ類似検索へ。元絵が見つかればモデル、作家、人物欄、シードを確認できます。

**隣の10枚も見てみます。** 夜の水族館、雨上がりのコンビニ、踏切を通る列車。題材は違っても、広い寒色の中に小さな暖色があるかもしれません。「遠くに誰かがいる」というコレクションを作れば、雪景色を描くときの手掛かりになります。

ローカル意味検索では EmbeddingGemma 2 を使います。タグ、百科、ブロック、画像の索引は個別です。見た目、パラメーター、両方から検索できます。類似検索で候補を絞れても、正確な設定を読むには情報の残ったファイルが必要です。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="拡大画面の設定と再利用ボタン" width="100%"></a><br><sub>拡大画面の設定と再利用ボタン</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-rag.webp"><img src="docs/images/readme/en/settings-rag.webp" alt="意味検索と索引の状態" width="100%"></a><br><sub>意味検索と索引の状態</sub></td>
  </tr>
</table>

### キャンバスで候補を一覧する

最初の1枚を固定し、バッチが並んだら Ctrl とホイールで縮小します。小さくても人物の形が読める絵を選び、100% で毛先や表情を確認。2枚なら並べて比較し、シリーズ全体の色と流れはスライドショーで見ます。

サイドバーを端に寄せると操作が小さなフローティングパネルにまとまります。ギャラリー、ブロック、Vibe、参照を独立した最前面ウィンドウにしてドラッグで交換。2画面なら資料を片方にまとめられます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/hero-collapsed.webp"><img src="docs/images/readme/en/hero-collapsed.webp" alt="サイドバーを畳んだ画面" width="100%"></a><br><sub>サイドバーを畳んだ画面</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/channel-themes.webp"><img src="docs/images/readme/en/channel-themes.webp" alt="背景テーマ" width="100%"></a><br><sub>背景テーマ</sub></td>
  </tr>
</table>

リアルタイム背景14景と文字アート5種があります。暖色の人物を海上鉄道と冬の荒野の前に置き、周囲の明るさで印象がどう変わるか見ます。仕上げは中立色でも確認。背景は表示専用です。

</details>

[ローカルギャラリーと設定の再利用](docs/guide/ja/gallery.md) · [ローカル意味検索と類似画像検索](docs/guide/ja/rag.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md)

<a id="assistant"></a>

## 次の一枚を相談する

生成画面の NAI Agent にツール対応モデルをつなぐと、タグ探しや長いプロンプトの整理、構図の相談ができます。最初と最後の絵があって、途中の場面に迷ったらこんなふうに頼めます。

> 駅に駆け込んだ女の子が次の絵では終電に乗っている。間に人物のいない絵を一枚入れて、ぎりぎり間に合ったと伝えたい。案を三つ出して。

改札に残った半券、閉まりかけたドア、ベンチでまだ水が滴る傘。最後の案なら、その先も描けます。翌朝、傘を拾うのは誰でしょう。

<a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="キャンバス横の画像アシスタント" width="100%"></a>

画像を見せるには画像対応モデルが必要です。引用した内容は選んだサービスへ送られ、料金は別途かかります。案を読んで気に入った文だけを取り込めます。

<details>
<summary>そのまま使える相談例をもっと見る</summary>

### 01　長くて触りづらいプロンプトを整理する

> 今の文を作家、人物、衣装、動作、環境、光の一時ブロックに分けて。原文、区切り、重みを維持し、矛盾しそうな語は削除せず別に挙げて。

分析を読んだら確認モードで変更を依頼。差分で意図した指定を見ます。逆光と顔の補助光を併記したのは、輪郭を光らせつつ顔も見せたかったからかもしれません。両方残して背景ブロックのみ外してみます。

### 02　自分のギャラリーを資料にする

> 今の絵に似た夜景を自分のギャラリーから5枚探して。縮小画像を見せ、原本から読めたタグと見た目から推測した語を分けて。近いブロックも探して、まだ変更しないで。

索引を作った画像、ブロック、百科、タグを横断して検索できます。まとめてコレクションに入れる前に候補を確認します。画像の確認には視覚モデルが必要です。外部サービスへ渡す画像と内容を確認してください。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-tags.webp"><img src="docs/images/readme/en/agent-card-tags.webp" alt="タグの検索結果" width="100%"></a><br><sub>タグの検索結果</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-gallery.webp"><img src="docs/images/readme/en/agent-card-gallery.webp" alt="画像の一括処理" width="100%"></a><br><sub>画像の一括処理</sub></td>
  </tr>
</table>

### 03　同じ場面でカメラの置き方を試す

> 人物、動作、天気、作家を固定して、目線の高さ、水たまりの反射、車窓越し、ホームを見下ろす俯瞰の4案を作って。変更点を示して。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-promptset.webp"><img src="docs/images/readme/en/agent-card-promptset.webp" alt="プロンプトセット" width="100%"></a><br><sub>プロンプトセット</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-diff.webp"><img src="docs/images/readme/en/agent-card-diff.webp" alt="プロンプトの差分" width="100%"></a><br><sub>プロンプトの差分</sub></td>
  </tr>
</table>

各案のプロンプト、人物位置、設定は個別に編集でき、順番をブロックに保存できます。編集だけなら取り込みを選びます。場面の生成ボタンは1枚の生成を開始します。アシスタントからのクラウド操作には見積もりが0でも確認が必要です。

</details>

[画像アシスタント NAI Agent](docs/guide/ja/nai-agent.md)

<a id="stories"></a>

## 絵から物語を作る

人物や背景をゲーム工房に入れ、会話や選択肢、音を加えられます。長い物語なら創作工房で人物設定と章をまとめ、自分の本棚で読んだり TXT や EPUB に書き出したりできます。

13階の当直室。午前0時12分、インターホンが鳴ります。机には開いたままの当直日誌。先に応答しますか。それとも前の当番が書いたことを読みますか。

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="当直室の試遊" width="100%"></a>

続きの一例です。日誌を読むと声の主が分かりますが、通話は切れます。応答すると鍵をもらえても扉の向こうは分かりません。どちらも同じ廊下に到着します。同じ照明でも知っていることが違います。背景を共用し、台詞、音、表情だけを変えられます。

<details>
<summary>立ち絵2枚で作るゲームと本の作り方</summary>

- **絵から始める**　制作画面で場面と選択肢をつなぎ、手掛かりの条件や経過時間を設定。必要な絵を一覧にしてキャンバスやギャラリーから割り当てます。立ち絵は表情だけ描き替えて使えます。

- **先に遊ぶ**　通常 RP にキャラクターカードと世界設定を持ち込み、進行役を NovelAI または Pi にします。決断の前で保存し、返事を変えて関係の変化を見ます。

- **仕上げて共有する**　試遊コピーで両方の結末を確認してライブラリに反映します。古いセーブは旧版に残り、新しいルールは新規プレイで試します。用意した分岐はオフラインでも遊べます。出力前に公開項目と素材を確認します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="分岐図" width="100%"></a><br><sub>分岐図</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="背景と立ち絵" width="100%"></a><br><sub>背景と立ち絵</sub></td>
  </tr>
</table>

### 連作から1冊の読み物へ

ローカルの Markdown フォルダーを直接開き、本編、番外編、人物設定、断片メモをまとめられます。作品を選んで執筆を続けたり、気になる一文から資料担当に前の章を調べてもらったりできます。

> 第7章で「海を見たことがない」と言っています。最初の3章に本人が海を見た場面はありますか。原文と章を挙げ、夢や伝聞を別にしてください。まだ原稿は変えないで。

原文を読んでから直す章を決めます。差分は章ごとに採用できます。原稿保存と本棚更新は別です。初版にしおりを挟み、執筆画面で第7章を3回直しても、本棚では初版を読めます。仕上がったら更新するか TXT・EPUB に書き出します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="作品と原稿" width="100%"></a><br><sub>作品と原稿</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="本棚" width="100%"></a><br><sub>本棚</sub></td>
  </tr>
</table>

</details>

[執筆と本棚](docs/guide/ja/writing.md) · [ゲームライブラリと制作](docs/guide/ja/games.md)

<a id="desktop"></a>

## 日々の作業で役立つ機能

- **画像整理**　時間軸を年月から個々の時刻まで拡大できます。縦横混在なら等高の列、立ち絵はグリッド、縦長の絵は段組み。別のドライブの画像もコレクションでまとめられます。

- **デスクトップ**　ライト・ダーク、5言語、80%〜150% の表示倍率に対応。F1 でショートカットを確認できます。Windows はトレイ起動が可能です。移行前に画像と作業フォルダーも保存してください。

<details>
<summary>制作統計、オンラインギャラリー、外部ツール</summary>

- **制作統計**　カレンダーから日付を選び、作品、モデル、よく使う作家、消費の傾向を確認。2か月分のお気に入りを並べると、変わったのが画風か題材かが見えてきます。

- **外部連携**　Krita で線を直し、MCP、同梱の `studio-bridge` やスキルで外部エージェントに資料探しや下書きを頼めます。1プロジェクトを対象にしたり、連携設定の共通手順で原稿やゲーム素材を横断したりできます。生成は Studio 内で行います。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/stats.webp"><img src="docs/images/readme/en/stats.webp" alt="利用状況の統計" width="100%"></a><br><sub>利用状況の統計</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-agent.webp"><img src="docs/images/readme/en/settings-agent.webp" alt="アシスタントとツールの設定" width="100%"></a><br><sub>アシスタントとツールの設定</sub></td>
  </tr>
</table>

**その他の入口**　オンラインギャラリーから AI TAG、Danbooru、Safebooru、Gelbooru を探せます。[読書画面](docs/images/studio/reading-toc.png)、[分岐表示](docs/images/studio/game-branches.png)、[外部連携の設定](docs/external-agent-session-2026-11-13.md)も参照してください。

</details>

### 端末内で完結する処理と通信する処理

内蔵辞書、百科本文、画像の整理、読書、索引の計算、ローカル拡大は端末で処理できます。追加部品の取得、外部ギャラリー、法典や例画像には通信が必要です。生成先にはプロンプトと有効な画像が送られます。翻訳、画像分析、執筆には設定したモデルの料金がかかる場合があります。

生成前にサイズ、枚数、ステップ、参照のエンコード、V5 残量を確認します。Anlas の高消費警告を有効にできます。見積もりと実際の料金は異なる場合があるため、利用先の明細を確認してください。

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
