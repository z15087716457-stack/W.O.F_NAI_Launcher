[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/07-chance.md">简体中文</a> · <a href="../zh-TW/07-chance.md">繁體中文</a> · <a href="../en/07-chance.md">English</a> · <strong>日本語</strong> · <a href="../ko/07-chance.md">한국어</a></p>

# 07 · 日常の絵に低確率の出来事を仕込む

いつもの街角にたまに二つ目の月を出し、偶然の細部から次の話を始めます。

**操作ガイド**　[プロンプトブロック](../../guide/ja/blocks.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md) · [ローカルギャラリーと設定の再利用](../../guide/ja/gallery.md)

## 準備

最初は基本欄、残り3行はカンマをまとめた抽選項目にして毎回1つ選びます。出現確率と強調の重みは分けます。

### プロンプト素材

~~~text
quiet street corner, closed bakery, evening sky, reflective windows
1::two moons, pale sky::
1::paper fish floating in the air::
1::a single glowing footprint, sidewalk::
~~~

## 手順と比較

**1.** まず確率を最大にして文字で1件を確認し、モデルが描けるか試します。月には空を広く取ります。

**2.** 練習ではブロック全体を15%に戻します。語が選ばれても絵に出ない場合があります。文に入ったか、絵に見えるかを別々に記録します。

**3.** 二つの月を固定し、店の窓に寄って反射にだけ二つ目を残してみます。翌朝の開店時には夜の痕跡を1つ置きます。

<details>
<summary>ブロックサイドバー</summary>

<a href="../../images/readme/en/blocks-dock.webp"><img src="../../images/readme/en/blocks-dock.webp" alt="ブロックサイドバー" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

独立なら15%のブロックが10回出ない確率は0.85¹⁰ ≈ 19.7%。3択が均等なら双月は各5%。同じリクエスト内の複数枚は抽選を共有します。

### つまずいたら

数回続けて出なくても指定項目を固定すれば試せます。競合する3案は同じ枠で1つだけ選びます。

### もうひと工夫

元絵を残し一か所だけ部分修正すれば間違い探しになります。「二度見」のブロックとして保存します。

**[記録すること](README.md#sheet)**　固定部 / 変えた行か抽選結果 / 予想 / 最初に見えたもの

## 関連する実験

- [06 海のない街に暮らしのある港を作る](06-world-draw.md)
- [26 アートディレクターと作る海上郵便局の12か月](26-direction.md)

---

[← 前へ](06-world-draw.md) · [プロンプト制作](README.md#g2) · [創作実験室](README.md) · [次へ →](08-camera.md)
