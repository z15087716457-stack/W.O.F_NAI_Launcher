[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)

<p align="center"><a href="../zh-CN/nai-agent.md">简体中文</a> · <a href="../zh-TW/nai-agent.md">繁體中文</a> · <a href="../en/nai-agent.md">English</a> · <strong>日本語</strong> · <a href="../ko/nai-agent.md">한국어</a></p>

# 画像アシスタント NAI Agent

NAI Agent は生成画面の画像アシスタントです。3.0 は Pi 1.9.0 を内蔵しています。まず読み取り専用で分析し、次に修正案を確認します。

## モデルと権限を選ぶ

**1.** モデル設定にツール呼び出し対応のモデルを追加します。画像を見せるには画像入力対応も必要です。画像生成用の NovelAI とは契約と料金が別です。

**2.** 生成または画風探索から NAI Agent を開き、下部でモデルと読み取り専用を選びます。画像をドラッグするか @ で添付し、光に影響する3語の分析だけを頼みます。

<a href="../../../docs/images/readme/en/gen-agent.webp"><img src="../../../docs/images/readme/en/gen-agent.webp" alt="キャンバス横の画像アシスタント" width="100%"></a>

## 変更点を見てから実行

> 人物、作家タグ、構図はそのままで、朝・昼・夕方の光をプロンプトセットにまとめて。まだ生成しないで。

**1.** 確認モードで上の依頼を送ります。人物・除外語・照明を確認して1案取り込みます。モデルと参照は引き継がれるので別途確認します。

**2.** 長文は人物、環境、光の一時ブロックに分けてもらいます。差分カードで削除、重み、対象人物を確認します。相談だけなら読み取り専用に戻します。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-promptset.webp"><img src="../../../docs/images/readme/en/agent-card-promptset.webp" alt="プロンプトセット" width="100%"></a><br><sub>プロンプトセット</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-diff.webp"><img src="../../../docs/images/readme/en/agent-card-diff.webp" alt="プロンプトの差分" width="100%"></a><br><sub>プロンプトの差分</sub></td>
  </tr>
</table>

取り込みはプロンプトをエディターに送ります。各場面の生成ボタンはその場面の1枚をリクエストします。指定した案だけ修正して版の印を確認できます。再利用にはメニューから順番ブロックとして保存します。

## 料金とツールの範囲

自動では通常の作業変更が行え、フル権限ではファイルやコマンドも実行できます。生成やクラウド画像処理は毎回、料金カードで操作・枚数・残高・見積もりを確認します。0 の場合も確認が必要です。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-gate.webp"><img src="../../../docs/images/readme/en/agent-card-gate.webp" alt="実行の確認" width="100%"></a><br><sub>実行の確認</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-images.webp"><img src="../../../docs/images/readme/en/agent-card-images.webp" alt="生成結果" width="100%"></a><br><sub>生成結果</sub></td>
  </tr>
</table>

/ でコマンドとスキルを確認し、長い会話は `/compact` で圧縮します。MCP は設定で追加します。外部エージェントや Krita の利用時は連携範囲を確認します。外部から下書きを用意し、生成は Studio で実行します。

## 比較できる講評を頼む

> この2枚の見える違い、原因の候補、好みの問題を分けて。別々に確かめられる改善案を3つ挙げ、生成不要の方法から始めて。

先にトリミングと背景色の変更を試し、必要な場所だけ描き直します。確認手順は自作 Skill として残せます。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-ask.webp"><img src="../../../docs/images/readme/en/agent-card-ask.webp" alt="確認の質問" width="100%"></a><br><sub>確認の質問</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-settings.webp"><img src="../../../docs/images/readme/en/agent-card-settings.webp" alt="設定変更の確認" width="100%"></a><br><sub>設定変更の確認</sub></td>
  </tr>
</table>

## 小さな実習

人物と青い傘を守り、駅を広く見せる2案と削除語、失う細部を読み取り専用で依頼。1案を差分にし、人物語が変われば範囲を狭めます。

[創作実験室](../../lab/ja/README.md) · [26 美術監督](../../lab/ja/26-direction.md) · [29 絵コンテ](../../lab/ja/29-storyboard.md)

**次に読む**　[プロンプトブロック](blocks.md) · [ローカル意味検索と類似画像検索](rag.md) · [料金・バックアップ・トラブル対処](faq.md)

---

[ホーム](../../../README.ja.md)　/　[チュートリアル一覧](README.md)
