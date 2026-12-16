[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/02-ablation.md">简体中文</a> · <a href="../zh-TW/02-ablation.md">繁體中文</a> · <a href="../en/02-ablation.md">English</a> · <strong>日本語</strong> · <a href="../ko/02-ablation.md">한국어</a></p>

# 02 · 作家の引き算でガラスの透明感を調べる

タグを外して戻し、単独で出る特徴と2人一緒で現れる特徴を見分けます。

**操作ガイド**　[画風探索と選抜](../../guide/ja/style-explore.md) · [プロンプトブロック](../../guide/ja/blocks.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md)

## 準備

原画の設定を読み込み完全な組を保存。作家4人を元の順で A〜D とメモします。文字は記録用です。必要なら下の静物を使います。

### プロンプト素材

~~~text
still life, glass bottle, striped cloth behind glass, single pear, plain wall, morning light
~~~

## 手順と比較

**1.** 4人を一時ブロックに分けてシードを固定し、全員入りを保存。瓶越しに縞がずれて見えるかを透明感の目安にします。

**2.** 全員入りから A を止め、戻してから B を止めます。まずはこの2回で十分です。画像を固定して同倍率で瓶の中央と縁を比較します。

**3.** 両方で屈折が消えたら C と D から A、B を順に戻します。差の大きい組は別シードでも確認。括弧と隣の重み、順序を維持します。

<details>
<summary>選択項目のロック</summary>

<a href="../../images/readme/en/blocks-locked.webp"><img src="../../images/readme/en/blocks-locked.webp" alt="選択項目のロック" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

ABCDとBCDだけ屈折しACDとCDでは消えたら、次はB単独と指定なしを比較。単独効果は未確認です。

### つまずいたら

A を外して瓶ごと消えたら「構図変化」と記録し背景を簡素化。シードで逆転する場合は条件も書き残します。

### もうひと工夫

濡れたタイルに替え、白い点だけ残るなら反射光の特徴かもしれません。屈折と光沢を別の仮説として残します。

**[記録すること](README.md#sheet)**　実際の作家と重み / 比較番号 / 別題材でも残る特徴

## 関連する実験

- [03 線が太くなる前に変わるものを重みで探す](03-weights.md)
- [04 題材を替えて画風を見分ける8つの課題](04-transfer.md)

---

[← 前へ](01-breed.md) · [画風研究](README.md#g1) · [創作実験室](README.md) · [次へ →](03-weights.md)
