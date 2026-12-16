[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/03-weights.md">简体中文</a> · <a href="../zh-TW/03-weights.md">繁體中文</a> · <a href="../en/03-weights.md">English</a> · <strong>日本語</strong> · <a href="../ko/03-weights.md">한국어</a></p>

# 03 · 線が太くなる前に変わるものを重みで探す

鉛筆の粒が残り、影がつぶれない範囲を3段階の比較で探します。

**操作ガイド**　[プロンプトブロック](../../guide/ja/blocks.md) · [法典図鑑とオンラインギャラリー](../../guide/ja/codex.md) · [生成設定と複数のキャラクター](../../guide/ja/generation.md)

## 準備

主役の作家を固定し、もう1人だけ重みを変えられる項目にします。最初は下の1行目を共通の題材にし、残りは同じ2人で追試します。

### プロンプト素材

~~~text
pencil drawing, ceramic cup, handle, folded napkin, cast shadow
pencil drawing, wire basket, white cloth, cast shadow
pencil drawing, curly hair, white collar, side light
~~~

## 手順と比較

**1.** 中継ドックか入力欄で2人目を 0.7、1.0、1.3 に変更。同じシードとサイズで各1枚。数値はメモし、文章に数字だけを足さないようにします。

**2.** 取っ手の隙間、次にナプキンの影の斜線を見て、それぞれどの段階で変わったかを記録。取っ手より先に紙目が消えることもあります。

**3.** 1.0 で薄く 1.3 で強ければ中間の 1.15 を追加。範囲をランダムブロックの最小・最頻・最大に移し、4回分を文字で確認します。

<details>
<summary>重みの分布と抽選例</summary>

<a href="../../images/readme/en/blocks-rules.webp"><img src="../../images/readme/en/blocks-rules.webp" alt="重みの分布と抽選例" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

記入例は0.7で穴あり影が平坦、1.0で斜線、1.3で穴が潰れる。漫画なら1.0で印刷時の線潰れも確認。

### つまずいたら

差がなければタグの重複やブロックの停止を確認。中間が一番強ければ別シードでも試します。見た目の変化は一定とは限りません。

### もうひと工夫

針金と巻き髪にも中間値を使い、細線がつぶれる場合は密な質感用に弱めの案を保存します。

**[記録すること](README.md#sheet)**　実際の作家と重み / 比較番号 / 別題材でも残る特徴

## 関連する実験

- [02 作家の引き算でガラスの透明感を調べる](02-ablation.md)
- [05 意外な組み合わせで廃工場を絵本にする](05-collisions.md)

---

[← 前へ](02-ablation.md) · [画風研究](README.md#g1) · [創作実験室](README.md) · [次へ →](04-transfer.md)
