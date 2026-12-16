[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/32-visual-novel.md">简体中文</a> · <a href="../zh-TW/32-visual-novel.md">繁體中文</a> · <a href="../en/32-visual-novel.md">English</a> · <strong>日本語</strong> · <a href="../ko/32-visual-novel.md">한국어</a></p>

# 32 · 待合室一つで二つの結末を演じる

背景1枚、立ち絵2枚、汽笛一つでセーブして遊び直せる選択を作ります。

**操作ガイド**　[ゲームライブラリと制作](../../guide/ja/games.md) · [インペイント・ディレクターツール・拡大](../../guide/ja/image-tools.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md)

## 準備

ゲーム工房で終便に急ぐ企画を作成。眠る係員と時計を見る客を用意し、下部を台詞用に空けます。

### プロンプト素材

~~~text
empty ferry terminal, evening, wall clock, empty foreground, wide shot
sleepy ticket clerk, navy uniform, waist up, plain background
anxious traveler, yellow coat, looking up, waist up, plain background
~~~

## 手順と比較

**1.** 各行を別の美術依頼に。時計を2人の間に置き、順に試着。目線を合わせ窓口を隠さない高さにします。

**2.** 入口から係員を起こす道と客を追う道を改札へ。係員から引換情報を得た時だけ控えを見せられる条件を設定。もう一方は出航を見送り再挑戦のヒントを置きます。

**3.** 分岐前に保存して両方を試し、汽笛を消しても出航が伝わるか確認。ライブラリ反映後は新規で確認。

<details>
<summary>分岐図</summary>

<a href="../../images/studio/workshop-graph.png"><img src="../../images/studio/workshop-graph.png" alt="分岐図" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

新規で客を追うと控えなし。読込後に係員を起こすと表示され船室へ。最初の道を再試行し持ち越しを確認。

### つまずいたら

旧条件なら版と開始位置、両方で控えが出れば付与ノードを確認。

### もうひと工夫

再訪すると時計が5分進んでいたと分かる仕掛けを足します。

**[記録すること](README.md#sheet)**　絵番号と版 / 章や場面 / 前後の状態 / 試読や試遊の結果

## 関連する実験

- [13 「知ってる」を3通りに演じる](13-expressions.md)
- [33 迷子の月を案内する参加型絵本](33-picture-book.md)

---

[← 前へ](31-illustrated.md) · [ワークスペースをつなぐ制作](README.md#g7) · [創作実験室](README.md) · [次へ →](33-picture-book.md)
