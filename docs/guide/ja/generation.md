[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/generation.md">简体中文</a> · <a href="../zh-TW/generation.md">繁體中文</a> · <a href="../en/generation.md">English</a> · <strong>日本語</strong> · <a href="../ko/generation.md">한국어</a></p>

# 生成設定と複数のキャラクター

駅のホームで、左に赤いコートの人物、右に青い傘を持つ人物を描きます。まず配置を決め、それから服装を調整します。

## 共通の背景と人物を分ける

**1.** **基本プロンプト**　人数、場所、時間、構図、画風を書きます。左右に余白を取れる横長のサイズを選びます。

~~~text
2girls, train station, rainy night, full body, wide shot
~~~

**2.** 人物を2人追加し、それぞれの欄に特徴を書きます。位置を AI 選択からカスタムに切り替え、配置パネルで2人を左右にドラッグします。グリッドでは各マスの中央に揃います。

~~~text
girl, short black hair, red coat, hands in pockets
girl, long brown hair, holding blue umbrella, white jacket
~~~

**3.** 全体で避けたい `text, watermark` などは除外欄に、人物ごとの指定は該当する人物欄に書きます。1枚試し、色移り、重なり、左右を確認します。

<p align="center"><sub>下はアシスタントの配置プレビューです。手動配置は生成画面の配置パネルで行います。</sub></p>

<a href="../../../docs/images/readme/en/agent-card-position.webp"><img src="../../../docs/images/readme/en/agent-card-position.webp" alt="アシスタントの人物配置プレビュー" width="440"></a>

## 比較する項目を1つに絞る

- **シード**　良い結果のシードを固定し、モデル・サイズ・サンプラーを変えずに1語だけ変更します。シードが同じでも構図は変わることがあります。

- **重み**　`red coat` を選び Alt とホイールで微調整します。両方が赤くなるなら共通欄の色指定を確認するか、人物参照を試します。

- **サイズ・ステップ・枚数**　既定のステップで1枚から試します。サイズで構図や枚数上限が変わります。ステップ数・参照・枚数を変えたら V5 バッテリーと Anlas を再確認します。

## 人物欄で小物を配置する

俯瞰の木の机と窓の光を共通欄に書きます。種類を「その他」にして左下に `open book`、右上に `cup of coffee` を置き、入れ替えて影を比べます。位置は目安です。間隔を厳密に決めるならラフを元画像にします。

## 小さな実習

赤い服と青い傘の下書きを保存し、位置だけ交換。色が人物に付いていくか元の場所に残るか確認。両方が傘を持つなら人物欄の前に共通部の動作を調べます。

[創作実験室](../../lab/ja/README.md) · [14 二人の距離](../../lab/ja/14-distance.md) · [15 同一性](../../lab/ja/15-continuity.md)

**次に読む**　[入力補完とタグ百科](tags-wiki.md) · [画像からの生成、Vibe、精密参照](references.md) · [無限キャンバスと履歴](canvas.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
