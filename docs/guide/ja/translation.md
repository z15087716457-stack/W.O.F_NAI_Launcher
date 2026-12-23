[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <strong>日本語</strong> · <a href="../ko/translation.md">한국어</a></p>

# プロンプト翻訳

英語の原文のそばに訳を表示します。生成とコピーには原文が使われます。単語だけならオフラインの百科でも調べられます。

## 軽量翻訳

軽量翻訳は初期設定でオンです。タグに完全一致したローカルの訳語を下に表示します。翻訳アイコンで表示を切り替えられます。翻訳ブロックでは引き続きモデル翻訳と双方向編集が使えます。

`1girl, 1.2::blue eyes::, long hair` と入力します。`blue eyes` と `blue_eyes` は同じタグです。日本語の訳語が端末に保存されていない場合は原文だけを表示し、モデルには送信しません。

## 翻訳ブロック用のモデルを設定する

**1.** モデルと API の設定で接続先と認証情報を登録し、テキストモデルを選びます。起動済みのローカル Ollama にも接続できます。

**2.** 機能の割り当てでプロンプト翻訳にモデルを指定します。タグと百科の翻訳は別設定です。外部サービスには翻訳対象が送信され、契約に応じて課金されます。

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="モデルの割り当て" width="100%"></a>

## 翻訳ブロックの使い方

- **翻訳ブロック**　翻訳メニューで切り替え、訳をクリックして双方向の編集画面を開きます。英語に戻したら固有名詞、数字、重みを確かめて適用。中クリックで原文と訳を切り替えます。

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="プロンプト翻訳" width="100%"></a>

画像は旧バージョンの画面です。文脈を含めて文章を訳す場合は翻訳ブロックに切り替えてください。

**次に読む**　[入力補完とタグ百科](tags-wiki.md) · [プロンプトブロック](blocks.md) · [画像アシスタント NAI Agent](nai-agent.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
