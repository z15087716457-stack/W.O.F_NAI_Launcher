[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/19-alpha.md">简体中文</a> · <a href="../zh-TW/19-alpha.md">繁體中文</a> · <a href="../en/19-alpha.md">English</a> · <strong>日本語</strong> · <a href="../ko/19-alpha.md">한국어</a></p>

# 19 · ガラス灯籠の透明部分を切り抜く

黒、白、有彩色の下地で白縁、穴、消えた紐を探します。

**操作ガイド**　[インペイント・ディレクターツール・拡大](../../guide/ja/image-tools.md) · [ゲームライブラリと制作](../../guide/ja/games.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md)

## 準備

持ち手が抜けた灯籠の原画を保存。持ち手の空洞、半透明ガラス、不透明の枠の3区分を先に描きます。

### プロンプト素材

~~~text
single glass lantern, thin red cord, brass frame, isolated, plain background, no shadow
~~~

## 手順と比較

**1.** 背景除去後、市松模様上で輪郭を一周。持ち手の根元と結び目を拡大し、切れと色残りを見ます。

**2.** 透過PNGをKritaなどで開き、黒で白縁、白で黒縁、高彩度の青でガラスが灰色の紙になっていないか確認。

**3.** 原画から紐を戻し、枠とハイライトを守ってガラスの内部をレイヤーマスクで調整。ゲーム内の昼夜で等倍確認。

<details>
<summary>ディレクターツール</summary>

<a href="../../images/readme/en/tools-director.webp"><img src="../../images/readme/en/tools-director.webp" alt="ディレクターツール" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

黒だけに白縁なら元の明るい色残り、両方で紐が切れたら元の背景との同化を調べます。

### つまずいたら

透過だけでは屈折は再現できません。明暗差が大きいならガラス層を分けます。

### もうひと工夫

点灯、消灯、ひび割れのフック座標を揃えて謎解きの合図にします。

**[記録すること](README.md#sheet)**　原画番号 / 工程と強度 / 拡大結果 / 使用サイズでの確認

## 関連する実験

- [13 「知ってる」を3通りに演じる](13-expressions.md)
- [20 ドット絵の鍵を3本描き分ける](20-pixel.md)

---

[← 前へ](18-sketch.md) · [画像実験](README.md#g4) · [創作実験室](README.md) · [次へ →](20-pixel.md)
