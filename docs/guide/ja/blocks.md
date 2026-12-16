[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/blocks.md">简体中文</a> · <a href="../zh-TW/blocks.md">繁體中文</a> · <a href="../en/blocks.md">English</a> · <strong>日本語</strong> · <a href="../ko/blocks.md">한국어</a></p>

# プロンプトブロック

ブロックは何度も使えるプロンプトの一部です。雨の通勤風景を題材に、人物を固定し、衣装は順番、背景はランダムにします。

## 3つのブロックを作る

**1.** 該当する `short hair, green eyes` を選び、右クリックで「通勤者」としてブロックに保存します。ライブラリからも作れます。挿入後に固定を選ぶと毎回全項目が入ります。

**2.** 「衣装」を作り、次の3行を貼ります。カンマで分かれる語は `1::…::` で囲むと1項目になります。人物欄に挿入して順番を選びます。

~~~text
1::yellow raincoat, rain boots::
1::white sweater, long skirt::
1::school uniform, blue ribbon::
~~~

**3.** 背景に `train station`、`bus stop`、`crosswalk` を別々に登録し、基本欄に挿入します。ランダム、個数1、確率100%にして展開結果を確認します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-sequential.webp"><img src="../../../docs/images/readme/en/blocks-sequential.webp" alt="順番と次の項目" width="100%"></a><br><sub>順番と次の項目</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-random.webp"><img src="../../../docs/images/readme/en/blocks-random.webp" alt="抽選の設定" width="100%"></a><br><sub>抽選の設定</sub></td>
  </tr>
</table>

## 次の抽選を調整する

- 順番は**リクエスト単位**で進みます。1回で4枚作ると衣装は共通です。矢印で戻り、気に入った項目を固定して背景だけ引き直せます。出現を減らすには確率を下げます。

- ランダムには重みの範囲もあります。抽選はどの語が入るか、重みはその語の強調度を決めます。最初は重みを固定して比較します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-locked.webp"><img src="../../../docs/images/readme/en/blocks-locked.webp" alt="選択項目のロック" width="100%"></a><br><sub>選択項目のロック</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-dock.webp"><img src="../../../docs/images/readme/en/blocks-dock.webp" alt="ブロックサイドバー" width="100%"></a><br><sub>ブロックサイドバー</sub></td>
  </tr>
</table>

## 元を残して画風を保存

一度だけならテキストで挿入します。一時ブロックなら下書きで変更して元と比較・復元できます。作家タグ、除外語、設定を新しい画風ブロックに保存し、画像をドラッグして表紙と作例を並べ替えます。

<a href="../../../docs/images/readme/en/blocks-library.webp"><img src="../../../docs/images/readme/en/blocks-library.webp" alt="作例付きブロック一覧" width="100%"></a>

## 変化の大きさを調節する

例として最小0.6、最頻0.9、最大1.3にします。集中と発散で4回分のプレビューを比較。強い線を時々出すには高い側のばらつきを広げます。高い値が重なる場合はソフトバランスを試します。

<a href="../../../docs/images/readme/en/blocks-rules.webp"><img src="../../../docs/images/readme/en/blocks-rules.webp" alt="重みの分布と抽選例" width="100%"></a>

作家を固定して背景を引き直し、逆も試します。気に入った2案に固定部分と抽選部分をメモして残します。

## 小さな実習

昼と深夜は時間ブロックへ。街灯の点灯と消えた看板は一候補にまとめます。プレビューで矛盾を探し、当たりの展開済み文を残します。

[創作実験室](../../lab/ja/README.md) · [06 世界くじ](../../lab/ja/06-world-draw.md) · [07 低確率](../../lab/ja/07-chance.md)

**次に読む**　[画風探索と選抜](style-explore.md) · [プロンプト翻訳](translation.md) · [画像アシスタント NAI Agent](nai-agent.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
