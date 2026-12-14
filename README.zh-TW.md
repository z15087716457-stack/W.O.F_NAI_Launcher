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

<h3 align="center">畫一張圖，寫一本書，做一場可以重來的冒險</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E4%B8%8B%E8%BC%89&color=2f80ed" alt="下載"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E4%BB%8B%E9%9D%A2%E8%AA%9E%E8%A8%80-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="五種介面語言">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/readme/zh/hero.webp" alt="W.O.F NAI Studio 生圖頁" width="100%">
</p>

W.O.F NAI Studio 是 Windows 與 macOS 上的第三方 NovelAI 桌面用戶端。把常用提示詞存成積木，在無限畫布上探索畫風，再將滿意的圖交給遊戲工坊。也能開啟本機 Markdown 資料夾，與主筆一起改稿，把定稿放上私人書架。

> 這是非官方專案，與 NovelAI 無關。請使用你自己的 NovelAI 帳號，並遵守 [NovelAI 服務條款](https://novelai.net/terms)。

## 下載

到 [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 下載適合目前系統的最新版本：

| 檔案 | 適合誰 |
| --- | --- |
| `WOF_NAI_Studio_Windows_<版本>_Setup.exe` | **大多數 Windows 使用者選這個。** 安裝到目前使用者目錄，不需要系統管理員權限，附開始功能表與桌面捷徑。 |
| `WOF_NAI_Studio_Windows_<版本>_Portable.zip` | 想放在指定資料夾、隨身碟或多台電腦間隨身攜帶，解壓縮後執行 `nai_launcher.exe`。 |
| `WOF_NAI_Studio_macOS_<版本>_Portable.zip` | macOS 13.5 及以上的 Apple 晶片與 Intel Mac 通用包。 |

Windows 兩種版本皆支援應用程式內更新。macOS 資料存於 Application Support，更新時透過 Finder 取代應用程式。 更新前請備份 Windows 程式旁的資料夾及外部書稿。 `user-data/` · `agent-data/` · `text-agent-data/` · `writing-studio-data/`

> **未簽章提示**：Windows 安裝包與 macOS 通用包暫未進行正式程式碼簽章／Apple 公證。Windows 首次執行若出現「已保護您的電腦」，點選「其他資訊 → 仍要執行」即可；macOS 首次開啟請對應用程式按右鍵選「打開」，或在「系統設定 → 隱私權與安全性」允許執行。每個版本均附有 SHA-256 校驗檔。
>
> **從 2.2.3 及更早 Windows 可攜版首次升級**：請完全結束應用程式，解壓縮新版覆蓋原程式資料夾，保留 `user-data/` 與 `agent-data/` · `text-agent-data/` · `writing-studio-data/`；2.2.4 及之後可正常使用應用程式內更新。

## 3.0 候選版

本頁介紹 3.0 的功能。上方下載連結指向最新正式版。 [3.0 更新說明](CHANGELOG.md#300-rc1---2026-12-14)

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="寫作工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="私人書架" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>寫作工坊</b><br>整理整個工作區，或選定一本書。主筆與資料員分工查證，逐章審稿後可匯出 TXT 或 EPUB。</td>
    <td valign="top"><b>私人書架</b><br>替選定的版本設定封面與紙張。每本書分別保留書籤和閱讀進度。</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="遊戲工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="互動冒險" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>遊戲工坊</b><br>從標準 RP 開局，或自行設計劇情、規則與互動。從畫布或圖庫挑選圖片，完成美術委託。</td>
    <td valign="top"><b>互動冒險</b><br>從遊戲庫接續進度，或從舊存檔開啟另一條世界線。預先寫好的分支劇本可離線遊玩。</td>
  </tr>
</table>

<sub>以示範資料實繪的 3.0 簡中介面。部分圖像工作區插圖來自先前版本。</sub>

可使用內建 Pi 1.9.0 助手，或在生圖、寫作及遊戲工坊複製外部 Agent 接管說明。外部 Agent 與 Krita 可分別啟用。

## 生圖三步上手

1. **登入**：用 NovelAI API Token（推薦）或帳號密碼登入，也支援第三方相容介面；或先以訪客身分進入體驗全部本機功能。
2. **生成**：在左側寫提示詞並按 `Ctrl+Enter`，結果會按批次鋪在中間的無限畫布上；把左右分界線拖向邊緣即可摺疊為毛玻璃浮島，騰出全畫面賞圖。
3. **累積**：把常用畫師串、品質詞存成積木，或從法典圖鑑直接拼串；滿意的作品自動進入本機畫廊，隨時一鍵複用參數。

更詳細的步驟見 [快速上手](docs/guide/zh-TW/quick-start.md)。

## 能做什麼

### 無限畫布、摺疊浮島與 19 景視覺通道

<img src="docs/images/readme/zh/channel-themes.webp" alt="19 景畫布背景主題全景" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="左右欄摺疊與毛玻璃浮島"></td>
    <td width="50%"><img src="docs/images/readme/zh/channel.webp" alt="畫布顯示設定彈層"></td>
  </tr>
  <tr>
    <td>
      <b>摺疊毛玻璃浮島</b>：將左右欄拖過摺疊門檻即可收起，兩側自動浮出毛玻璃工具島——左島快速切換模型、鎖定種子與生成，右島速覽總數與最近 4 張作品。
    </td>
    <td>
      <b>19 景動態背景</b>：包含 14 個 GPU 即時著色器世界與 5 套字元藝術動態主題，支援每次啟動隨機切換、側欄通透度調整與時間刻度，生成期間背景維持流暢流動。
    </td>
  </tr>
</table>

生成結果按批次鋪在可無限平移縮放的畫布上（滾輪平移、`Ctrl+滾輪` 縮放、WASD 導覽、按住空白鍵對比局部重繪前原圖）。→ [畫布教學](docs/guide/zh-TW/canvas.md)

### 積木：寫一次，重複用

<img src="docs/images/readme/zh/blocks-library.webp" alt="積木庫" width="100%">

把畫師池、品質詞、負面詞、服裝清單存成「積木」，點一下或拖進提示詞就能用。一個積木可同時附帶**負面詞、生圖參數與多張可裁切／拖曳排序的預覽圖**，把喜歡的畫風整套存成「畫風塊」，插入後一鍵套用參數；把圖片直接拖進積木庫即可新建或追加預覽。每個積木支援三種模式：

- **固定**：每次原樣放入，適合品質詞與負面詞；
- **順序**：每次生成往後推進一項，適合逐套試衣或把故事寫成多幕推進；
- **隨機**：每次依數量、出場機率與權重分佈從池中抽樣，抽中滿意結果後**鎖定**即可固定它、繼續重抽其餘積木。

也支援**臨時塊**（由 Agent 或手動把長提示詞拆成片段單獨改寫、對比或另存為正式塊）與塊庫語義搜尋。→ [積木教學](docs/guide/zh-TW/blocks.md)

### 畫風遺傳：直接選育與基因控制

<img src="docs/images/readme/zh/explore-evolution.webp" alt="畫風探索與直接選育" width="100%">

想知道哪幾位畫師混在一起最好看？在畫風探索裡放入隨機畫師池，逐張抽取候選並挑出喜歡的作品開啟進化線：

- **直接選育**：勾選喜歡的子代，也可保留本代父本或手動追加自訂文字父本，一鍵建立下一代，核對基因後再開始生圖；
- **基因面板與三檔策略**：直覺檢視每位畫師的出現頻次，將關鍵畫師設為**鎖定**或**排除**，並在**發散／均衡／收口**三檔間控制交叉、變異與注入節奏；
- **跨代回溯**：展開歷史代即可單獨調整鎖排或補抽子代，也可將歷史代的優秀作品與目前代一起混育；滿意的畫風串一鍵存為積木。

→ [畫風遺傳教學](docs/guide/zh-TW/style-explore.md)

### 原生法典圖鑑：查畫師、看還原、直接拼串

<img src="docs/images/readme/zh/online-codex.webp" alt="線上畫廊 · 法典圖鑑" width="100%">

線上畫廊內建原生**法典圖鑑**來源，接入 15 本社群維護的法典（單畫師法典、畫風串合集、光影構圖卷等）：

- **單畫師檢視器**：檢視畫風簡介、作品數、常用權重中位數、**V5 還原度評估**、多模型例圖對照、畫風串反查與最多 20 位相似畫師；
- **Tag 中轉站**：多選喜歡的畫師或標籤送入底部中轉站，即時調權重、排順序、去重並切換 NAI／SD 格式，一鍵**覆蓋或追加**到生圖頁，或直接存成積木。

→ [畫廊與法典教學](docs/guide/zh-TW/gallery.md)

### 輕量翻譯、標籤擴展與標籤百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/translation.webp" alt="提示詞雙語翻譯"></td>
    <td width="50%"><img src="docs/images/readme/zh/tag-expansion.webp" alt="標籤擴展"></td>
  </tr>
  <tr>
    <td>
      <b>輕量翻譯與翻譯塊</b>：預設在原文下方逐項顯示輕量譯文（支援 V5 XML 分區、混合散文與可選自動補譯），英文原文隨時可直接編輯；也保留翻譯塊中鍵切原文模式。生成永遠使用原文，並自動附上本機標籤與 Wiki 命中術語表避免翻錯。→ <a href="docs/guide/zh-TW/translation.md">教學</a>
    </td>
    <td>
      <b>智慧補全與標籤擴展</b>：輸入自動補全附帶簡短釋義側欄與本機拼寫糾錯；<code>Ctrl+點選</code>（Mac 為 <code>⌘</code>）搜尋本機標籤庫，<code>Ctrl+拖選</code>查共現關聯標籤，彈窗內嵌帶章節配圖的標籤小百科。→ <a href="docs/guide/zh-TW/tags-wiki.md">教學</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/zh/wiki.webp" alt="標籤百科" width="100%">

**標籤百科**隨軟體附帶本機 Danbooru Wiki，離線就能查標籤釋義、共現搭配與分組目錄，支援按需載入範例配圖並一鍵加入積木；英／日／韓介面下自動使用對應語言釋義或英文原版摘要。

### 本機語義檢索（RAG）：用意思找東西

<img src="docs/images/readme/zh/settings-rag.webp" alt="語義檢索設定" width="100%">

可選元件，支援 **EmbeddingGemma 2 一鍵下載安裝**（附進度、校驗與斷點續傳）。開啟後，標籤推薦、標籤百科、積木庫與本機畫廊皆支援按「意思」搜尋——輸入「下雨的街道」即可找到相關英文標籤、積木與歷史作品，還能以圖找相似圖；**建完向量後，NAI Agent 與外部 Agent 也會同步解鎖 `studio_search` 跨庫語義檢索工具**，可直接依畫面找舊圖複用參數或依意境挖掘冷門標籤。所有向量運算與索引皆在本機完成，不上傳任何內容。→ [語義檢索教學](docs/guide/zh-TW/rag.md)

### NAI Agent：把雜事交給 AI 助手

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/zh/gen-agent.webp" alt="生圖頁裡的 NAI Agent"></td>
    <td width="38%"><img src="docs/images/readme/zh/agent-approval.webp" alt="Agent 操作確認"></td>
  </tr>
</table>

內建基於 **Pi 1.9.0** 的 AI 助手，可在生圖頁或畫風探索頁右側展開。使用你自己在「模型與介面」裡設定的大模型服務，透過對話改寫提示詞、拆臨時塊、查標籤／百科／線上畫廊、批次整理積木與圖庫、設定參考圖或準備生成：

- **可追溯、可復原**：每次改動皆以差異卡、參數卡、定位板或圖庫批次卡呈現，支援單張或整批復原；
- **嚴格確認邊界**：權限分唯讀、詢問、自動、完全四檔；**Agent 發起的生圖與雲端圖像操作在任何權限（含 0 費用）下皆須由你在價格卡上逐次確認**；
- **提示詞組卡**：一次建立多幕故事、多套試衣或分鏡方案，支援逐幕獨立編輯提示詞、角色定位與生成參數，點選卡片上的「生成」直接確認單張出圖；
- **擴充與長會話**：支援 Skill、MCP 伺服器、CodeMode，以及長會話按需分段載入與歷史直達定位。

→ [NAI Agent 教學](docs/guide/zh-TW/nai-agent.md)

### 本機畫廊與線上畫廊

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/gallery.webp" alt="本機畫廊"></td>
    <td width="50%"><img src="docs/images/readme/zh/online.webp" alt="線上畫廊"></td>
  </tr>
</table>

- **本機畫廊**：瀏覽來源與儲存目錄分離管理，自動辨識隨目錄搬遷的舊圖並接續收藏與分類；支援火車流／格狀／瀑布流、日期時間軸、整段提示詞與語義檢索、巢狀收藏集、投影片與雙圖對比、刪除池復原與一鍵複用參數。
- **線上畫廊**：除原生**法典圖鑑**外，也支援 **AI TAG、Danbooru、Safebooru、Gelbooru**，提供多圖逐頁參數讀取、排行榜、收藏作者、黑名單與一鍵送往生圖頁。

→ [畫廊教學](docs/guide/zh-TW/gallery.md)

### 參考圖、導演工具、局部重繪與放大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重繪"></td>
    <td width="50%"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大"></td>
  </tr>
</table>

- **風格遷移與 V5 精準參考**：參考圖庫統一管理 Vibe 與精準參考；完整適配 V5 精準參考的**服裝**類型、「同時參考服裝」開關、0–5.0 強度與最多 16 張生效參考，V4.5 與 V5 獨立快取請求圖；
- **導演工具**：移除背景、雜線清理、線稿擷取、草圖化、上色、表情修復及本機像素對齊；
- **局部重繪**：筆刷、智慧魔棒、選取、仿製印章與圖層齊全的全螢幕編輯器，畫完直接「套用並生成」；
- **雲端與本機放大**：NovelAI 雲端 2× 放大（準確提示 300 萬像素上限），或在本機用 **Real-ESRGAN、NVIDIA RTX Video、SeedVR2** 免費放大，不消耗 Anlas。

→ [圖像工具教學](docs/guide/zh-TW/image-tools.md)

### 還有這些

- **NovelAI 全模型**：V1 到 V4.5、V5（Full / Curated）、多角色框與定位、透明背景、即時 Anlas 估算與高消耗提醒，相容第三方 API 端點識別；
- **獨立資源小窗**：本機畫廊、積木、Vibe 與精準參考可獨立開啟、置頂、一鍵叫回與自動避讓主視窗彈窗，拖回創作區即可使用；
- **創作統計**：創作日曆、模型產量、畫師統計與 Anlas 消耗，點選圖表直達當天作品；
- **本機橋接與外部 Agent**：隨附 `studio-bridge`、外部 MCP 與 Krita 聯動，用於讀寫草稿、填參與使用內建業務工具和 Skill；生成操作由使用者在 Studio 內發起；
- **桌面體驗細節**：80%–150% 統一介面縮放、Windows 開機自啟與舊版安裝目錄一鍵移轉、`F1` 可自訂快速鍵、五種介面語言與淺色／深色主題。

## 隱私與網路

- 帳號 Token、密碼與各家大模型 API 金鑰儲存在系統安全儲存中，僅於本機使用。
- 僅以下情況會連線：呼叫 NovelAI（或你設定的第三方）介面；使用你自行設定的翻譯或 Agent 模型服務；瀏覽線上畫廊與法典圖鑑；檢查更新；以及你主動點選下載的可選元件（語義檢索模型與環境、本機放大模型、智慧魔棒模型）。
- 語義檢索、本機放大與圖庫整理皆在本機完成。
- 自動翻譯預設關閉；可選的 Danbooru 線上關聯標籤僅傳送相關標籤，不傳送完整提示詞。

更多說明見 [常見問題](docs/guide/zh-TW/faq.md)。

## 教學目錄

| 教學 | 內容 |
| --- | --- |
| [快速上手](docs/guide/zh-TW/quick-start.md) | 安裝、登入、第一次生成、摺疊浮島與資料位置 |
| [積木](docs/guide/zh-TW/blocks.md) | 臨時塊、固定／順序／隨機、鎖定、畫風塊、多圖預覽 |
| [畫風遺傳](docs/guide/zh-TW/style-explore.md) | 候選抽取、直接選育、基因鎖定／排除、跨代補抽、存為積木 |
| [提示詞翻譯](docs/guide/zh-TW/translation.md) | 輕量翻譯、自動補譯、翻譯塊、命中術語表 |
| [標籤擴展與標籤百科](docs/guide/zh-TW/tags-wiki.md) | 自動補全、Ctrl 標籤擴展、小百科配圖、離線百科 |
| [本機語義檢索](docs/guide/zh-TW/rag.md) | EmbeddingGemma 2 一鍵安裝、建庫、以圖搜圖 |
| [NAI Agent](docs/guide/zh-TW/nai-agent.md) | 模型設定、權限與生圖確認卡、提示詞組卡、技能與 MCP |
| [無限畫布與視覺通道](docs/guide/zh-TW/canvas.md) | 無限畫布、摺疊毛玻璃浮島、14 景即時世界與 5 景字元藝術 |
| [畫廊與法典圖鑑](docs/guide/zh-TW/gallery.md) | 本機畫廊整理、原生法典圖鑑與 Tag 中轉站、線上圖站 |
| [圖像工具](docs/guide/zh-TW/image-tools.md) | Vibe 與 V5 精準參考、導演工具、局部重繪、雲端／本機放大 |
| [常見問題](docs/guide/zh-TW/faq.md) | 未簽章執行提示、資料備份與移轉、Anlas 計費、隱私 |

<details>
<summary><b>從原始碼建置</b></summary>

Windows 需要 Windows 10/11 x64、Flutter 3.47.7（見 `tool/flutter-sdk.json`）、Visual Studio 2022 的「使用 C++ 的桌面開發」、Git LFS 與 NuGet CLI；macOS 通用包建置說明見 [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包)。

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
- 本專案以 [MIT License](LICENSE) 開源；隨附的資料、字型與元件遵循各自授權，詳見 [第三方聲明](THIRD_PARTY_NOTICES.md)。

README 中的介面截圖使用隔離示範資料由正式介面元件實繪（含內建靜態背景預覽拼圖），範例提示詞與畫師名均為虛構。
