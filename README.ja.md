<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.en-US.md">English</a> ·
  <strong>日本語</strong> ·
  <a href="README.ko.md">한국어</a>
</p>

<h1 align="center">NovelAI 画像生成ランチャー</h1>

<h3 align="center">一枚の絵から、一冊の本へ。物語を遊べる冒険に</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89&color=2f80ed" alt="ダウンロード"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E8%A1%A8%E7%A4%BA%E8%A8%80%E8%AA%9E-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="5 つの表示言語">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center"><a href="#install"><b>3.5 をダウンロード</b></a>　·　<a href="#start"><b>初めての生成</b></a>　·　<a href="#ideas"><b>できること</b></a>　·　<a href="#guide"><b>ガイド一覧</b></a>　·　<a href="CHANGELOG.md#350---2027-01-01"><b>更新履歴</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>不具合の報告</b></a></p>

**W.O.F NAI Studio** は Windows と macOS で NovelAI の画像生成を使える非公式アプリです。左でプロンプトやモデル、参照画像を設定し、中央の無限キャンバスで結果を比較。右で履歴をたどれます。よく使うキャラや画風はブロックにして次回も使えます。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="画像生成と無限キャンバス" width="100%">
</picture>

> 非公式プロジェクトであり、NovelAI とは関係ありません。ご自身の NovelAI アカウントを使用し、[NovelAI 利用規約](https://novelai.net/terms)を遵守してください。

<a id="install"></a>

## ダウンロード

[リリースページ](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)からお使いの環境に合うファイルを選べます。

| ファイル | 向いている方 |
| --- | --- |
| `WOF_NAI_Studio_Windows_3.5.0_Setup.exe` | **ほとんどの Windows ユーザーにおすすめ。** 管理者権限不要でユーザーフォルダにインストールされ、スタートメニューとデスクトップのショートカットを作成します。 |
| `WOF_NAI_Studio_Windows_3.5.0_Portable.zip` | 任意のフォルダや USB メモリで持ち運びたい場合。展開して `nai_launcher.exe` を実行します。 |
| `WOF_NAI_Studio_macOS_3.5.0_Portable.zip` | macOS 13.5 以降の Apple シリコン / Intel Mac 対応ユニバーサル版。 |

Windows はどちらもアプリ内で更新できます。Mac は解凍後に「アプリケーション」へ移し、更新時は終了して Finder で置き換えます。事前に[アプリのデータ、外部の画像や原稿をバックアップ](docs/guide/ja/faq.md)してください。

> **初回起動**　Windows インストーラーは未署名、Mac 版は Apple 未公証です。警告が出たら配布元とリリースページの SHA-256 チェックサムを確認してください。

<a id="new"></a>

## 3.5 の新機能

**サイドバーのアシスタント**　タグを調べてからプロンプトを直すように頼んでみましょう。作業中は直近の手順が見えます。返信の上の所要時間をクリックすると、検索結果や参照画像、途中の返信を振り返れます。上にスクロールしても読んでいる位置がずれません。

**プロンプトとキャラクターの配置**　追加と削除を別々の行で確認し、変更後の全文をコピーできます。直近の個別編集を取り消した後、下書きに変更がなければやり直せます。キャラクターの位置も変更前と変更後で切り替えて比較できます。

**新しい 4 つの視点**　「海面の下」では防潮堤から海面下 680 メートルの旧市街の屋上へ。「温床」では花冠がゆっくりと開き、数秒後にその鼓動が足元に届きます。2 つの視点を持つ背景は合計 13 種になりました。

> **残したい画風探索の画像は更新前に保存してください。** 更新後の初回を含め、起動するたびに前回「いいね」を付けなかった探索画像を削除します。「いいね」した画像、好みの学習記録、ギャラリーに保存した画像は残ります。

<a id="stories"></a>

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="物語工房" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="本棚" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/ja/writing.md">物語工房</a></b><br>手元の Markdown 原稿を開き、あらすじや設定を整理。執筆担当に続きを頼み、資料担当に過去の記述を調べてもらえます。変更は章ごとに比較して選べます。</td>
    <td valign="top"><b><a href="docs/guide/ja/writing.md">本棚</a></b><br>選んだ本だけ本棚に置き、改稿中も前の版を読めます。読書位置としおりは本ごとに保存。用紙は6種類で、原稿は TXT と EPUB に書き出せます。</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="ゲーム工房" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="ゲームライブラリ" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/ja/games.md">ゲーム工房</a></b><br>物語のマップで場面、選択肢、結末をつなぎ、条件と結果を設定。足りない背景や立ち絵は美術依頼を出して、キャンバスやギャラリーから納品できます。</td>
    <td valign="top"><b><a href="docs/guide/ja/games.md">ゲームライブラリ</a></b><br>キャラカードや自作の導入から NovelAI または Pi の進行で遊べます。立ち絵、表情、音楽、効果音は物語に合わせて変更。セーブから分岐して元の結末も残せます。</td>
  </tr>
</table>

<sub>画面内の残高、プロンプト、会話はデモ用です。一部の画面は旧バージョンのものです。</sub>

**テストと共有**　複製で試遊でき、作成済みの分岐はオフラインでも遊べます。配布用パッケージと編集用プロジェクトは別です。Windows では [wof-game/1 形式](tool/game_workshop/README.md)の入出力に対応。信頼できるものだけを開いてください。

[執筆と読書](docs/guide/ja/writing.md) · [ゲーム制作とテスト](docs/guide/ja/games.md) · [更新履歴](CHANGELOG.md#350---2027-01-01)

<a id="start"></a>

## 画像生成の 3 ステップ

1. **ログイン**　NovelAI アカウント、API トークン、互換サービスを利用できます。ゲストでも手元の絵やタグを閲覧できます。
2. **生成**　左でモデルを選びプロンプトを入力。消費の目安を確認して「生成」か `Ctrl+Enter` で実行すると、中央の無限キャンバスにまとまって並びます。
3. **続きを描く**　作家の組み合わせやキャラ設定はブロックに保存。生成情報の残る原画をギャラリーで開いて設定を再利用すれば、その絵から続きを描けます。

詳しい手順は [クイックスタート](docs/guide/ja/quick-start.md) を参照してください。

<a id="ideas"></a>

## できること

[ブロック](#mixes) · [画風探索](#styles) · [絵師検索](#codex) · [アシスタント](#assistant) · [ギャラリー](#archive) · [画像編集](#editing)

<a id="images"></a>

### 文章から描く、複数の人物を配置する

**場面を描く**　数文字で[タグや作例](docs/guide/ja/tags-wiki.md)を探せて、長いプロンプトにも[対訳](docs/guide/ja/translation.md)を表示できます。雨のバス停なら[人物ごとに外見、動作、位置を指定](docs/guide/ja/generation.md)して、左で傘を差す人と右から駆け込む人を描けます。

**モデルと消費量**　V5 や V4.5 などに対応。サイズ、枚数、ステップ数に応じて見積もりが変わります。V5 のバッテリー残量が少なくなると通知し、Anlas に切り替える前に確認できます。実際の請求はサービス側で決まります。

### 無限キャンバス、折りたためるサイドバー、27 種類の動く背景

<img src="docs/images/readme/en/channel-themes.webp" alt="27 種のキャンバス背景テーマ一覧" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="左右折りたたみとフロスト浮島ドック"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="キャンバス表示設定"></td>
  </tr>
  <tr>
    <td>
      <b>サイドバーを畳む</b><br>左右のパネルを端までドラッグすると絵を広く見渡せます。左でモデル変更、シード固定、生成ができ、右には直近の 4 枚が並びます。
    </td>
    <td>
      <b>27 種類の動く背景</b><br>リアルタイム描画の風景 22 種と文字アート 5 種から選べます。起動時にランダムに切り替えたり、パネルの透明度を変えたりできます。
    </td>
  </tr>
</table>

**並べて選ぶ**　[無限キャンバス](docs/guide/ja/canvas.md)にお気に入りを固定して新しい絵を横に並べます。引いて全体の配色を、寄って目元や髪の細部を比べられます。

生成結果は無限キャンバス上に整理されます（ホイールで移動、`Ctrl+ホイール` で拡大縮小、WASD 移動、Space 長押しでインペイント元画像と比較）。→ [キャンバスガイド](docs/guide/ja/canvas.md)

<a id="mixes"></a>

### プロンプトブロックを作って繰り返し使う

<img src="docs/images/readme/en/blocks-library.webp" alt="ブロックライブラリ" width="100%">

作家、衣装、キャラ設定、定番の文を別々に保存。3.0 では抽選の設定ごとブロックを入れるほか、文章だけを挿入して好きな箇所を直せます。

- **固定**　髪型、瞳の色、小さな髪留めを毎回入れます。
- **順番**　リクエストごとに次の衣装へ。同時に生成した数枚なら同じ衣装で描き方を比べられます。
- **ランダム**　数や出現確率を決めて背景、天気、小物を抽選。街並みが気に入ったらそこだけ固定して天気を替えられます。

**画風も丸ごと保存。** 除外する語や生成設定、複数の見本を一緒に保存できます。長い文は一時ブロックで分けて編集や比較をしてから別名で保存できます。

**こんな使い方も**

- **一人に何着も、同じ一着を何人にも。** 同じ子にスタジャン、ドレス、大きなレインコートを着せれば衣装集に。逆に、うちの子たち全員におそろいのエプロンを着せて並べると、喫茶店の壁に飾るスタッフ紹介写真のようです。
- **旅の写真に、ときどき飛び入り。** 朝は花市場、昼は海辺、夜は電車。行き先は決まっていても天気はランダムで、たまに茶トラの猫が写り込みます。もしその猫が彼女について終電に乗り込んだら、続きが気になりませんか。
- **物語の始まりをくじ引きで。** 職業、場所、行動を一つずつ引いたら「騎士」「深夜のコンビニ」「おでんを選ぶ」。鉄のこてをはめたままトングで大根をつかもうとする姿が目に浮かびます。

→ [プロンプトブロック](docs/guide/ja/blocks.md)

<a id="styles"></a>

### 画風探索

気に入った絵師の組み合わせでシリーズを描いたり、同じキャラクターをいろいろな画風で見比べたりできます。

- 「好みのライブラリ」を選び、作家ブロックと必要な画風タグを追加します。「画像設定」で決めた場面は複数のライブラリで共有できます。
- まずは「自動」で始めます。組み合わせを広げたいときは「探索」、好みの方向で微調整するときは「絞り込み」に切り替えます。
- 消費の目安を確認し、Enter で 1 枚生成します。気に入ったら L を押し、そうでなければ「好みでない」を選びます。迷ったときにスキップしても評価には影響しません。
- スペースキーを押している間は直前に「好き」を付けた画像と比較できます。R でレシピを表示し、S でローカルギャラリーに保存します。

**こんな使い方も**

- **同じ海辺の絵が、こんなに変わる。** 浜辺に座る女の子。淡い水彩なら旅の日記の一ページ、太い線と鮮やかな色なら夏の炭酸飲料の広告。深い青と紫を塗り重ねると、今度はアルバムのジャケットのようです。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄緑の遺跡と小さな人" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="紺の水辺と白い服" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="ピンクと大胆な遠近" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio 収録の画風サンプル</sub></p>

→ [画風探索と選抜](docs/guide/ja/style-explore.md)

<a id="codex"></a>

### 法典図鑑と Tag リレー

<img src="docs/images/readme/en/online-codex.webp" alt="オンラインギャラリー・法典図鑑" width="100%">

オンラインギャラリーの**法典図鑑**には、作家ごとの作例、組み合わせ、光や構図の資料があります。好きな線と色を別々の作家から選び、タグの強さを変えられます。

- **絵師ごとの詳細**　モデル別の作例やよく使われる重み、V5 の再現度評価を確認し、似た絵師やその絵師を含む組み合わせを探せます。
- **Tag リレー**　絵師やタグを集めて重みと順番を調整し、重複を除けます。NAI と SD の書式を切り替え、プロンプトの置換や追記、ブロックへの保存ができます。

→ [法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md)

### 軽量翻訳・タグ拡張・タグ百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="プロンプト対訳表示"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="タグ拡張"></td>
  </tr>
  <tr>
    <td>
      <b>プロンプト翻訳</b><br>軽量翻訳は初期設定でオンです。タグに完全一致したローカルの訳語を下に表示します。翻訳アイコンで表示を切り替えられます。翻訳ブロックでは引き続きモデル翻訳と双方向編集が使えます。 → <a href="docs/guide/ja/translation.md">ガイド</a>
    </td>
    <td>
      <b>入力補完と関連タグ</b><br>入力中に意味や綴りの候補が出ます。<code>Ctrl+クリック</code>で検索、<code>Ctrl+ドラッグ</code>でよく一緒に使われるタグを確認。Mac では <code>⌘</code> を使います。 → <a href="docs/guide/ja/tags-wiki.md">ガイド</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="タグ百科" width="100%">

**タグ百科**　似たタグの違いが気になったら、内蔵の Danbooru Wiki で意味やよくある組み合わせをオフラインで確認できます。必要なときだけ例を読み込み、使いたいタグをブロックに追加できます。

### ローカル意味検索（RAG）と類似画像検索

<img src="docs/images/readme/en/settings-rag.webp" alt="意味検索設定" width="100%">

オプションの EmbeddingGemma 2 がタグ、百科、ブロック、ギャラリーの索引を端末上に作ります。「雨上がりの街」から英語タグ、以前保存したブロック、過去の絵を探せます。助手も索引のある資料を横断検索できます。

**昔の絵を探す**　ファイル名を忘れても、「夜、明かりのついたコンビニ」という言葉やチャットに残った小さな画像から[似た絵を検索](docs/guide/ja/rag.md)できます。元画像に生成情報があれば、[設定を再利用](docs/guide/ja/gallery.md)して続きを描けます。

<a id="assistant"></a>

### 画像アシスタント NAI Agent

<table>
  <tr>
    <td width="50%"><img src="docs/images/studio/agent-ja-tools.png" alt="タグ検索中のサイドバー" width="100%"></td>
    <td width="50%"><img src="docs/images/studio/agent-ja-reply.png" alt="所要時間と最終回答" width="100%"></td>
  </tr>
</table>

<sub>3.5 のサイドバーに同じ会話例を表示しています。左はタグの検索中、右は回答後です。</sub>

画像生成と画風探索で **NAI Agent** を開けます。内蔵の Pi 1.12.0 と自分で設定したモデルでプロンプトの修正、タグ検索、ブロック分割、画像整理や参照の準備を頼めます。

- **作業を振り返る**　CodeMode は呼び出し予定と実行結果を区別します。所要時間をクリックして履歴を開き、各ツールを選ぶと詳細を確認できます。
- **変更の確認**　差分カードで語の変更、配置カードでキャラの位置を確認。画像を一括整理する前に対象を確認できます。
- **権限と料金**　読み取り専用、確認、自動、フル権限の4段階。助手が画像生成やクラウド処理を行う際は見積もりがゼロでも毎回料金カードの承認が必要です。
- **プロンプトセット**　衣装、表情、絵コンテを複数提案し、案ごとに入力文、人物位置、設定を編集できます。取り込みは入力文を反映し、各案の生成ボタンは1枚を生成します。
- **長い会話と拡張機能**　長い会話でも過去のメッセージに移動できます。Skill、MCP サーバー、CodeMode に対応します。

**間の一枚を考える**　駅に駆け込む女の子と、終電に乗った姿。どれほど急いでいたかを伝える一枚を [NAI Agent](docs/guide/ja/nai-agent.md) に相談し、プロンプトにできます。ベンチに忘れた傘から、まだ水が滴っている。そんな一枚でも伝わります。

**小説やゲームにする**　傘を拾ったのは誰でしょう。[物語工房](docs/guide/ja/writing.md)で続きを書いて自分の本棚で読めます。駅の背景と立ち絵を[ゲーム工房](docs/guide/ja/games.md)に入れ、会話と音を添えれば、持ち主を探すか、駅員に傘を預けるかをプレイヤーに選んでもらえます。

<sub>AI アシスタントには別途モデルサービスの設定が必要で、料金は利用先によります。</sub>

→ [NAI Agent ガイド](docs/guide/ja/nai-agent.md)

<a id="archive"></a>

### ローカルギャラリーとオンラインギャラリー

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="ローカルギャラリー"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="オンラインギャラリー"></td>
  </tr>
</table>

- **ローカルギャラリー**　日付、ファイル名、人物、プロンプトで検索。グリッド、縦組み、等高行を切り替えられます。入れ子のコレクション、2枚比較、スライドショー、削除した画像の復元に対応。閲覧元と保存先は別々に指定できます。
- **時間軸と設定の再利用**　右側の目盛りを年月から時刻まで拡大。プレビューから原画へ移り、モデル、入力文、シードを呼び戻せます。生成情報がなければ再利用できない理由が表示されます。
- **オンラインギャラリー**　ネイティブ**法典図鑑**に加え、**AI TAG・Danbooru・Safebooru・Gelbooru** に対応。複数画像作品のページ別メタデータ読み取り、ランキング、お気に入り作者、ブラックリスト、生成ページ送信を備えます。

→ [ギャラリーガイド](docs/guide/ja/gallery.md)

<a id="editing"></a>

### 参照画像・ディレクターツール・インペイント・拡大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="インペイントエディタ"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="アップスケール"></td>
  </tr>
</table>

**好きな部分を残す**　[参照画像](docs/guide/ja/references.md)でキャラの顔立ちを保ったり、手だけを描き直したりできます。縦絵の[左右を描き足して壁紙にしたり、背景を抜いて立ち絵にしたり](docs/guide/ja/image-tools.md)もできます。

- **画像からの生成と参照**　ラフで構図を指定。V4 と V4.5 は Vibe で色や筆づかいを、V4.5 と V5 は精密参照で人物や画風を参照できます。V5 は人物と衣装を別々に指定できます。
- **ディレクターツール**　背景除去、線画抽出、クリーンアップ、スケッチ化、着彩、表情修正、ローカルのピクセル整列。
- **インペイントエディタ**　ブラシ、スマート自動選択、選択範囲、クローンスタンプ、レイヤー完備のフルスクリーン編集からそのまま「適用して生成」。
- **拡大**　NovelAI のクラウド2倍拡大と、ローカルの Real-ESRGAN に対応。対応する Windows では RTX Video と SeedVR2 も選べます。ローカル処理は Anlas を消費しません。

併用時は精密参照が Vibe より優先されます。V5 のインペイント中は精密参照が一時停止します。

→ [画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) · [画像ツールガイド](docs/guide/ja/image-tools.md)

<a id="desktop"></a>

### その他の機能

- **モデル**　V1〜V4.5 と V5 に対応。背景と各キャラクターのプロンプトを分け、立ち位置を決められます。対応モデルでは背景が透明な立ち絵も作れます。
- **画像生成の下書き**　初期設定では直近 7 日間のバックアップを新しい順に最大 50 件保存します。ストレージ設定で容量の確認と整理ができます。
- **独立リソース小窓**　ローカルギャラリー・ブロック・Vibe・精密参照を別窓で最前面固定、ワンクリック復帰、ドラッグ＆ドロップ対応。
- **創作統計**　カレンダーからその日の絵を振り返り、よく使う絵師やモデル、Anlas 消費を確認できます。執筆と冒険は別々に集計されます。日別推移の確認や CSV 出力に加え、一年の記録を蔵書票にもできます。
- **外部アシスタントと Krita**　設定の連携画面から引き継ぎ用の説明をコピーできます。外部アシスタントに一つのプロジェクトを任せたり、複数の作業領域をまたいで資料を調べ、生成用の下書きを作ってもらったりできます。画像生成は自分で Studio から開始します。Krita 連携は個別に設定できます。
- **デスクトップ快適機能**　80%–150% 統一 UI スケーリング、Windows 自動起動・旧フォルダ移行、`F1` ショートカット編集、5 言語 UI、ライト／ダークテーマ。

## プライバシーとネットワーク

- **端末内での処理**　ローカル画像の閲覧・整理、意味検索の索引作成、ローカル拡大は端末上で行います。一部のツールは初回にモデルや実行環境のダウンロードが必要です。
- **サービスに送信する内容**　オンライン生成ではプロンプト、設定、有効な参照画像を選択したサービスに送ります。外部の翻訳・アシスタントを使う場合、関連する文章や会話、参照した画像が設定先のモデルに送られます。料金は各サービスで別途発生します。
- **その他の通信**　オンラインギャラリー、法典、更新の確認、追加機能のダウンロードにはネット接続が必要です。
- 自動翻訳は初期値オフ。任意の Danbooru オンライン関連タグ検索は該当タグのみ送信し、プロンプト全文は送信しません。

詳しくは [よくある質問](docs/guide/ja/faq.md) をご覧ください。

<a id="guide"></a>

## ガイド一覧

**[全 16 編のガイドを見る](docs/guide/ja/README.md)**

| ガイド | 内容 |
| --- | --- |
| [インストールと初回生成](docs/guide/ja/quick-start.md) | 導入、ログイン、モデルと消費量の確認、原画像の再利用 |
| [生成設定と複数のキャラクター](docs/guide/ja/generation.md) | 背景と人物の書き分け、配置、サイズ、ステップ数、シードの比較 |
| [無限キャンバスと履歴](docs/guide/ja/canvas.md) | バッチの比較、基準画像の固定、パネルの折りたたみ、修正前後の確認 |
| [入力補完とタグ百科](docs/guide/ja/tags-wiki.md) | 別名、共起タグ、用例画像から単語を選ぶ |
| [プロンプト翻訳](docs/guide/ja/translation.md) | ローカルのタグ訳と翻訳ブロック |
| [プロンプトブロック](docs/guide/ja/blocks.md) | 人物を固定し、衣装を順に替え、背景を抽選して画風を保存 |
| [法典図鑑とオンラインギャラリー](docs/guide/ja/codex.md) | 作家の作例を比較し、タグの重みを調整して生成画面へ送る |
| [画風探索](docs/guide/ja/style-explore.md) | 画風の比較、好みに合わせた調整、画像の保存 |
| [画像からの生成、Vibe、精密参照](docs/guide/ja/references.md) | 元画像、画風、人物、衣装のどれを使うか決め、有効な入力を確認 |
| [インペイント・ディレクターツール・拡大](docs/guide/ja/image-tools.md) | マスク、描き足し、線画の抽出、拡大方法の選択 |
| [ローカルギャラリーと設定の再利用](docs/guide/ja/gallery.md) | フォルダーを追加し、日付やタグで検索して設定を読み込む |
| [ローカル意味検索と類似画像検索](docs/guide/ja/rag.md) | 環境を用意し、必要な索引を作って説明文や画像から探す |
| [画像アシスタント NAI Agent](docs/guide/ja/nai-agent.md) | 権限の選択、変更点の確認、複数案の比較 |
| [執筆と本棚](docs/guide/ja/writing.md) | Markdown 原稿の修正、個人用本棚への登録、書き出し |
| [ゲームライブラリと制作](docs/guide/ja/games.md) | ロールプレイを始め、自分の絵で分岐シーンを作る |
| [料金・バックアップ・トラブル対処](docs/guide/ja/faq.md) | 更新、データ移行、利用量の確認、ログインの問題 |

<details>
<summary><b>ソースからビルド</b></summary>

Windows は Windows 10/11 x64、Flutter 3.47.7（`tool/flutter-sdk.json` 参照）、Visual Studio 2022「C++ によるデスクトップ開発」、Git LFS、NuGet CLI が必要です。macOS ユニバーサル版のビルド手順は [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包) を参照してください。

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

パッケージ化は Windows が `scripts/package_windows_release.ps1`、macOS が `scripts/build_macos.sh --release` および `scripts/package_macos_release.sh` です。開発規約は [DEVELOPMENT.md](DEVELOPMENT.md)、更新履歴は [CHANGELOG.md](CHANGELOG.md) を参照してください。

</details>

## 謝辞とライセンス

- 本プロジェクトは [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）からフォークしています。原作者のオープンソース活動に感謝します。本フォークは上流とは独立しており、不具合報告はこのリポジトリの Issues へお願いします。
- macOS 対応・ギャラリー・生成改善などの PR と検証を提供してくださった [Miint-Sunny](https://github.com/Miint-Sunny) 氏に感謝します。
- 画風遺伝のアルゴリズム着想は [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）を参考にした独自の Dart 実装であり、ソースコードは複製していません。
- ネイティブ法典図鑑はコミュニティ管理の QuickTagCloud 法典データを利用しています。すべての整備者に感謝します。
- NAI Agent は [Pi](https://github.com/earendil-works/pi)（MIT）を基盤としています。
- 本プロジェクトは [MIT License](LICENSE) で公開されています。同梱データ・フォント・コンポーネントのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) をご確認ください。
