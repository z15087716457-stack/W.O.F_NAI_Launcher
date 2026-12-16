[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/faq.md">简体中文</a> · <a href="../zh-TW/faq.md">繁體中文</a> · <a href="../en/faq.md">English</a> · <strong>日本語</strong> · <a href="../ko/faq.md">한국어</a></p>

# 料金・バックアップ・トラブル対処

## 更新前に何を保存する？

**1.** 保存してトレイからも終了します。Windows はプログラム横にある次のフォルダーを別の場所にコピーします。macOS はユーザーの Library 内の Application Support にあるアプリデータを保存します。

~~~text
user-data/
agent-data/
text-agent-data/
writing-studio-data/
~~~

**2.** 独自の画像フォルダー、外部原稿、ワークスペース、メディアも別に保存します。複製した原画像と章が開けることを確認します。旧版のアンインストール前は特にバックアップを残します。

**3.** 旧ライブラリは初回に索引を保存してから v12 に移行します。旧版で読めない場合に備え、同じ時点のデータベース、素材、原稿を保持します。

## パッケージと更新方法は？

**[リリースを入手](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 環境 | ファイル名の末尾 | 使い方 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推奨。現在のユーザー用にインストールします。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 専用フォルダーに展開し、`nai_launcher.exe` を起動します。 |
| macOS 13.5 以降、Apple シリコン・Intel | `_macOS_3.0.0_Portable.zip` | アプリケーションへ移動。更新時は終了して Finder で置き換えます。 |

Windows インストール版と 2.2.4 以降のポータブル版はアプリ内更新に対応します。古いポータブル版はデータを残して手動で更新します。旧フォルダーの移行はバックアップ設定でパスを確認します。Mac は終了後に Finder で入れ替えます。

Windows で発行元不明の表示が出る場合があります。Mac 版は Apple 未公証です。配布元、版、ファイル名と公開 SHA-256 を確認し、一致しなければ中止します。

## 料金や枚数が変わるのは？

モデル、解像度、ステップ、枚数、参照の変換を確認します。サイズにより枚数の上限が変わります。V5 の残量と Anlas への切り替えに注意します。互換サービス、翻訳、アシスタントは別料金の場合があります。ローカル拡大や検索は Anlas 不要です。

<a href="../../../docs/images/readme/en/stats.webp"><img src="../../../docs/images/readme/en/stats.webp" alt="利用状況の統計" width="100%"></a>

## ログインや生成が進まないときは？

対象のサービスのアカウント、接続先、通信を確認します。タイムアウト後は履歴と利用量を見て再試行します。生成時には文章と有効な画像、検索時には検索語、外部モデルには共有した資料が送られます。

[GitHub Issues](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues) にバージョン、OS、導入方法、再現手順、機密を除いたエラーを書きます。トークン、鍵、個人のパス、未公開の作品は伏せてください。

**次に読む**　[インストールと初回生成](quick-start.md) · [ローカルギャラリーと設定の再利用](gallery.md) · [画像アシスタント NAI Agent](nai-agent.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
