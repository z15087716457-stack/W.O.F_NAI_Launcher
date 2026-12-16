<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 生圖啟動器</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下載 3.0</b></a>　·　<a href="docs/guide/zh-TW/README.md"><b>教學目錄</b></a>　·　<a href="docs/lab/zh-TW/README.md"><b>創意玩法實驗室 · 35</b></a>　·　<a href="docs/guide/zh-TW/quick-start.md"><b>第一次生圖</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日誌</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>回報問題</b></a></p>

**W.O.F NAI Studio** 是 Windows 和 macOS 上的非官方 NovelAI 生圖用戶端。寫提示詞、調畫師權重、用參考圖控制角色、局部重繪和整理原圖，都可以在同一個視窗完成。

**使用前**　線上生圖需要自己的 NovelAI 帳號或相容服務。遊客可以先逛圖庫、查標籤、整理積木。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="生圖頁和無限畫布" width="100%">
</picture>

<p align="center"><sub>左側設定模型、提示詞和角色，中間對比出圖，右側檢視生成歷史。</sub></p>

## 生圖功能一覽

| 功能 | 可以做什麼 |
| --- | --- |
| **[文生圖與多角色](docs/guide/zh-TW/generation.md)** | 選擇 V5 或 V4.5，分開寫背景和每個角色的外貌、動作與位置。生成前檢視預計消耗。 |
| **[提示詞與積木](docs/guide/zh-TW/blocks.md)** | 自動補全、查詞、翻譯和調權重。把角色、衣服、場景分開儲存，固定、順序或隨機組合。 |
| **[畫師串與畫風探索](docs/guide/zh-TW/style-explore.md)** | 看畫師樣圖，組合多位畫師的標籤。選喜歡的成圖，鎖定或排除某位畫師，繼續試下一輪。 |
| **[參考圖與後期](docs/guide/zh-TW/references.md)** | 用圖生圖保留大致構圖，用 V4 / V4.5 的 Vibe 借鑑色調，用精準參考指定人物或服裝。畫完還能局部重繪、提線、去背景和放大。 |
| **[畫布與本地圖庫](docs/guide/zh-TW/gallery.md)** | 並排比較多批結果，按日期、提示詞或相似圖找回原圖。圖片帶有生成資訊時，一鍵讀回參數。 |
| **[NAI Agent](docs/guide/zh-TW/nai-agent.md)** | 讓助手查標籤、拆解長提示詞、設計多組分鏡。可逐項檢視修改內容和雲端操作的費用。 |

