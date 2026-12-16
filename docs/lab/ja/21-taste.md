[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](../../guide/ja/README.md)　/　[創作実験室](README.md)

<p align="center"><a href="../zh-CN/21-taste.md">简体中文</a> · <a href="../zh-TW/21-taste.md">繁體中文</a> · <a href="../en/21-taste.md">English</a> · <strong>日本語</strong> · <a href="../ko/21-taste.md">한국어</a></p>

# 21 · 作家名を隠して好みを記録する

公開作例3枚で色を読み、手元のお気に入りと見送りを比べます。

**操作ガイド**　[ローカルギャラリーと設定の再利用](../../guide/ja/gallery.md) · [ローカル意味検索と類似画像検索](../../guide/ja/rag.md) · [無限キャンバスと履歴](../../guide/ja/canvas.md)

## 準備

3秒ずつ見て最初の視点、人物の大きさ、一番明るい部分を記録。壁に飾る1枚と次作の参考にしたい1枚を別々に選びます。

### 公開作例を観察

<table>
  <tr>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c01.jpg"><img src="../../../assets/images/explore-example-c01.jpg" alt="薄緑の遺跡と小さな人" width="100%"></a><br><sub>A · 薄緑の遺跡と小さな人</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c04.jpg"><img src="../../../assets/images/explore-example-c04.jpg" alt="紺の水辺と白い服" width="100%"></a><br><sub>B · 紺の水辺と白い服</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c12.jpg"><img src="../../../assets/images/explore-example-c12.jpg" alt="ピンクと大胆な遠近" width="100%"></a><br><sub>C · ピンクと大胆な遠近</sub></td>
  </tr>
</table>

リポジトリの画風探索用作例です。題材と構図が異なるため観察に使い、タグや参照強度の効果は別に検証します。

<details>
<summary>観察後に開く、画素の割合を計算</summary>

A、B、CでRGB全てが200以上の画素は12.6%、1.3%、12.5%。最大と最小の差が96以上は0.8%、22.1%、68.1%。練習用のしきい値で、美しさや体感の明るさを測るものではありません。

リポジトリ直下でPillow入りのPythonを実行。番号、明るい割合、差の大きい割合の順に％表示。

~~~python
from PIL import Image

for number in ('01', '04', '12'):
    with Image.open(f'assets/images/explore-example-c{number}.jpg') as src:
        rgb = src.convert('RGB')
        pixels = list(rgb.get_flattened_data() if hasattr(rgb, 'get_flattened_data') else rgb.getdata())
    light = sum(min(p) >= 200 for p in pixels)
    spread = sum(max(p) - min(p) >= 96 for p in pixels)
    print(number, round(100 * light / len(pixels), 1), round(100 * spread / len(pixels), 1))
~~~

</details>

## 手順と比較

**1.** Aは斜面に対して小さな人、Bは紺の海と白い服、Cはピンクを横切る手前の脚。人物を覆いもう一度投票します。

**2.** 計測欄を見るとAとCは明るい画素の割合が近く、色の開きは大きく違います。「明るい」を淡い面、暗部の光、対照色に分けます。

**3.** 同時期で同題材の好きな6枚と未登録6枚を対にし、設定を隠して理由付きで選択。最後にタグと特徴の出現数を比べます。

<details>
<summary>ローカルギャラリーと画像情報</summary>

<a href="../../images/readme/en/gallery.webp"><img src="../../images/readme/en/gallery.webp" alt="ローカルギャラリーと画像情報" width="100%"></a>

<sub>画像は 3.0 の実際の画面です。作家名、入力例、残高、会話にはデモデータを使っています。</sub>

</details>

### 実験ノートの記入例

飾るならA、学ぶならCなら、空間は鑑賞用、動きは研究用。Aの遺跡にCの低い視点を入れて勢いが残るか見ます。

### つまずいたら

未登録は見落としかもしれません。曖昧な組を保留して別題材で再確認します。

### もうひと工夫

「人物がなくても紺地に小さな白い光を選ぶ」と予測し、逆の例も1枚残します。

**[記録すること](README.md#sheet)**　対象範囲と絞り込み / 選定理由 / 反例 / 保存先や次の課題

## 関連する実験

- [23 よく描くものほど好きなのか](23-habits.md)
- [27 画風研究員と柔らかな光の出所を探す](27-researcher.md)

---

[← 前へ](20-pixel.md) · [ギャラリーと好み](README.md#g5) · [創作実験室](README.md) · [次へ →](22-salvage.md)
