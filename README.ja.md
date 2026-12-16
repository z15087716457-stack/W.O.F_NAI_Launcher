<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 画像生成ランチャー</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 をダウンロード</b></a>　·　<a href="docs/guide/ja/README.md"><b>チュートリアル一覧</b></a>　·　<a href="docs/lab/ja/README.md"><b>創作実験室 · 35</b></a>　·　<a href="docs/guide/ja/quick-start.md"><b>初めての生成</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>変更履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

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

[画風選び](#styles) · [着せ替え](#mixes) · [参照と修正](#editing) · [過去の絵](#archive) · [会話例](#assistant) · [ゲーム](#stories) · [ガイド一覧](#guide)

<a id="lab"></a>

## 一枚の絵から、何を作れる？

海は干上がったのに、海底の測量士はなぜ重い潜水服を着ているのでしょう。塩が空へ落ち、彼女は真鍮の靴を片方、配達人に渡す。重力のルール一つで、構図も衣装も物語の最初の選択も決まります。

**干上がった海を作る**　[06 世界くじ](docs/lab/ja/06-world-draw.md) → [11 設定集](docs/lab/ja/11-oc.md) → [29 絵コンテ](docs/lab/ja/29-storyboard.md) → [35 世界設定](docs/lab/ja/35-world.md)

### [創作実験室 · 35](docs/lab/ja/README.md)

作りたいものを選ぶと準備、手順、見極め、直し方が分かります。まず公開作例3枚で絵の読み方を試せます。

| やりたいこと | 題名から個別の手順へ |
| --- | --- |
| **[画風研究](docs/lab/ja/README.md#g1)** | [01 選育](docs/lab/ja/01-breed.md) · [02 引き算](docs/lab/ja/02-ablation.md) · [03 重み](docs/lab/ja/03-weights.md) · [04 8題テスト](docs/lab/ja/04-transfer.md) · [05 意外な組合せ](docs/lab/ja/05-collisions.md) |
| **[プロンプト制作](docs/lab/ja/README.md#g2)** | [06 世界くじ](docs/lab/ja/06-world-draw.md) · [07 低確率](docs/lab/ja/07-chance.md) · [08 カメラ](docs/lab/ja/08-camera.md) · [09 時間](docs/lab/ja/09-time.md) · [10 配色](docs/lab/ja/10-palette.md) |
| **[キャラクター設計](docs/lab/ja/README.md#g3)** | [11 設定集](docs/lab/ja/11-oc.md) · [12 着せ替え](docs/lab/ja/12-wardrobe.md) · [13 表情差分](docs/lab/ja/13-expressions.md) · [14 二人の距離](docs/lab/ja/14-distance.md) · [15 同一性](docs/lab/ja/15-continuity.md) |
| **[画像実験](docs/lab/ja/README.md#g4)** | [16 Vibe](docs/lab/ja/16-vibe.md) · [17 質感](docs/lab/ja/17-material.md) · [18 ラフ](docs/lab/ja/18-sketch.md) · [19 透過](docs/lab/ja/19-alpha.md) · [20 ドット絵](docs/lab/ja/20-pixel.md) |
| **[ギャラリーと好み](docs/lab/ja/README.md#g5)** | [21 好み](docs/lab/ja/21-taste.md) · [22 再利用](docs/lab/ja/22-salvage.md) · [23 習慣](docs/lab/ja/23-habits.md) · [24 旧作再現](docs/lab/ja/24-revival.md) · [25 展示](docs/lab/ja/25-exhibition.md) |
| **[Agentの活用例](docs/lab/ja/README.md#g6)** | [26 美術監督](docs/lab/ja/26-direction.md) · [27 画風研究](docs/lab/ja/27-researcher.md) · [28 素材整理](docs/lab/ja/28-curator.md) · [29 絵コンテ](docs/lab/ja/29-storyboard.md) · [30 つながり](docs/lab/ja/30-script-check.md) |
| **[ワークスペースをつなぐ制作](docs/lab/ja/README.md#g7)** | [31 挿絵小説](docs/lab/ja/31-illustrated.md) · [32 ノベルゲーム](docs/lab/ja/32-visual-novel.md) · [33 参加型絵本](docs/lab/ja/33-picture-book.md) · [34 RP挿絵](docs/lab/ja/34-rp.md) · [35 世界設定](docs/lab/ja/35-world.md) |

[全35題と記録用紙](docs/lab/ja/README.md#sheet)

### 次の一枚にどこを借りたいですか？

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄緑の遺跡と小さな人" width="100%"></a><br><sub>A · 薄緑の遺跡と小さな人</sub></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="紺の水辺と白い服" width="100%"></a><br><sub>B · 紺の水辺と白い服</sub></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="ピンクと大胆な遠近" width="100%"></a><br><sub>C · ピンクと大胆な遠近</sub></td>
  </tr>
</table>

Aの人物を囲む遺跡、Bの白い布に映る青い光、Cの手前に迫る手袋を見てください。3人を同じ配達人に替えるなら、残したいのはAの空間、Bの光、Cの勢いのどれでしょう。そこから次にカメラ、配色、作家の組み合わせのどれを動かすか選べます。

リポジトリの画風探索用作例です。題材と構図が異なるため観察に使い、タグや参照強度の効果は別に検証します。　**[3枚の観察実験へ →](docs/lab/ja/21-taste.md)**

<a id="ideas"></a>

## 最初に試したい3つの使い方

気に入った1枚のプロンプトに、作家名が8人も並んでいたことはありませんか。毛先に透ける光でしょうか。輪郭線がほとんどない顔でしょうか。どの組み合わせで、その表現が生まれたのでしょう。

キャンバスにその絵を固定し、作家タグを半分ずつ外して、惜しい部分を戻してみます。逆に、普段なら選ばない要素を一緒に抽選して、次に描きたいものを探すこともできます。

- **昔の1枚しかないとき**　[似た絵を探して](#archive)お気に入りを並べ、何度も選んでいる光や配色、構図を見つけます。

- **描き続けているキャラがいるなら**　[人物と画風を分けて](#mixes)衣装案を並べます。次は衣装を固定して画風を比べます。

- **好きな絵はたくさんあるけれど次が決まらないなら**　[1カット足りない絵コンテ](#assistant)を依頼します。無人の風景を1枚描き足すだけで、別々の絵がつながるかもしれません。

<a id="images"></a>

## テキストからの生成・人物配置・翻訳

**雨の駅で電車を待つ2人を描く。** 共通欄に駅、天気、人数、構図を書き、左の人物に赤いコート、右の人物に青い傘を指定します。位置はドラッグで決めます。知らないタグは意味・関連語・作例を調べたり、原文に訳を添えたりできます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ検索と関連語・作例" width="100%"></a><br><sub>タグ検索と関連語・作例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="プロンプト翻訳" width="100%"></a><br><sub>プロンプト翻訳</sub></td>
  </tr>
</table>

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

[生成設定と複数のキャラクター](docs/guide/ja/generation.md) · [入力補完とタグ百科](docs/guide/ja/tags-wiki.md) · [プロンプト翻訳](docs/guide/ja/translation.md)

<a id="mixes"></a>

## ブロックと着せ替え

**同じ人物に3着を試す。** 外見は固定ブロックに入れます。レインコート、セーター、制服を順番ブロックに入れると、リクエストごとに着替えます。画風を比べるときは衣装をロックし、作家のブロックをランダムにします。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a><br><sub>作例付きブロック一覧</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-dock.webp"><img src="docs/images/readme/en/blocks-dock.webp" alt="ブロックサイドバー" width="100%"></a><br><sub>ブロックサイドバー</sub></td>
  </tr>
</table>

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

[プロンプトブロック](docs/guide/ja/blocks.md)

<a id="styles"></a>

## 法典図鑑と画風の選抜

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

好きな線の作家 A と、配色、質感、背景が特徴的な数人を選びます。A をカスタムの親にするか、選んだ候補に残します。残りはランダムブロックに入れて遺伝を有効にし、1枚ずつ試して気になるものを選びます。

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="候補と系統、作家の重み" width="100%"></a>

- **発散**　交配、新しい作家、重みの変化を大きくします。まず縮小表示で色面と輪郭を見ます。手の形が気になっても、面白い画風は残しておけます。

- **均衡**　選んだ絵に共通する作家を確認します。A を固定し、別の1人を外します。急に背景が寂しくなったら、もう一度確かめる手掛かりになります。

- **収束**　作家を増減せず重みを微調整します。好きな2枚を拡大して、瞳の光、毛先、影の境界を見比べます。

**前の世代に戻るのも楽しみです。** 第4世代の人物は好みでも、第2世代の空のほうが開放的だったら、両方を選び直して別の系統を試します。モデルに渡るのは組み直したプロンプトです。どの特徴が残ったかは絵を見て確かめます。

最後にシードと人物を変え、夜景を日差しの強い通りに替えます。その1枚の魅力なら絵とシードを保存。題材を替えても面影が残るなら常用の画風にします。案ごとにデータを集めて LoRA を学習する手間をかけずに試せます。

[法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md) · [画風探索と選抜](docs/guide/ja/style-explore.md)

<a id="editing"></a>

## 参照画像・部分修正・拡大

**人物を残して上着を替える。** V5 で設定画と服の資料を人物・衣装の参照に分けます。袖口だけを直すなら、そこだけマスクして描き直し、スペースで元絵と比較。最後に端末またはクラウドで拡大できます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="精密参照の種類と強度" width="100%"></a><br><sub>精密参照の種類と強度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="部分修正エディター" width="100%"></a><br><sub>部分修正エディター</sub></td>
  </tr>
</table>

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

[画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) · [インペイント・ディレクターツール・拡大](docs/guide/ja/image-tools.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md)

<a id="archive"></a>

## ギャラリー・類似画像検索・キャンバス

<a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="ローカルギャラリーと設定の再利用" width="100%"></a>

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

[ローカルギャラリーと設定の再利用](docs/guide/ja/gallery.md) · [ローカル意味検索と類似画像検索](docs/guide/ja/rag.md) · [無限キャンバスと履歴](docs/guide/ja/canvas.md)

<a id="assistant"></a>

## NAI Agent に頼める4つのこと

内蔵の Pi 1.9.0 は画像生成と画風探索の画面から Studio のツールを使えます。ツール対応モデルを設定し、読み取り専用から始めます。題材を入れ替えて試してください。

<a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="キャンバス横の画像アシスタント" width="100%"></a>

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

### 03　絵と絵の間に足りない1枚を描く

> 最初は駅に入る少女、最後は終電に乗った姿。間の無人カットを3案作って。ぎりぎりで間に合ったことを物だけで見せて。セットにまとめて生成は待って。

改札の曲がった切符、ドアの警告灯、ベンチの濡れた傘。3案目では列車に間に合った代わりに傘が残ります。翌朝それを拾う人から、次の話を始められます。この案だけ直して他の2案は残せます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-promptset.webp"><img src="docs/images/readme/en/agent-card-promptset.webp" alt="プロンプトセット" width="100%"></a><br><sub>プロンプトセット</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-diff.webp"><img src="docs/images/readme/en/agent-card-diff.webp" alt="プロンプトの差分" width="100%"></a><br><sub>プロンプトの差分</sub></td>
  </tr>
</table>

### 04　同じ場面でカメラの置き方を試す

> 人物、動作、天気、作家を固定して、目線の高さ、水たまりの反射、車窓越し、ホームを見下ろす俯瞰の4案を作って。変更点を示して。

各案のプロンプト、人物位置、設定は個別に編集でき、順番をブロックに保存できます。編集だけなら取り込みを選びます。場面の生成ボタンは1枚の生成を開始します。アシスタントからのクラウド操作には見積もりが0でも確認が必要です。

[画像アシスタント NAI Agent](docs/guide/ja/nai-agent.md)

<a id="stories"></a>

## 3.0 の楽しみ方　描いた人物の物語をプレイヤーに託す

### 立ち絵2枚と背景1枚で遊べる夜を作る

13階の当直室。午前0時12分、インターホンが鳴ります。机には開いたままの当直日誌。先に応答しますか。それとも前の当番が書いたことを読みますか。

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="当直室の試遊" width="100%"></a>

続きの一例です。日誌を読むと声の主が分かりますが、通話は切れます。応答すると鍵をもらえても扉の向こうは分かりません。どちらも同じ廊下に到着します。同じ照明でも知っていることが違います。背景を共用し、台詞、音、表情だけを変えられます。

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

[執筆と本棚](docs/guide/ja/writing.md) · [ゲームライブラリと制作](docs/guide/ja/games.md)

<a id="desktop"></a>

## 日々の作業で役立つ機能

- **制作統計**　カレンダーから日付を選び、作品、モデル、よく使う作家、消費の傾向を確認。2か月分のお気に入りを並べると、変わったのが画風か題材かが見えてきます。

- **画像整理**　時間軸を年月から個々の時刻まで拡大できます。縦横混在なら等高の列、立ち絵はグリッド、縦長の絵は段組み。別のドライブの画像もコレクションでまとめられます。

- **外部連携**　Krita で線を直し、MCP、同梱の `studio-bridge` やスキルで外部エージェントに資料探しや下書きを頼めます。1プロジェクトを対象にしたり、連携設定の共通手順で原稿やゲーム素材を横断したりできます。生成は Studio 内で行います。

- **デスクトップ**　ライト・ダーク、5言語、80%〜150% の表示倍率に対応。F1 でショートカットを確認できます。Windows はトレイ起動が可能です。移行前に画像と作業フォルダーも保存してください。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/stats.webp"><img src="docs/images/readme/en/stats.webp" alt="利用状況の統計" width="100%"></a><br><sub>利用状況の統計</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-agent.webp"><img src="docs/images/readme/en/settings-agent.webp" alt="アシスタントとツールの設定" width="100%"></a><br><sub>アシスタントとツールの設定</sub></td>
  </tr>
</table>

**その他の入口**　オンラインギャラリーから AI TAG、Danbooru、Safebooru、Gelbooru を探せます。[読書画面](docs/images/studio/reading-toc.png)、[分岐表示](docs/images/studio/game-branches.png)、[外部連携の設定](docs/external-agent-session-2026-11-13.md)も参照してください。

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