[畫師串選育](#styles) · [角色換裝](#mixes) · [參考與修圖](#editing) · [舊圖與畫布](#archive) · [助手對話範例](#assistant) · [插畫做遊戲](#stories) · [完整教學目錄](#guide)

<a id="lab"></a>

## 從一張圖開始，接下來能做什麼？

海已經乾了，站在海底的測繪員為什麼還穿著沉重的潛水服？試著讓鹽塵往天空落，讓她把一隻銅靴遞給郵差。一條古怪的重力規則就能決定你的構圖、服裝和故事裡的第一個選擇。

**跟著乾海專案做一遍**　[06 世界觀抽籤](docs/lab/zh-TW/06-world-draw.md) → [11 OC 設定](docs/lab/zh-TW/11-oc.md) → [29 分鏡設計師](docs/lab/zh-TW/29-storyboard.md) → [35 世界觀工程](docs/lab/zh-TW/35-world.md)

### [創意玩法實驗室 · 35](docs/lab/zh-TW/README.md)

挑一個想做的成品，點進專題就能看到準備材料、操作、判斷標準和跑偏後的改法。第一次來可以先用三幅現成作品練習讀圖。

| 想嘗試的方向 | 點標題進入獨立教程 |
| --- | --- |
| **[畫風研究](docs/lab/zh-TW/README.md#g1)** | [01 畫風選育](docs/lab/zh-TW/01-breed.md) · [02 畫師消融](docs/lab/zh-TW/02-ablation.md) · [03 權重](docs/lab/zh-TW/03-weights.md) · [04 八題泛化](docs/lab/zh-TW/04-transfer.md) · [05 反常識混搭](docs/lab/zh-TW/05-collisions.md) |
| **[提示詞創作](docs/lab/zh-TW/README.md#g2)** | [06 世界觀抽籤](docs/lab/zh-TW/06-world-draw.md) · [07 低機率事件](docs/lab/zh-TW/07-chance.md) · [08 鏡頭語言](docs/lab/zh-TW/08-camera.md) · [09 時間流逝](docs/lab/zh-TW/09-time.md) · [10 色彩實驗](docs/lab/zh-TW/10-palette.md) |
| **[角色設計](docs/lab/zh-TW/README.md#g3)** | [11 OC 設定](docs/lab/zh-TW/11-oc.md) · [12 換裝圖鑑](docs/lab/zh-TW/12-wardrobe.md) · [13 表情差分](docs/lab/zh-TW/13-expressions.md) · [14 多人關係](docs/lab/zh-TW/14-distance.md) · [15 跨場景一致性](docs/lab/zh-TW/15-continuity.md) |
| **[影像實驗](docs/lab/zh-TW/README.md#g4)** | [16 Vibe 配方](docs/lab/zh-TW/16-vibe.md) · [17 材質遷移](docs/lab/zh-TW/17-material.md) · [18 草稿精修](docs/lab/zh-TW/18-sketch.md) · [19 透明素材](docs/lab/zh-TW/19-alpha.md) · [20 像素資產](docs/lab/zh-TW/20-pixel.md) |
| **[圖庫與審美](docs/lab/zh-TW/README.md#g5)** | [21 審美檔案](docs/lab/zh-TW/21-taste.md) · [22 廢稿回收](docs/lab/zh-TW/22-salvage.md) · [23 創作習慣](docs/lab/zh-TW/23-habits.md) · [24 舊圖復興](docs/lab/zh-TW/24-revival.md) · [25 以圖策展](docs/lab/zh-TW/25-exhibition.md) |
| **[Agent 案例](docs/lab/zh-TW/README.md#g6)** | [26 美術指導](docs/lab/zh-TW/26-direction.md) · [27 畫風研究員](docs/lab/zh-TW/27-researcher.md) · [28 素材管理員](docs/lab/zh-TW/28-curator.md) · [29 分鏡設計師](docs/lab/zh-TW/29-storyboard.md) · [30 連續性檢查](docs/lab/zh-TW/30-script-check.md) |
| **[跨工作區創作](docs/lab/zh-TW/README.md#g7)** | [31 插畫小說](docs/lab/zh-TW/31-illustrated.md) · [32 視覺小說](docs/lab/zh-TW/32-visual-novel.md) · [33 互動繪本](docs/lab/zh-TW/33-picture-book.md) · [34 RP 插畫](docs/lab/zh-TW/34-rp.md) · [35 世界觀工程](docs/lab/zh-TW/35-world.md) |

[35 個專題與實驗記錄表](docs/lab/zh-TW/README.md#sheet)

### 你會把哪一張的畫法借給下一張圖？

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄荷綠色遺蹟中的小小身影" width="100%"></a><br><sub>A · 薄荷綠色遺蹟中的小小身影</sub></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="深藍水邊的白裙" width="100%"></a><br><sub>B · 深藍水邊的白裙</sub></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="粉色背景的近大遠小" width="100%"></a><br><sub>C · 粉色背景的近大遠小</sub></td>
  </tr>
</table>

先看 A 的遺蹟怎樣圍住人物，再看 B 的藍光怎樣落在白布上，最後看 C 的手套怎樣伸到鏡頭前。現在把主角都換成同一個郵差。你會想保留 A 的空間、B 的光，還是 C 那種彷彿下一秒就會衝出畫面的動作？把喜歡的地方拆開，就能決定下一輪該動鏡頭、顏色還是畫師串。

三幅圖來自倉庫的畫風探索樣例。它們的題材和構圖不同，適合練習觀察。僅憑這些圖無法判斷某個標籤或參考強度的效果。　**[開啟三幅作品的讀圖實驗 →](docs/lab/zh-TW/21-taste.md)**

<a id="ideas"></a>

## 先看三個值得試的玩法

你有沒有遇到過這種情況？抽到一張特別喜歡的圖，翻開提示詞，裡面混了七八位畫師。你喜歡的是那層透光的髮梢，還是幾乎看不見輪廓線的臉？究竟是哪兩位畫師湊在一起才有這個效果？

在 Studio 裡，你可以把喜歡的圖釘在畫布上，拆開這串提示詞，先去掉一半，再把最有意思的組合放回去。也可以反過來，故意讓幾個平時不會放在一起的元素碰一碰，等其中一張給你一個新方向。

- **手裡只有一張舊圖**　從[找回原圖](#archive)開始。把它與另外幾張收藏並排，找出自己一直在重複選擇的光線、顏色和鏡頭。

- **有一個畫了很久的 OC**　試試[把角色和畫風分開抽](#mixes)。用同一個角色做一頁服裝設定，再拿同一套衣服反過來測畫風。

- **已經有一堆好看的圖，卻不知道接下來畫什麼**　讓助手把它們排成[一組分鏡，找出中間缺的那一幕](#assistant)。你可能只需要補一張空鏡，就能把兩幅毫無關係的畫接成一個故事。

<a id="images"></a>

## 文生圖、多角色與提示詞翻譯

**畫一張兩個人在雨夜等車的圖。** 主提示詞只寫車站、雨夜、人數和鏡頭。給左邊的人單獨寫紅外套，給右邊的人寫藍傘，在位置面板拖出兩人的站位。遇到不確定的英文標籤，可以直接看釋義、常用搭配和例圖，也可以給整段提示詞加上對照譯文。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tag-expansion.webp"><img src="docs/images/readme/zh/tag-expansion.webp" alt="標籤搜尋、關聯詞和範例" width="100%"></a><br><sub>標籤搜尋、關聯詞和範例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/translation.webp"><img src="docs/images/readme/zh/translation.webp" alt="提示詞翻譯" width="100%"></a><br><sub>提示詞翻譯</sub></td>
  </tr>
</table>

### 把「空氣很潮溼」換成畫面裡看得見的東西

輸入「雨後，站臺上的燈一直亮到腳邊」，你想到的可能有三種畫面。地面有水，看得到燈的倒影。空氣中有霧，燈周圍有一圈散開的光。鏡頭上有水珠，遠處的車燈虛成一片。給這三種畫面分別留一個版本，就有了第一組可以對照的提示詞。

~~~text
rain, puddle, reflection, wet pavement
mist, backlighting, light rays
water droplets, out of focus, bokeh
~~~

在標籤上按 Ctrl 單擊（Mac 用 ⌘）查別名和解釋，拖選一組詞查常用搭配。開啟小百科的範例和反例，確認它指的是鏡頭上的水滴，還是人物頭髮上的水滴。喜歡的詞用 Shift 單擊收進積木。忘了具體英文時，還能在建好本機索引後用中文找相近的標籤。

**一個容易忽略的玩法**　把這三組詞拿到晴天去試。刪掉雨，單留倒影，有時能得到低潮的海灘或剛灑過水的街道。刪掉夜晚，保留逆光和薄霧，站臺又可能像清晨。這樣存下來的積木，下一次畫夏日泳池也用得上。

### 兩個人物互相串色時，順著提示詞找原因

先停用右邊角色，檢查左邊的人還會不會拿藍傘。會的話，在主提示詞和固定塊裡找傘的描述。單人沒問題，恢復第二個人才混在一起，就把兩人的位置錨點拉開，試著把顏色和物件寫在同一個角色框裡。物品也能用角色框定位，例如左側擺一臺亮著的自動售貨機，右側只留一個等車的人。

長提示詞可以在英文下方逐項顯示譯文，改動幾個詞只補譯那幾處。遇到 V5 的長句或分割槽提示詞，保留原文對照。想整體換一種說法時切到翻譯塊，先看反譯出來的英文，再決定要不要採用。

[生圖參數與多角色構圖](docs/guide/zh-TW/generation.md) · [自動補全與標籤百科](docs/guide/zh-TW/tags-wiki.md) · [提示詞翻譯](docs/guide/zh-TW/translation.md)

<a id="mixes"></a>

## 提示詞積木與批次試裝

**給同一個角色試三套衣服。** 把外貌存成固定積木，另建一個順序積木，依次放入雨衣、毛衣和制服。每次發起生成只換一套。想比較畫風時，鎖住服裝，把畫師換成隨機積木。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="帶預覽的積木庫" width="100%"></a><br><sub>帶預覽的積木庫</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-dock.webp"><img src="docs/images/readme/zh/blocks-dock.webp" alt="生圖頁塊側欄" width="100%"></a><br><sub>生圖頁塊側欄</sub></td>
  </tr>
</table>

### 一個角色、六套衣服、四種天氣，可以畫 24 張，也可以只試 6 次

想給原創角色做一頁設定集，最容易失控的是每次換衣服，髮型、光線和鏡頭也跟著變了。可以把提示詞拆成下面幾塊，先決定這輪允許什麼變化。

- **固定塊**　臉型、髮色、眼睛、隨身的小掛件放在角色裡。畫幅、鏡頭、站姿和背景底色放在主提示詞裡。

- **順序塊**　把六套衣服各寫成一項。一次請求向前走一套，同一批生成四張可以用來挑同一套衣服的不同表現。

- **隨機塊**　晴、雨、雪、霧每次抽一種。再單獨做一個低機率的「風」，裡面放飛起的圍巾、掀起的衣角或飄過來的落葉。

**同一套積木，可以有兩種畫法。** 正式做設定表時鎖住天氣，每套衣服試一次。要做插畫集就放開天氣，讓場景也參與抽取。抽到「濃霧裡的白色禮服」時，如果你喜歡那種人物幾乎消失在背景裡的感覺，先把這兩項鎖住，只換鏡頭。下一張可以是露在霧外的鞋尖，也可以是從樓上望下去的一把傘。

想把 6 × 4 種搭配全部畫齊，就依次鎖住每種天氣，每次把服裝走完一輪。隨機抽取會撞款。先點「按當前規則抽 4 次」看抽樣文本，不消耗 Anlas，確認組合有意思了再生圖。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-sequential.webp"><img src="docs/images/readme/zh/blocks-sequential.webp" alt="順序與下一項" width="100%"></a><br><sub>順序與下一項</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-rules.webp"><img src="docs/images/readme/zh/blocks-rules.webp" alt="隨機權重分佈與抽取預覽" width="100%"></a><br><sub>隨機權重分佈與抽取預覽</sub></td>
  </tr>
</table>

### 把自己偏愛的畫風，做成一冊能直接拿來畫的樣本

畫風塊能儲存正面詞、配套負面詞、生成參數和多張預覽。給每個組合各留一張白天、夜景、人物近景和多人遠景，拖動排序，把最有辨識度的圖放在封面。下次畫夜景時，你可以先看各個組合怎樣畫黑色。哪一組能留住暗部細節，哪一組會把遠處的燈壓成純色，一眼就能選。

插入積木後，想沿用尺寸、步數等設定時再選「應用附帶參數」。只想借一句光影描述就插入純文本。需要臨時改寫就先變成臨時塊，試完能和原塊對比，喜歡再另存。

[提示詞積木](docs/guide/zh-TW/blocks.md)

<a id="styles"></a>

## 法典圖鑑、畫師串和畫風選育

**20 位畫師，每次選 3 位，光是不計順序的組合就有 1,140 種。** 還沒算誰在前面，誰的權重高一點，要不要加年份、媒介和光影詞。你大概也不會真想把一千多種全部抽完。Studio 提供了幾種縮小範圍的辦法，讓你可以順著一張意外喜歡的圖往下找。

### 從法典的一張例圖，找到沒想過會放在一起的畫師

如果已經有明確的目標，比如「鉛筆一樣松的線條，配一塊一塊很乾淨的平塗」，先分別找線條和顏色。線上畫廊裡切換到法典圖鑑，翻單畫師法典、畫風串合集、光影和構圖相關書目，檢視同一位畫師在 V4.5 和 V5 下的樣圖。常用權重中位數能給出起點，V5 還原評價能幫你挑先試哪幾位。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典圖鑑與 Tag 中轉站" width="100%"></a><br><sub>法典圖鑑與 Tag 中轉站</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online.webp"><img src="docs/images/readme/zh/online.webp" alt="線上圖庫的來源和結果" width="100%"></a><br><sub>線上圖庫的來源和結果</sub></td>
  </tr>
</table>

再點開一個人，沿著相似畫師找近鄰，或者反查哪些現成的畫師串常跟他搭配。前者適合找替代項，後者適合找互補項。把兩組送進 Tag 中轉站，分開排正面和負面詞，去重、調順序、微調權重。可以留幾套方案切換，也能用 NAI、SD 或純詞格式複製出去。

### 讓不同畫師串交叉，你來決定留下什麼

試一個小實驗。找一位線條特別喜歡的畫師 A，再挑幾位配色、材質、背景各有特點的畫師。把 A 設成自訂父本或保留在入選組合裡，把其他人放進隨機畫師池。開啟參與遺傳，逐張抽候選，挑出你願意繼續看的幾張。

<a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="候選圖、進化線與畫師權重" width="100%"></a>

- **發散**　用來找路。交叉、引入新畫師和權重變化都更積極。先看縮圖的色塊和輪廓，別急著因為一隻手沒畫好就淘汰一整組畫風。

- **均衡**　用來查清誰在起作用。檢視入選作品裡反覆出現的畫師，鎖住 A，試著排除另一位。要是去掉後背景突然空了，你就找到了一條值得複查的線索。

- **收口**　用來定稿。保留現有畫師組合，不再增刪畫師，專門微調權重。把最喜歡的兩張並排放大，看眼睛裡的高光、頭髮邊緣、陰影交界處的處理。

**最有意思的經常是回頭選。** 第四代人物畫得很漂亮，第二代的天空卻更有呼吸感。展開第二代，把那張天空和第四代的人物一起選回來。保留舊分支，另開一條試試。模型只接收你組合後的提示詞，父本之間的優點能否同時出現，要看實際結果。

最後故意換種子、換人物，把夜景改成烈日下的街道。只在一張圖裡好看的，連同原圖和種子收進收藏。換了題材還認得出那股味道的，才放進常用畫風庫。整個探索過程中都能繼續改詞、換權重，不需要為每一個猜想單獨準備資料集或訓練 LoRA。

[法典圖鑑與線上畫廊](docs/guide/zh-TW/codex.md) · [畫風探索與選育](docs/guide/zh-TW/style-explore.md)

<a id="editing"></a>

## 參考圖、局部重繪與放大

**保留角色，換一件外套。** 在 V5 裡把設定圖設為角色參考，再單獨放一張服裝參考圖。只想修袖口時，可以在成圖上畫一小塊遮罩，重繪後按住空格對照原圖。定稿後再選本機或雲端放大。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/refs-precise.webp"><img src="docs/images/readme/zh/refs-precise.webp" alt="精準參考的類型與強度" width="100%"></a><br><sub>精準參考的類型與強度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重繪編輯器" width="100%"></a><br><sub>局部重繪編輯器</sub></td>
  </tr>
</table>

### 給草圖、角色設定和服裝照片各分一項任務

比如你手裡有一張隨手畫的俯視草圖、一張滿意的人物設定和一張外套的照片。把草圖交給圖生圖控制大致佈局，人物設定交給精準參考，外套單獨用 V5 的服裝參考。人物參考裡的「同時參考服裝」可以關掉，讓原本那件襯衫少來干擾。先用一張小圖確認視角和佔比，再考慮加更多參考。

**另一種試法**　如果喜歡的是舊圖裡那層泛青的陰影，可以在 V4 / V4.5 選 Vibe，換一個題材，只借它的顏色和筆觸。把一張雨夜城市的 Vibe 拿去畫室內靜物，有時會在玻璃杯邊緣留下像招牌一樣的冷色反光。要乾淨一些就降低強度或資訊提取量。

V4.5 的 Vibe 與精準參考不能同時生效。V5 支援角色、風格、角色與風格、服裝參考，可按圖調強度，開啟有效精準參考會影響 Turbo，局部重繪時精準參考會暫停。遇到「明明放進去了怎麼沒用」，先檢查生效狀態和當前模型。

### 從一張豎圖，做出橫屏桌布、頭像和透明立繪

- **橫屏桌布**　用編輯器把畫布向一側擴寬，只給新區域和接縫塗遮罩。讓車站的屋簷、欄杆和電線沿舊圖延伸，另一邊留給桌面圖示。接縫不自然時，在仿製圖章裡先把直線接上，再交給局部重繪補材質。

- **頭像與表情差分**　保留原圖，用導演工具試幾種表情。只需要眉毛動一下時，把遮罩縮到眉眼。和原圖來回切換，順便看看劉海和瞳色有沒有一起被改掉。

- **透明立繪與像素素材**　去背景後用棋盤格檢查髮梢。先做一張小圖看看智慧魔棒選到了什麼，再用畫筆處理細邊。喜歡像素畫可以試試本機像素對齊，尤其適合檢檢視似方正、放大後卻大小不一的色塊。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-director.webp"><img src="docs/images/readme/zh/tools-director.webp" alt="導演工具" width="100%"></a><br><sub>導演工具</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-upscale.webp"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大選項" width="100%"></a><br><sub>放大選項</sub></td>
  </tr>
</table>

放大之前挑一個小區域，看織物紋理、睫毛和文字邊緣。內建 Real-ESRGAN 適合先試，相容的 Windows 顯示卡還能用 RTX Video、SeedVR2。需要額外模型的方案先看磁碟和視訊記憶體需求。要保留原筆觸就拿原圖並排檢查，銳化得更明顯也可能讓鉛筆線變成硬邊。

[圖生圖、Vibe 與精準參考](docs/guide/zh-TW/references.md) · [局部重繪、導演工具與放大](docs/guide/zh-TW/image-tools.md) · [無限畫布與歷史記錄](docs/guide/zh-TW/canvas.md)

<a id="archive"></a>

## 本地畫廊、以圖搜圖與無限畫布

<a href="docs/images/readme/zh/gallery.webp"><img src="docs/images/readme/zh/gallery.webp" alt="本地畫廊與參數複用" width="100%"></a>

### 一張找不到提示詞的老圖，也能幫你找回自己的偏好

假設你記得幾個月前畫過一張「人很小，傍晚，窗戶特別亮」的圖。你忘了日期，提示詞裡也從沒寫過「孤獨」。先在本地畫廊用「僅畫面」搜這句話。要是手裡只剩一張壓縮過的聊天縮圖，把它拿去找相似圖。找回原件後，在大圖側欄讀回模型、畫師串、角色詞和種子。

**比找回這一張更有用的，是看看它旁邊那十張。** 裡面可能有夜間水族館、下過雨的便利店、列車經過平交道。題材差得很遠，卻都有一小塊暖色被大面積冷色包住。你可以把它們放進同一個收藏集，取名「遠處有人」。下次畫雪地時就知道該試什麼了。

本機語義檢索使用 EmbeddingGemma 2。標籤、百科、積木、圖庫可以分開建索引。找畫面選視覺檢索，查當時寫過什麼選參數檢索，兩邊都需要就選綜合。圖片缺少生成資訊時，相似搜尋可以提供線索，原始參數依然要從保留了資訊的檔案裡讀取。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/viewer.webp"><img src="docs/images/readme/zh/viewer.webp" alt="大圖側欄中的參數與複用按鈕" width="100%"></a><br><sub>大圖側欄中的參數與複用按鈕</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/settings-rag.webp"><img src="docs/images/readme/zh/settings-rag.webp" alt="語義檢索與索引狀態" width="100%"></a><br><sub>語義檢索與索引狀態</sub></td>
  </tr>
</table>

### 在無限畫布上並排選片

調畫風時，先釘住第一張。每批新圖按時間鋪開，按住 Ctrl 滾動滾輪縮小，看哪張在縮圖裡依然能讀出人物和輪廓。再回到 100% 查髮絲、紋理和眼神。兩張難選就送去雙圖對比，想檢驗一整組圖的色調和節奏，直接用幻燈片連著看。

把左右欄拖到邊緣，常用操作會縮排浮島。可以把圖庫、積木、Vibe 或精準參考彈成獨立的置頂小窗，一邊看大圖一邊拖換參考。有第二塊螢幕就把素材留在旁邊，主屏只看畫布。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/hero-collapsed.webp"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="摺疊側欄後的畫布" width="100%"></a><br><sub>摺疊側欄後的畫布</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/channel-themes.webp"><img src="docs/images/readme/zh/channel-themes.webp" alt="視覺通道主題" width="100%"></a><br><sub>視覺通道主題</sub></td>
  </tr>
</table>

畫布背景有 14 景即時場景和 5 景字元主題。試試把同一張暖色立繪分別放在「海上鐵道」和「核冬荒原」前，感受周圍明度對人物的影響。定稿時關掉動態背景，再用中性底色看一眼。視覺通道只改變你看畫的環境，不會寫進生成檔案。

[本地畫廊與參數複用](docs/guide/zh-TW/gallery.md) · [本機語義檢索與以圖搜圖](docs/guide/zh-TW/rag.md) · [無限畫布與歷史記錄](docs/guide/zh-TW/canvas.md)

<a id="assistant"></a>

## NAI Agent 的四個用法，附可以直接試的對話

內建的 Pi 1.9.0 可以在生圖頁和畫風探索頁呼叫 Studio 工具。接上支援工具呼叫的模型，從「只讀」開始。下面這些話可以直接改成你手裡的題材。

<a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="畫布旁的影像助手" width="100%"></a>

### 01　接手一段長到不敢改的提示詞

> 把當前提示詞按畫師、角色、服裝、動作、環境和光影拆成臨時塊。保留原文、分隔符和權重。單獨列出可能互相打架的詞，先別刪。

只讀時先看分析，準備寫入時切到「詢問」。展開差異卡，確認助手有沒有動到你刻意保留的詞。比如同時寫了逆光和正臉補光，也許你本來就想要輪廓很亮、臉上仍有細節。保留這兩句，單獨關掉環境塊看效果。

### 02　讓助手拿你的圖庫當參考資料

> 從本地圖庫找五張接近當前圖的夜景。給我看縮圖，把從原檔案讀到的詞和你根據畫面猜的詞分兩欄。再去我的積木庫找最像的一塊，先別改庫。

已建好的本機索引可以讓助手跨圖庫、積木、百科和標籤搜尋。把相似圖歸類之前先看命中列表，再決定是否整批加入收藏集。讓它看圖需要視覺模型，傳給外部模型的圖片和上下文按你選的服務處理。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-tags.webp"><img src="docs/images/readme/zh/agent-card-tags.webp" alt="標籤查詢結果" width="100%"></a><br><sub>標籤查詢結果</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-gallery.webp"><img src="docs/images/readme/zh/agent-card-gallery.webp" alt="圖庫批處理預覽" width="100%"></a><br><sub>圖庫批處理預覽</sub></td>
  </tr>
</table>

### 03　只補兩張圖之間缺的那一幕

> 第一張是女孩走進車站，最後一張是她坐在末班車裡。給中間那一幕做三個提示詞方案，都不要出現人物。只通過物件交代她差點沒趕上車。做成組卡，先不生成。

檢票口歪掉的車票、關門燈亮起的車廂、長椅上一把滴水的傘，都有可能成立。最有意思的是第三種，角色趕上了車，傘卻留了下來。下一組圖可以從第二天早上有人撿到傘開始。只改這一幕，其他兩幕留作備選。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-promptset.webp"><img src="docs/images/readme/zh/agent-card-promptset.webp" alt="提示片語卡" width="100%"></a><br><sub>提示片語卡</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-diff.webp"><img src="docs/images/readme/zh/agent-card-diff.webp" alt="提示詞差異卡" width="100%"></a><br><sub>提示詞差異卡</sub></td>
  </tr>
</table>

### 04　拿同一個構圖，試一整套鏡頭語言

> 人物、動作、天氣和畫師都不變。給我平視、從積水倒影看人、隔著車窗看人、站臺上方俯視四個版本。把每一版改動的地方標出來。

組卡可以逐幕改提示詞、角色位置和參數，滿意的順序還能存回積木。想先調整就點匯入，直接點某幕的「生成」會發起那一張。助手自己發起雲端影像操作時，即使估算為零也會請你確認價格卡。

[NAI Agent 影像助手](docs/guide/zh-TW/nai-agent.md)

<a id="stories"></a>

## 3.0 擴展玩法　給畫裡的人寫故事，再把選擇交給玩家

### 用兩張立繪、一個背景，做出第一個能玩的晚上

《十三樓怪談》的開頭只有一個值班室。凌晨零點十二分，對講機響了。桌上有一本沒合上的值班簿。你先接聽，還是先看上一班的人寫了什麼？

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="十三樓怪談試玩" width="100%"></a>

這個開場可以接著這樣寫。翻日誌的人提前認出了來電者的聲音，卻錯過了接聽的時間。直接接聽的人得到一把鑰匙，卻不知道門後是什麼。兩條路都通向同一條走廊。玩家看見同一盞燈，知道的事情卻不一樣。你甚至可以讓兩條路共用背景，只替換一句對白、一處音效或角色的表情。

- **從插畫開始**　到遊戲工坊拉出場景和選項，設定拿到線索的條件和時間代價。美術頁列出缺的圖，直接從畫布或圖庫交稿。拿已有立繪做局部表情差分，不必每條路都重畫背景。

- **先玩再寫**　從遊戲庫開標準 RP，匯入角色卡、帶上世界書，讓 NovelAI 或 Pi 主持。在做決定前存個檔，回到這裡換個回答，看看人物關係會走到哪裡。

- **寫好再分享**　在試玩副本里走完兩個結局，推送到本機遊戲庫。新規則用新局驗證，舊存檔留在原版本。預設劇情和規則可以離線遊玩，分享時自己檢查素材和公開欄位。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="劇情分支" width="100%"></a><br><sub>劇情分支</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="背景與立繪" width="100%"></a><br><sub>背景與立繪</sub></td>
  </tr>
</table>

### 把一組圖寫成一本可以翻閱的書

故事工坊可以直接開啟本機 Markdown 目錄。正篇、番外、角色設定和零散想法可以待在同一個工作區。選定一本書讓主筆接著寫，或者選中有疑問的那一句，先請資料員往前找。

> 第七章她說自己從沒見過海。幫我翻一下前三章，有沒有她親眼見到海的描寫？把原句和章節列出來，夢境和別人的轉述單獨放，先別改稿。

看過原句後再決定改哪一章。多章修訂能逐章對照和採納，儲存書稿與更新書架分開。把第一版放上私人書架，邊讀邊記書籤，回到工坊把第七章改三次，書架上依然可以讀第一版。滿意再更新，或匯出 TXT 和 EPUB。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="作品目錄和原稿" width="100%"></a><br><sub>作品目錄和原稿</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="私人書架" width="100%"></a><br><sub>私人書架</sub></td>
  </tr>
</table>

[故事工坊與私人書架](docs/guide/zh-TW/writing.md) · [遊戲庫與遊戲工坊](docs/guide/zh-TW/games.md)

<a id="desktop"></a>

## 日常使用裡容易錯過的功能

- **創作統計**　按創作日曆回到某一天，看當時的作品、模型、常用畫師與消耗趨勢。想知道自己最近換了畫風，還是隻換了愛畫的題材，把兩個月的收藏並排看往往更直觀。

- **圖庫整理**　時間尺從年月一路放大到具體時刻。長圖和橫圖混在一起時用等高行，找整套立繪時切網格，瀏覽大量豎幅插畫可以用瀑布流。用收藏集分組，原圖仍可留在不同硬碟。

- **外部工具**　用 Krita 修線，或讓外部 Agent 通過 MCP、隨附的 `studio-bridge` 和內建技能查素材、準備草稿。可以只接入手頭的專案，也能從「橋接與整合」複製全域接管說明，跨工作區找書稿和遊戲素材。生圖由你在 Studio 內發起。

- **桌面設定**　淺色、深色主題，五種介面語言，80%–150% 介面縮放。按 F1 檢視快速鍵。Windows 可設開機駐留系統匣。換裝置前記得單獨備份圖庫和工作區。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/stats.webp"><img src="docs/images/readme/zh/stats.webp" alt="統計與用量趨勢" width="100%"></a><br><sub>統計與用量趨勢</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/settings-agent.webp"><img src="docs/images/readme/zh/settings-agent.webp" alt="助手與工具設定" width="100%"></a><br><sub>助手與工具設定</sub></td>
  </tr>
</table>

**還有幾個方便的入口。** 開啟線上畫廊，切換到 AI TAG、Danbooru、Safebooru 和 Gelbooru 查用例。想看閱讀和遊戲的實際介面，可以開啟[閱讀器](docs/images/studio/reading-toc.png)和[世界線檢視](docs/images/studio/game-branches.png)。外部 Agent 的連線步驟見[接管說明](docs/external-agent-session-2026-11-13.md)。

### 哪些在本機完成，哪些會聯網？

查內建標籤和百科正文、整理圖庫、閱讀、索引計算與本機放大都可以在本機完成。首次安裝可選元件、檢視線上圖站、法典和例圖需要聯網。生圖會把提示詞和生效的圖片交給你選的服務。翻譯、影像分析和寫作助手使用各自設定的模型，費用與 NovelAI 分開。

生成前留意尺寸、張數、步數、參考圖編碼和 V5 電池估算。可以開啟 Anlas 高消耗警告。統計中的估算和第三方服務的實際扣費可能不同，最終以服務端賬單為準。

<a id="guide"></a>

## 教學目錄

**[檢視全部教學和學習順序](docs/guide/zh-TW/README.md)**

| 功能 | 教學 |
| --- | --- |
| **從安裝到第一張圖** | [安裝與首次生圖](docs/guide/zh-TW/quick-start.md) · [生圖參數與多角色構圖](docs/guide/zh-TW/generation.md) · [無限畫布與歷史記錄](docs/guide/zh-TW/canvas.md) |
| **寫提示詞，探索畫風** | [自動補全與標籤百科](docs/guide/zh-TW/tags-wiki.md) · [提示詞翻譯](docs/guide/zh-TW/translation.md) · [提示詞積木](docs/guide/zh-TW/blocks.md) · [法典圖鑑與線上畫廊](docs/guide/zh-TW/codex.md) · [畫風探索與選育](docs/guide/zh-TW/style-explore.md) |
| **控圖、修圖與管理作品** | [圖生圖、Vibe 與精準參考](docs/guide/zh-TW/references.md) · [局部重繪、導演工具與放大](docs/guide/zh-TW/image-tools.md) · [本地畫廊與參數複用](docs/guide/zh-TW/gallery.md) · [本機語義檢索與以圖搜圖](docs/guide/zh-TW/rag.md) |
| **助手與擴展功能** | [NAI Agent 影像助手](docs/guide/zh-TW/nai-agent.md) · [故事工坊與私人書架](docs/guide/zh-TW/writing.md) · [遊戲庫與遊戲工坊](docs/guide/zh-TW/games.md) |
| **更新與排障** | [費用、備份與常見問題](docs/guide/zh-TW/faq.md) |

<a id="install"></a>

## 下載與升級

**[正式版下載](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[費用、備份與常見問題](docs/guide/zh-TW/faq.md)

| 系統 | 檔名結尾 | 怎麼用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推薦。安裝到當前使用者目錄，建立快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解壓到獨立目錄，開啟 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 晶片和 Intel | `_macOS_3.0.0_Portable.zip` | 解壓後將應用移入「應用程式」。更新時退出並用 Finder 替換。 |

<sub>截圖使用 3.0 實際介面和示範資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

從原始碼建置請先安裝 Git LFS，使用 Flutter 3.47.7。Windows 需要 Visual Studio 2022 C++ 桌面開發工具和 NuGet。雙平台建置與封裝步驟見 [開發指南](DEVELOPMENT.md)。

## 致謝與授權

本專案從 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）獨立發展。感謝 [Miint-Sunny](https://github.com/Miint-Sunny) 貢獻 macOS 支援、畫廊與生圖改進及測試。請向[本儲存庫](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)回報本分支的問題。

畫風選育借鑑了 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）的演算法思路，以 Dart 獨立實現。感謝 QuickTagCloud 社群的法典整理者。助手基於 [Pi](https://github.com/earendil-works/pi)（MIT）。本專案採用 [MIT 授權](LICENSE)，隨附資料、字型和元件另見[第三方聲明](THIRD_PARTY_NOTICES.md)。
