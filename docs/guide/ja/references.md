[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/references.md">简体中文</a> · <a href="../zh-TW/references.md">繁體中文</a> · <a href="../en/references.md">English</a> · <strong>日本語</strong> · <a href="../ko/references.md">한국어</a></p>

# 画像からの生成、Vibe、精密参照

生成画面に画像をドラッグし、何を引き継ぎたいか決めます。プロンプトと設定だけが必要なら生成情報を読み込みます。

## 目的からモードを選ぶ

- **画像から生成**　ラフや写真を元にして、仕上がりを文章で指定します。強度を少しずつ変えます。高くすると元の形から離れやすくなります。

**対応モデル**　V4 は Vibe、V4.5 では Vibe と精密参照のどちらかを選べます。V5 は衣装を含む精密参照に対応し、Vibe は利用できません。

- **Vibe**　色や筆致を参照する画像を選び、使用モデルのエンコード状況を確認します。情報抽出量と強度を調整します。初回の変換は有料の場合があります。再利用できるデータを保存します。

- **精密参照**　V4.5 では人物、画風、両方を選べます。V5 では衣装のみ、または人物と一緒に服も参照できます。各画像の種類と有効状態を確認します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-vibe.webp"><img src="../../../docs/images/readme/en/refs-vibe.webp" alt="Vibe ライブラリ" width="100%"></a><br><sub>Vibe ライブラリ</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-precise.webp"><img src="../../../docs/images/readme/en/refs-precise.webp" alt="精密参照の種類と強度" width="100%"></a><br><sub>精密参照の種類と強度</sub></td>
  </tr>
</table>

## 実例　レインコートに着替える

**1.** V5 を選び、1枚目は人物にして衣装の同時参照を切ります。2枚目のレインコートは衣装として指定します。

**2.** 動作と背景を書き、古い服の指定を取り除きます。1枚試して顔と襟を確認し、衣装だけ調整するならその参照強度を変えます。

## 参照が効かないとき

精密参照は Vibe より優先されます。V5 の部分修正中は精密参照が一時停止し、参照が有効な場合は Turbo から Full に切り替わることがあります。モード、停止表示、消費見込みを確認します。

**次に読む**　[インペイント・ディレクターツール・拡大](image-tools.md) · [生成設定と複数のキャラクター](generation.md) · [ローカルギャラリーと設定の再利用](gallery.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
