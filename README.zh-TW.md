<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <strong>繁體中文</strong> ·
  <a href="README.en-US.md">English</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<h1 align="center">NovelAI 生圖啟動器</h1>

<h3 align="center">畫一張圖，寫一本書，做一場可以重來的冒險</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E4%B8%8B%E8%BC%89&color=2f80ed" alt="下載"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E4%BB%8B%E9%9D%A2%E8%AA%9E%E8%A8%80-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="五種介面語言">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center"><a href="#install"><b>下載 3.5</b></a>　·　<a href="#start"><b>生圖三步上手</b></a>　·　<a href="#ideas"><b>能做什麼</b></a>　·　<a href="#guide"><b>教程目錄</b></a>　·　<a href="CHANGELOG.md#350---2027-01-01"><b>更新日誌</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>反饋問題</b></a></p>

**W.O.F NAI Studio** 是 Windows 與 macOS 上的第三方 NovelAI 生圖啟動器。左邊寫提示詞、選模型和參考圖，中間在無限畫布上對比新圖，右邊翻看歷史記錄。常用的角色和畫風可以存成積木，下次直接取用。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="生圖頁和無限畫布" width="100%">
</picture>

> 這是非官方專案，與 NovelAI 無關。請使用你自己的 NovelAI 帳號，並遵守 [NovelAI 服務條款](https://novelai.net/terms)。

<a id="install"></a>

## 下載

在 [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 選擇適合自己電腦的安裝包。

| 檔案 | 適合誰 |
| --- | --- |
| `WOF_NAI_Studio_Windows_3.5.0_Setup.exe` | **大多數 Windows 使用者選這個。** 安裝到目前使用者目錄，不需要系統管理員權限，附開始功能表與桌面捷徑。 |
| `WOF_NAI_Studio_Windows_3.5.0_Portable.zip` | 想放在指定資料夾、隨身碟或多台電腦間隨身攜帶，解壓縮後執行 `nai_launcher.exe`。 |
| `WOF_NAI_Studio_macOS_3.5.0_Portable.zip` | macOS 13.5 及以上的 Apple 晶片與 Intel Mac 通用包。 |

兩種 Windows 版本都支援應用內更新。Mac 版解壓後移入「應用程式」，更新時退出並用 Finder 替換。升級前請備份應用資料、自訂圖庫與外部書稿，詳見[備份與遷移](docs/guide/zh-TW/faq.md)。

> **首次執行**　Windows 安裝包暫未正式簽名，Mac 版暫未經 Apple 公證。釋出頁附有 SHA-256 校驗檔案。如遇系統提示，請先核對下載來源和校驗值。

<a id="new"></a>

## 3.5 新增了什麼

**側欄助手**　請助手先查標籤，再修改提示詞。執行時可以看到最近幾個步驟，完成後點選回覆上方的耗時，就能回顧查過的標籤、參考圖和中途回覆。往上翻閱時，新訊息不會把你拉回底部。

**提示詞與角色**　新增和刪除的文字分行顯示，也可以直接複製修改後的全文。想比較最近一次單項修改？復原後，只要草稿沒有再變動，就能重做。角色位置也能切回原位對照。

**四個新視角**　在《海平面以下》從海堤切換到舊城天台，抬頭看六百八十公尺高處的海。在《溫床》看花冠舒展，等幾秒，腳下的脂海也會隨之起伏。現在有 13 景支援雙視角。

> **升級前請先儲存想保留的探索圖。** 首次升級和之後每次啟動都會清除上次未按喜歡的畫風探索圖。已喜歡的圖片、偏好學習紀錄和另存至圖庫的作品都會保留。

<a id="stories"></a>

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="故事工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="私人書架" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/zh-TW/writing.md">故事工坊</a></b><br>開啟本地 Markdown 書稿，整理大綱和設定。主筆能接著寫，資料員能翻前文查證。多章改稿可以逐章對比，想採用哪幾章由你定。</td>
    <td valign="top"><b><a href="docs/guide/zh-TW/writing.md">私人書架</a></b><br>只把選中的書放上書架，繼續改稿也能讀上一版。閱讀器記住進度和書籤，支援六種紙張。書稿可匯出 TXT 或 EPUB。</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="遊戲工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="遊戲庫" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/zh-TW/games.md">遊戲工坊</a></b><br>在劇情圖上連線場景、選項和結局，給選擇加條件和後果。缺一張背景或立繪，可以發出美術委託，從生圖畫布或圖庫挑圖交稿。</td>
    <td valign="top"><b><a href="docs/guide/zh-TW/games.md">遊戲庫</a></b><br>匯入角色卡或自己寫開場，讓 NovelAI 或 Pi 主持。立繪、表情、音樂和音效能隨劇情變。回到舊存檔換個選擇，原來的結局也能留下。</td>
  </tr>
</table>

<sub>介面截圖使用演示資料，餘額、提示詞與對話僅供示意。部分功能配圖沿用早期版本。</sub>

**試玩和分享**　試玩用的是副本，試著把商店買空也不會影響正式存檔。預先寫好的分支可以離線玩。遊戲包交給玩家，專案檔案留著繼續製作。Windows 版可匯入和匯出 [wof-game/1 專案](tool/game_workshop/README.md)，請只打開來源可信的專案。

[寫作與閱讀](docs/guide/zh-TW/writing.md) · [遊戲製作與試玩](docs/guide/zh-TW/games.md) · [完整更新日誌](CHANGELOG.md#350---2027-01-01)

<a id="start"></a>

## 生圖三步上手

1. **登入**　使用自己的 NovelAI 帳號、API Token 或相容服務。也可以先以遊客身份逛圖庫、查標籤。
2. **生成**　在左側選模型、寫提示詞，核對預計消耗，點「生成」或按 `Ctrl+Enter`。新圖會按批次鋪在中間的無限畫布上。
3. **接著畫**　常用的畫師組合、人物設定可以存成積木。下次在畫廊開啟帶生成資訊的原圖，點「複用參數」，就能從這一張繼續改。

更詳細的步驟見 [快速上手](docs/guide/zh-TW/quick-start.md)。

<a id="ideas"></a>

## 能做什麼

[積木](#mixes) · [畫風探索](#styles) · [查畫師](#codex) · [影像助手](#assistant) · [圖庫](#archive) · [修圖](#editing)

<a id="images"></a>

### 文生圖與多角色構圖

**寫提示詞**　邊寫邊查[標籤和例圖](docs/guide/zh-TW/tags-wiki.md)，整段提示詞也能[逐詞對照翻譯](docs/guide/zh-TW/translation.md)。想畫兩個人在雨夜等車，可以[分開設定兩人的外貌、動作和位置](docs/guide/zh-TW/generation.md)，讓左邊的人撐傘，右邊的人跑來躲雨。

**費用估算**　尺寸、張數或步數變了，預計消耗也會更新。V5 電池快用完時會提醒你，切換到 Anlas 前可以先確認。實際扣費以服務端為準。

### 無限畫布、摺疊側欄和 27 種動態背景

<img src="docs/images/readme/zh/channel-themes.webp" alt="27 景畫布背景主題全景" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="左右欄摺疊與毛玻璃浮島"></td>
    <td width="50%"><img src="docs/images/readme/zh/channel.webp" alt="畫布顯示設定彈層"></td>
  </tr>
  <tr>
    <td>
      <b>摺疊側欄</b><br>把左右欄拖到螢幕邊緣，給畫布騰出空間。左邊的小工具欄能換模型、鎖種子和生成，右邊能看最近 4 張圖。
    </td>
    <td>
      <b>27 種動態背景</b><br>有 22 種即時渲染的場景和 5 種字元畫。可以每次開啟都隨機換一景，也能單獨調側欄的透明度。
    </td>
  </tr>
</table>

**並排挑圖**　在[無限畫布](docs/guide/zh-TW/canvas.md)上釘住最喜歡的一張，新圖出來就放在旁邊比。縮小看整套圖的配色，放大看眼神和髮絲。

生成結果按批次鋪在可無限平移縮放的畫布上（滾輪平移、`Ctrl+滾輪` 縮放、WASD 導覽、按住空白鍵對比局部重繪前原圖）。→ [畫布教學](docs/guide/zh-TW/canvas.md)

<a id="mixes"></a>

### 提示詞積木，寫一次，反覆用

<img src="docs/images/readme/zh/blocks-library.webp" alt="積木庫" width="100%">

畫師、服裝、角色設定和常用詞都能單獨儲存。3.0 可以插入一整塊，保留原來的搭配和抽取方式，也可以只插入普通文字，隨手改幾個詞。

- **固定**　同一個角色的髮型、瞳色、小發夾，每次都帶上。
- **順序**　衣服一套套輪換。比如一次生成四張，四張都穿同一套，下一批再換裝。
- **隨機**　按數量和出現機率抽場景、天氣或小道具。喜歡這次的街景，就鎖住它，只讓天氣繼續變。

**整套畫風也能存。** 一個積木可以帶上負面詞、生圖參數和多張預覽。長提示詞還能拆成臨時塊，單獨修改、對比，喜歡再另存。

**換個玩法**

- **幫一個人挑衣服，也幫一件衣服挑人。** 同一個女孩換上棒球外套、晚禮服和寬大的雨衣，就是一頁換裝圖鑑。反過來，讓筆下的角色都穿上同款圍裙，照片排在一起，就像咖啡店牆上的員工照。
- **旅行照裡藏個小彩蛋。** 行程排好了，早上逛花市，下午去海邊，晚上搭電車。天氣隨機，橘貓偶爾才入鏡。說不定最讓你想畫下一張的，是那隻跟著她搭上末班車的貓。
- **沒靈感時，抽個故事開頭。** 職業、地點和動作各抽一個。「騎士」「深夜的便利商店」「挑關東煮」，光是想像他戴著鐵手套夾蘿蔔，就有畫面了。

→ [提示詞積木](docs/guide/zh-TW/blocks.md)

<a id="styles"></a>

### 畫風探索

找到喜歡的畫風后，用同一套畫師組合畫一整個系列。也可以固定同一個角色，看看他在不同畫風裡是什麼樣。

- 選一個偏好庫，加入畫師積木，視需要補充畫風詞。在「畫面設定」中固定場景。不同偏好庫可以共用同一個場景。
- 從「自動」開始。想多看幾種組合，切到「探索」。想沿著喜歡的方向微調，切到「收斂」。
- 確認預計消耗後，按 Enter 生成一張。喜歡就按 L，不合意就點「不喜歡」。不確定可以略過，略過不計為負面回饋。
- 按住空白鍵對照上次喜歡的圖，按 R 查看配方，按 S 儲存到本機圖庫。

**換個玩法**

- **同一個場景，能畫出幾種味道？** 都是女孩坐在海邊，淡淡的水彩像旅行手帳，鮮明的色塊配上粗線條像夏日汽水廣告，換成濃郁的藍紫色厚塗，又像一張專輯封面。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄荷綠色遺蹟中的小小身影" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="深藍水邊的白裙" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="粉色背景與誇張的透視" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio 內建畫風示例</sub></p>

→ [畫風探索與選育](docs/guide/zh-TW/style-explore.md)

<a id="codex"></a>

### 法典圖鑑與 Tag 中轉站

<img src="docs/images/readme/zh/online-codex.webp" alt="線上畫廊 · 法典圖鑑" width="100%">

線上畫廊裡的**法典圖鑑**收錄了社群整理的單畫師例圖、畫風組合、光影和構圖參考。喜歡一位畫師的線條，又喜歡另一位的配色？兩位可以放在一起試，也能調節各自的比重。

- **單畫師檢視器**　點開畫師就能對比不同模型的例圖，檢視常用權重、V5 還原度評估，找到相似畫師和包含這位畫師的組合。
- **Tag 中轉站**　把喜歡的畫師和標籤放在一起，調權重、換順序、去掉重複項。可以切換 NAI 和 SD 格式，替換或追加到提示詞，也能直接存成積木。

→ [法典圖鑑與線上畫廊](docs/guide/zh-TW/codex.md)

### 輕量翻譯、標籤擴展與標籤百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/translation.webp" alt="提示詞雙語翻譯"></td>
    <td width="50%"><img src="docs/images/readme/zh/tag-expansion.webp" alt="標籤擴展"></td>
  </tr>
  <tr>
    <td>
      <b>提示詞翻譯</b><br>輕量翻譯預設開啟，在標籤下方顯示本機精確比對的譯名。點選翻譯圖示可隱藏或顯示。翻譯塊保留模型翻譯和雙向編輯。 → <a href="docs/guide/zh-TW/translation.md">教程</a>
    </td>
    <td>
      <b>自動補全與關聯標籤</b><br>邊打字邊看釋義和拼寫建議。<code>Ctrl+單擊</code> 查詞，<code>Ctrl+拖選</code> 看經常一起出現的標籤。Mac 上用 <code>⌘</code>。 → <a href="docs/guide/zh-TW/tags-wiki.md">教程</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/zh/wiki.webp" alt="標籤百科" width="100%">

**標籤百科**　不確定兩個相近的詞差在哪兒？內建的 Danbooru Wiki 可以離線查釋義和常見搭配。還可以按需載入例圖，把合適的詞直接加入積木。

### 本地語義檢索（RAG）與以圖搜圖

<img src="docs/images/readme/zh/settings-rag.webp" alt="語義檢索設定" width="100%">

可選的 EmbeddingGemma 2 在本機建立索引。標籤、百科、積木和圖庫可以分開選。比如想畫「雨後的街道」，可以用這句話找英文標籤、常用積木和以前畫過的圖。建好對應索引後，助手也能跨庫搜尋。

**找回以前的畫**　還記得那張「夜裡亮著燈的便利店」嗎？忘了檔名也沒關係，憑這句話或聊天裡的一張縮圖就能[找相似圖](docs/guide/zh-TW/rag.md)。原圖還留著生成資訊的話，點[複用參數](docs/guide/zh-TW/gallery.md)就能接著畫。

<a id="assistant"></a>

### NAI Agent 影像助手

<table>
  <tr>
    <td width="50%"><img src="docs/images/studio/agent-zh_TW-tools.png" alt="查詢標籤時的側欄" width="100%"></td>
    <td width="50%"><img src="docs/images/studio/agent-zh_TW-reply.png" alt="點選耗時可回顧過程" width="100%"></td>
  </tr>
</table>

<sub>3.5 側欄以同一段範例對話呈現。左圖正在查詢標籤，右圖顯示最後的建議。</sub>

在生圖頁和畫風探索頁都能開啟 **NAI Agent**。內建 Pi 1.12.0，連線自己配置的模型後，可以請它改寫提示詞、查標籤、拆分積木、整理圖庫或準備參考圖。

- **查閱過程**　CodeMode 會區分腳本中預計的呼叫與實際執行結果。點選耗時展開整輪紀錄，再點選工具列中的項目即可查看詳細資料。
- **核對改動**　差異卡標出改了哪些詞，位置卡展示角色站位，批次整理圖庫前可以先看涉及哪些圖。
- **權限與費用**　支援只讀、詢問、自動和完全權限。助手發起生圖或雲端影像處理時，每次都要你確認價格卡，估算為零也一樣。
- **提示片語卡**　試裝、表情或分鏡可以一次列出多個方案。每一幕都能單獨改提示詞、角色位置和參數。「匯入」帶回提示詞，點某一幕的「生成」會發起該圖的單張生成。
- **長對話與擴展**　長對話可以跳回以前的訊息。還支援 Skill、MCP 伺服器和 CodeMode。

**讓助手想下一幕**　你畫了女孩跑進車站，又畫了她坐上末班車。中間缺一張，怎麼讓人看出她有多趕？可以請 [NAI Agent](docs/guide/zh-TW/nai-agent.md) 想幾種畫面，寫成提示詞。也許只要畫一把被她忘在長椅上、還在滴水的傘。

**寫小說，做遊戲**　誰撿到了那把傘？在[故事工坊](docs/guide/zh-TW/writing.md)裡接著寫，放到私人書架上讀。也可以把車站背景和人物立繪放進[遊戲工坊](docs/guide/zh-TW/games.md)，配上對白和聲音，讓玩家決定把傘交到失物招領處，還是帶著傘去找失主。

<sub>AI 助手需另接模型服務，費用按所選服務計算。</sub>

→ [NAI Agent 教學](docs/guide/zh-TW/nai-agent.md)

<a id="archive"></a>

### 本機畫廊與線上畫廊

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/gallery.webp" alt="本機畫廊"></td>
    <td width="50%"><img src="docs/images/readme/zh/online.webp" alt="線上畫廊"></td>
  </tr>
</table>

- **本機畫廊**　按日期、檔名、人物或提示詞找圖，支援網格、瀑布流和等高的火車流。可以用巢狀收藏集分組，雙圖對比、播放幻燈片，或從刪除池找回誤刪的圖。瀏覽目錄和新圖儲存位置分開管理。
- **時間尺與參數複用**　右側時間尺能從年月放大到某個時刻，懸停預覽，點選跳轉。開啟原圖可以讀回模型、提示詞和種子。缺少生成資訊時，「複用參數」旁會顯示原因。
- **線上畫廊**　除原生**法典圖鑑**外，也支援 **AI TAG、Danbooru、Safebooru、Gelbooru**，提供多圖逐頁參數讀取、排行榜、收藏作者、黑名單與一鍵送往生圖頁。

→ [畫廊教學](docs/guide/zh-TW/gallery.md)

<a id="editing"></a>

### 參考圖、導演工具、局部重繪與放大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重繪"></td>
    <td width="50%"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大"></td>
  </tr>
</table>

**參考圖與修圖**　用[參考圖](docs/guide/zh-TW/references.md)幫角色保持原來的長相，想修一隻手就只重畫那一小塊。一張豎圖也可以[向兩側擴成電腦桌布](docs/guide/zh-TW/image-tools.md)，或去掉背景做透明立繪。

- **圖生圖與參考圖**　草稿能幫你定構圖。V4 和 V4.5 可用 Vibe 借鑑顏色和筆觸，V4.5 和 V5 支援精準參考。V5 還能單獨參考服裝，給角色換外套時可以分別指定人物和衣服。
- **導演工具**　移除背景、雜線清理、線稿擷取、草圖化、上色、表情修復及本機像素對齊。
- **局部重繪**　筆刷、智慧魔棒、選取、仿製印章與圖層齊全的全螢幕編輯器，畫完直接「套用並生成」。
- **放大**　NovelAI 提供雲端 2× 放大。也能用本機 Real-ESRGAN，或在相容的 Windows 裝置上選 RTX Video、SeedVR2。本機處理不消耗 Anlas。

同時掛上兩種參考時，精準參考優先。V5 局部重繪時會暫停精準參考。

→ [圖生圖、Vibe 與精準參考](docs/guide/zh-TW/references.md) · [圖像工具教學](docs/guide/zh-TW/image-tools.md)

<a id="desktop"></a>

### 還有這些

- **模型選擇**　支援 V1 至 V4.5 以及 V5。可以分開寫背景和每個角色的提示詞，為角色指定位置。支援透明背景的模型還能直接畫立繪。
- **生圖草稿備份**　預設保留最近七天內最新的 50 份。可以在儲存維護裡檢視佔用和清理備份。
- **獨立資源小窗**　本機畫廊、積木、Vibe 與精準參考可獨立開啟、置頂、一鍵叫回與自動避讓主視窗彈窗，拖回創作區即可使用。
- **創作統計**　從日曆翻回某天的圖，檢視常用畫師、模型和 Anlas 消耗。寫作和互動冒險各有自己的統計，能看每日趨勢、匯出 CSV，還能把一年的創作記錄做成藏書票。
- **外部助手與 Krita**　在「設定 → 橋接與整合」可以複製接管說明，交給外部助手。它可以只幫你處理一個專案，也可以跨工作區查資料、準備生圖草稿。最後由你在 Studio 裡點生成。Krita 聯動可以單獨開啟。
- **桌面體驗細節**　80%–150% 統一介面縮放、Windows 開機自啟與舊版安裝目錄一鍵移轉、`F1` 可自訂快速鍵、五種介面語言與淺色／深色主題。

## 隱私與網路

- **在本機處理**　瀏覽和整理本機圖庫、建立語義索引和本機放大都在你的電腦上完成。首次使用部分工具時需要下載模型或執行環境。
- **發給服務商的內容**　線上生圖會把提示詞、生成參數和生效的參考圖發給所選服務。使用遠端翻譯或助手時，相關文字、對話或引用的圖片會發給你配置的模型服務，費用由該服務另計。
- **其他聯網功能**　線上畫廊、法典圖鑑、檢查更新和下載可選元件都需要聯網。
- 自動翻譯預設關閉。可選的 Danbooru 線上關聯標籤僅傳送相關標籤，不傳送完整提示詞。

更多說明見 [常見問題](docs/guide/zh-TW/faq.md)。

<a id="guide"></a>

## 教學目錄

**[開啟全部 16 篇教學](docs/guide/zh-TW/README.md)**

| 教學 | 內容 |
| --- | --- |
| [安裝與首次生圖](docs/guide/zh-TW/quick-start.md) | 選安裝檔、登入、選擇模型、核對預計消耗，儲存原圖再改一版 |
| [生圖參數與多角色構圖](docs/guide/zh-TW/generation.md) | 分開寫場景和人物，調整位置、尺寸、步數、種子與負面詞 |
| [無限畫布與歷史記錄](docs/guide/zh-TW/canvas.md) | 並排看不同批次，固定樣片，收起側欄，對比重繪前後 |
| [自動補全與標籤百科](docs/guide/zh-TW/tags-wiki.md) | 從一個詞查別名、常用搭配和例圖，整理成片語 |
| [提示詞翻譯](docs/guide/zh-TW/translation.md) | 本機標籤譯名與翻譯塊 |
| [提示詞積木](docs/guide/zh-TW/blocks.md) | 固定角色、按順序換裝、隨機抽取背景，儲存整套畫風 |
| [法典圖鑑與線上畫廊](docs/guide/zh-TW/codex.md) | 看畫師樣圖，在 Tag 中轉站拼串、調權重、送回生圖頁 |
| [畫風探索](docs/guide/zh-TW/style-explore.md) | 用偏好庫比較畫風、調整方向和儲存圖片 |
| [圖生圖、Vibe 與精準參考](docs/guide/zh-TW/references.md) | 按需求選底圖、畫風、角色或服裝參考，檢查哪些輸入會生效 |
| [局部重繪、導演工具與放大](docs/guide/zh-TW/image-tools.md) | 畫遮罩、擴圖、提取線稿，選擇本機或雲端放大 |
| [本機畫廊與參數複用](docs/guide/zh-TW/gallery.md) | 新增圖片目錄，按日期和提示詞找圖，讀回生成資訊 |
| [本機語義檢索與以圖搜圖](docs/guide/zh-TW/rag.md) | 設定執行環境，按需建索引，用描述或樣圖查舊作 |
| [NAI Agent 影像助手](docs/guide/zh-TW/nai-agent.md) | 設定模型和權限，審查提示詞改動，用組卡比較多套方案 |
| [故事工坊與私人書架](docs/guide/zh-TW/writing.md) | 開啟 Markdown 書稿、對照修訂、上架閱讀或匯出 |
| [遊戲庫與遊戲工坊](docs/guide/zh-TW/games.md) | 玩一局角色扮演，給自己的插畫做一段可回溯的分支劇情 |
| [費用、備份與常見問題](docs/guide/zh-TW/faq.md) | 升級舊版、遷移目錄、核對用量、排查登入和安裝問題 |

<details>
<summary><b>從原始碼建置</b></summary>

Windows 需要 Windows 10/11 x64、Flutter 3.47.7（見 `tool/flutter-sdk.json`）、Visual Studio 2022 的「使用 C++ 的桌面開發」、Git LFS 與 NuGet CLI。macOS 通用包建置說明見 [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包)。

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

打包 Windows 安裝版與可攜版使用 `scripts/package_windows_release.ps1`，macOS 通用包使用 `scripts/build_macos.sh --release` 與 `scripts/package_macos_release.sh`。開發約定見 [DEVELOPMENT.md](DEVELOPMENT.md)，版本紀錄見 [CHANGELOG.md](CHANGELOG.md)。

</details>

## 致謝與授權

- 本專案分支自 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT），感謝原作者的開源貢獻。本分支與上游作者無關，問題請回報至本倉庫的 Issues。
- 感謝專案貢獻者 [Miint-Sunny](https://github.com/Miint-Sunny) 提交 macOS 支援、圖庫與生圖改進等 PR 並提供測試驗證。
- 畫風遺傳的演算法思路參考 [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0），本專案為獨立的 Dart 實作，未複製其原始碼。
- 原生法典圖鑑接入社群維護的 QuickTagCloud 法典資料，感謝各位法典整理者。
- NAI Agent 基於 [Pi](https://github.com/earendil-works/pi)（MIT）。
- 本專案以 [MIT License](LICENSE) 開源。隨附的資料、字型與元件遵循各自授權，詳見 [第三方聲明](THIRD_PARTY_NOTICES.md)。
