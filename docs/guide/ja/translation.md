[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <strong>日本語</strong> · <a href="../ko/translation.md">한국어</a></p>

# プロンプト翻訳

英語の原文のそばに訳を表示します。生成とコピーには原文が使われます。単語だけならオフラインの百科でも調べられます。

## 翻訳の設定

**1.** モデルと API の設定で接続先と認証情報を登録し、テキストモデルを選びます。起動済みのローカル Ollama にも接続できます。

**2.** 機能の割り当てでプロンプト翻訳にモデルを指定します。タグと百科の翻訳は別設定です。外部サービスには翻訳対象が送信され、契約に応じて課金されます。

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="モデルの割り当て" width="100%"></a>

## 2種類の表示を試す

- **軽量翻訳**　ツールバーで選び、`rain, warm light, wet pavement` を翻訳。`warm` を `cold` に変え、印が出たら追加・変更分だけを再翻訳します。他の訳は残ります。

- **翻訳ブロック**　翻訳メニューで切り替え、訳をクリックして双方向の編集画面を開きます。英語に戻したら固有名詞、数字、重みを確かめて適用。中クリックで原文と訳を切り替えます。

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="プロンプト翻訳" width="100%"></a>

自動補完翻訳は初期状態でオフです。オンにすると入力後にキャッシュを調べ、変更分を訳します。作家名の誤訳は分類・別名・用語集を、無応答は機能の割り当てと接続エラーを確認します。

## 重み付きの古い文を読み解く

例として `1.2::warm light, window light::` を訳し、数値と区切りを原文で確認します。2語目だけ替えて再翻訳。一般名詞と同名の作家は百科で分類を確認し、綴りを残します。

## 小さな実習

「ガラスの中の人を見る」を窓の向こうの他人と本人の反射に分けて翻訳。人数、視線、ガラスのどちら側かを確認してから重みを調整します。

[創作実験室](../../lab/ja/README.md) · [06 世界くじ](../../lab/ja/06-world-draw.md) · [08 カメラ](../../lab/ja/08-camera.md)

**次に読む**　[入力補完とタグ百科](tags-wiki.md) · [プロンプトブロック](blocks.md) · [画像アシスタント NAI Agent](nai-agent.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
