[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/04-transfer.md">简体中文</a> · <a href="../zh-TW/04-transfer.md">繁體中文</a> · <a href="../en/04-transfer.md">English</a> · <strong>日本語</strong> · <a href="../ko/04-transfer.md">한국어</a></p>

# 04 · 題材を替えて画風を見分ける8つの課題

偶然の1枚、得意分野、繰り返し出る特徴を記した画風カードを作ります。

**操作ガイド**　[画風探索と選抜](../../guide/ja/style-explore.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md) · [画像アシスタント NAI Agent](../../guide/ja/nai-agent.md)

## 準備

画風を複製し、作家と画材は残します。人物や景色、物を除外する語を点検し、場面固有の条件を別ブロックに移して停止します。

### プロンプト素材

~~~text
1::portrait, plain white background, freckles::
1::full body, standing, long coat, boots::
1::two adults, passing a folded map::
1::city street, night, neon reflections::
1::mountain valley, layers of fog::
1::still life, brass kettle, linen::
1::runner, mid stride, low angle::
1::minimal poster, paper boat, large empty space::
~~~

## 手順と比較

**1.** 各行を順番ブロックの1項目にします。顔、夜道、真鍮のやかんから同じ画角とモデルで1回ずつ。共通点が言えなければ元絵を見直します。

**2.** 輪郭の硬さ、影の色、余白の扱いを各1行で記録します。人物と静物の共通点を囲み、残り5題から必要なものを選びます。

**3.** 得意と苦手の2題を別シードで確認。表紙、成功例、失敗しやすい例を並べ、モデルとサイズ、条件も記録します。

<details>
<summary>作例付きブロック一覧</summary>

<a href="../../images/readme/en/blocks-library.webp"><img src="../../images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

顔とやかんは青灰色の影、夜道は紫なら、次は霧の谷で大きな暗部にも青灰色が残るか見ます。

### つまずいたら

地図の手渡しが崩れたら横並びにします。ポスターが埋まるなら細密描写の語を確認。動作の失敗と画風の変化は別に記録します。

### もうひと工夫

似た旧作2枚を混ぜ、友人に分類を頼みます。最初に気づいた特徴をブロック名に使えます。

**[記録すること](README.md#sheet)**　実際の作家と重み / 比較番号 / 別題材でも残る特徴

## 関連する実験

- [01 ゼロから画風を選び、二つの系統を育てる](01-breed.md)
- [12 一着のコートと3人の持ち主](12-wardrobe.md)

---

[← 前へ](03-weights.md) · [画風研究](README.md#g1) · [創作実験室](README.md) · [次へ →](05-collisions.md)
