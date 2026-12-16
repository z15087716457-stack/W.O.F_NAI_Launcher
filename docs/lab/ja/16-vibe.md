[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/16-vibe.md">简体中文</a> · <a href="../zh-TW/16-vibe.md">繁體中文</a> · <a href="../en/16-vibe.md">English</a> · <strong>日本語</strong> · <a href="../ko/16-vibe.md">한국어</a></p>

# 16 · Vibeで朝食に夜市の光を借りる

寒色の反射と紙の粒を分け、2枚の参照の役割を見ます。

**操作ガイド**　[画像からの生成、Vibe、精密参照](../../guide/ja/references.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md) · [生成設定と複数のキャラクター](../../guide/ja/generation.md)

## 準備

V4かV4.5で精密参照をオフ。Aは青いネオンの夜市、Bは暖色の粗い紙の絵。モデル別のエンコード状態と情報抽出量、費用を確認し保存します。

### プロンプト素材

~~~text
breakfast table, white ceramic plate, boiled egg, stainless steel spoon, linen napkin, plain wall
~~~

## 手順と比較

**1.** シード固定で参照なしからAを追加。匙の青い筋と壁に看板が出るかを確認し、強度を記録して一段下げます。

**2.** Bだけに替え布と壁を拡大。卵まで石に見えたらBを弱めます。各々の良い強度で両方を有効化。

**3.** 片方を一時的に外し、光沢と紙目が別々に消えるか確認。モデル、各画像の抽出量、強度、使用状態、シードと見本を残します。

<details>
<summary>Vibe ライブラリ</summary>

<a href="../../images/readme/en/refs-vibe.webp"><img src="../../images/readme/en/refs-vibe.webp" alt="Vibe ライブラリ" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

上段は基準と夜市、下段は紙と両方。右下だけ皿が紫なら組み合わせの影響を疑い紙だけ弱めます。

### つまずいたら

抽出量は別に試し再エンコード費を確認。V5ではVibeが使えず、スタイル参照なら基準から取り直します。

### もうひと工夫

雪の郵便ポストで屋台が出ず反射が残れば冬景色用に保存します。

**[記録すること](README.md#sheet)**　原画番号 / 工程と強度 / 拡大結果 / 使用サイズでの確認

## 関連する実験

- [17 クラゲの光で待合室を建てる](17-material.md)
- [24 チャットの縮小画像から画風を再発見](24-revival.md)

---

[← 前へ](15-continuity.md) · [画像実験](README.md#g4) · [創作実験室](README.md) · [次へ →](17-material.md)
