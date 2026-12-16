[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/image-tools.md">简体中文</a> · <a href="../zh-TW/image-tools.md">繁體中文</a> · <a href="../en/image-tools.md">English</a> · <strong>日本語</strong> · <a href="../ko/image-tools.md">한국어</a></p>

# インペイント・ディレクターツール・拡大

袖口だけ直すときは原画像を残してマスクを使います。線画抽出や背景除去はディレクターツールで行い、拡大は仕上げに回します。

## 部分修正と描き足し

**1.** 元画像を部分修正で開き、袖口を拡大します。隣の布も少し含めて塗り、指や背景にはみ出た分を消します。広い範囲は投げ縄や自動選択を使えます。

**2.** プロンプトに `yellow raincoat, folded cuff` を追加。元画像、マスク、強度、費用を見て適用・生成し、スペースで OLD を表示して継ぎ目、影、指の縁を比べます。

**3.** 横に広げるには幅を増やし、余白と境界の少し内側までマスクします。背景の続きを指定し、継ぎ目が目立てば元絵に戻って範囲を直します。

<a href="../../../docs/images/readme/en/tools-inpaint.webp"><img src="../../../docs/images/readme/en/tools-inpaint.webp" alt="部分修正エディター" width="100%"></a>

## ディレクターツールとローカル処理

線画なら線を整理して抽出し、着色します。切り抜きは背景を除去し、市松模様で髪の先を確認します。ラフ化と表情修正もあります。クラウド料金は事前に確認します。ドット絵には端末上の Pixel Snap が使えます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-director.webp"><img src="../../../docs/images/readme/en/tools-director.webp" alt="ディレクターツール" width="100%"></a><br><sub>ディレクターツール</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-upscale.webp"><img src="../../../docs/images/readme/en/tools-upscale.webp" alt="拡大設定" width="100%"></a><br><sub>拡大設定</sub></td>
  </tr>
</table>

## 拡大方式を選ぶ

- **NovelAI**　クラウドの2倍拡大は元画像の上限と料金を確認。大きすぎる場合はローカル方式を試します。

- **Real-ESRGAN**　同梱のアニメ向けモデルで2倍から試します。透過の縁も確認します。ローカル処理は Anlas を使わず、速度は端末次第です。

- **Windows の追加方式**　ローカル拡大設定で GPU の対応を確認します。対応する NVIDIA 環境では RTX Video や SeedVR2 が使えます。後者は追加モデルと VRAM が必要なので、空き容量を確認して1枚試します。

## 会話用の表情差分を作る

驚き、ためらい、安堵をそれぞれ同じ無表情の元絵から作ります。前の結果を繰り返し使うと顔がずれます。台詞順にゲーム表示サイズで並べ、区別が難しければ眉と口元から直します。

## 小さな実習

手のグラスは縁だけと周囲を少し含むマスクを検討。OLDで指と反射線を確認してから一方を送信。透過出力は明暗の下地で輪郭を確認します。

[創作実験室](../../lab/ja/README.md) · [18 ラフ](../../lab/ja/18-sketch.md) · [19 透過](../../lab/ja/19-alpha.md)

**次に読む**　[画像からの生成、Vibe、精密参照](references.md) · [無限キャンバスと履歴](canvas.md) · [料金・バックアップ・トラブル対処](faq.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
