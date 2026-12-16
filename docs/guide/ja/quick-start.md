[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/quick-start.md">简体中文</a> · <a href="../zh-TW/quick-start.md">繁體中文</a> · <a href="../en/quick-start.md">English</a> · <strong>日本語</strong> · <a href="../ko/quick-start.md">한국어</a></p>

# インストールと初回生成

まず2枚作ります。1枚目で接続と保存先を確認し、2枚目は原画像から設定を読み込んで天気だけを変えます。

## 1　ダウンロードとインストール

**[リリースを入手](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 環境 | ファイル名の末尾 | 使い方 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推奨。現在のユーザー用にインストールします。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 専用フォルダーに展開し、`nai_launcher.exe` を起動します。 |
| macOS 13.5 以降、Apple シリコン・Intel | `_macOS_3.0.0_Portable.zip` | アプリケーションへ移動。更新時は終了して Finder で置き換えます。 |

更新前に[バックアップ手順](faq.md)を確認してください。初回の起動時に警告が出たら配布元とチェックサムを確認します。

## 2　画像生成サービスに接続

- **NovelAI**　アカウントでログインするか、アカウント設定で Persistent Token を発行し、ログイン画面に貼り付けます。チャットや画像にトークンを載せないでください。

- **互換サービス**　提供元の URL と認証情報を使います。公式料金の見積もりと実際の請求は異なる場合があります。

- **ゲスト**　ログインを飛ばして[タグ百科](tags-wiki.md)や[ギャラリー](gallery.md)を試せます。オンライン生成の前にログインします。

## 3　雨の夜の駅を描く

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/readme/en/hero-dark.webp">
  <img src="../../../docs/images/readme/en/hero.webp" alt="画像生成と無限キャンバス" width="100%">
</picture>

**1.** 生成画面の左上で利用可能な V5 または V4.5 と既定のサイズ、枚数1を選びます。下の行を基本プロンプトに貼り、人物欄は空にします。

~~~text
train station, night, rain, empty platform, streetlight, reflection, wide shot
~~~

**2.** 生成ボタンの周りで消費見込みと残量を確認して生成します。中央に結果が出たら右の履歴から大きく表示します。

**3.** 設定の保存先を確認し、ローカルギャラリーで原画像を開きます。設定を再利用し、`rain` を `snow` に変え、見積もりを確認して生成。スクリーンショットには通常設定が残りません。

## 生成前に試せる3つの操作

ゲストで少数の画像を追加し、日付検索と2枚比較を試します。百科で `train station` を引き、ホーム、反射、ベンチの語をブロックに保存。挿入して固定とランダムを切り替えます。ここまで生成は不要です。

## 小さな実習

最初は無人の停留所と黄色い上着で、モデル、寸法、1枚の見積を記録。今日の日付で原画を探し右欄でシードを照合して生成画面へ。文を忘れても戻れる道を作ります。

[創作実験室](../../lab/ja/README.md) · [08 カメラ](../../lab/ja/08-camera.md) · [10 配色](../../lab/ja/10-palette.md)

**次に読む**　[生成設定と複数のキャラクター](generation.md) · [ローカルギャラリーと設定の再利用](gallery.md) · [料金・バックアップ・トラブル対処](faq.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
