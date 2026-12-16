<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 生圖啟動器</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下載 3.0</b></a>　·　<a href="docs/guide/zh-TW/README.md"><b>教學目錄</b></a>　·　<a href="docs/guide/zh-TW/quick-start.md"><b>第一次生圖</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日誌</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>回報問題</b></a></p>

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

## 文生圖、多角色與提示詞翻譯

**畫一張兩個人在雨夜等車的圖。** 主提示詞只寫車站、雨夜、人數和鏡頭。給左邊的人單獨寫紅外套，給右邊的人寫藍傘，在位置面板拖出兩人的站位。遇到不確定的英文標籤，可以直接看釋義、常用搭配和例圖，也可以給整段提示詞加上對照譯文。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tag-expansion.webp"><img src="docs/images/readme/zh/tag-expansion.webp" alt="標籤搜尋、關聯詞和範例" width="100%"></a><br><sub>標籤搜尋、關聯詞和範例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/translation.webp"><img src="docs/images/readme/zh/translation.webp" alt="提示詞翻譯" width="100%"></a><br><sub>提示詞翻譯</sub></td>
  </tr>
</table>

[生圖參數與多角色構圖](docs/guide/zh-TW/generation.md) · [自動補全與標籤百科](docs/guide/zh-TW/tags-wiki.md) · [提示詞翻譯](docs/guide/zh-TW/translation.md)

## 提示詞積木與畫風探索

**給同一個角色試三套衣服。** 把外貌存成固定積木，另建一個順序積木，依次放入雨衣、毛衣和制服。每次發起生成只換一套。想比較畫風時，鎖住服裝，把畫師換成隨機積木。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="帶預覽的積木庫" width="100%"></a><br><sub>帶預覽的積木庫</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典圖鑑與 Tag 中轉站" width="100%"></a><br><sub>法典圖鑑與 Tag 中轉站</sub></td>
  </tr>
</table>

**把喜歡的畫師組合存下來。** 在法典圖鑑裡挑樣圖，把畫師標籤送到 Tag 中轉站調權重。進入畫風探索，固定種子後比較不同組合，選幾張滿意的圖繼續選育。最後把畫師串、負面詞和參數一起存成畫風積木。

<a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="候選圖、進化線與畫師權重" width="100%"></a>

[提示詞積木](docs/guide/zh-TW/blocks.md) · [法典圖鑑與線上畫廊](docs/guide/zh-TW/codex.md) · [畫風探索與選育](docs/guide/zh-TW/style-explore.md)

## 參考圖、局部重繪與放大

**保留角色，換一件外套。** 在 V5 裡把設定圖設為角色參考，再單獨放一張服裝參考圖。只想修袖口時，可以在成圖上畫一小塊遮罩，重繪後按住空格對照原圖。定稿後再選本機或雲端放大。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/refs-precise.webp"><img src="docs/images/readme/zh/refs-precise.webp" alt="精準參考的類型與強度" width="100%"></a><br><sub>精準參考的類型與強度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重繪編輯器" width="100%"></a><br><sub>局部重繪編輯器</sub></td>
  </tr>
</table>

[圖生圖、Vibe 與精準參考](docs/guide/zh-TW/references.md) · [局部重繪、導演工具與放大](docs/guide/zh-TW/image-tools.md) · [無限畫布與歷史記錄](docs/guide/zh-TW/canvas.md)

## 本地圖庫、參數複用與 AI 助手

**從一張舊圖繼續畫。** 用時間尺跳到某天，或建立本機索引後按畫面找相似圖。開啟帶生成資訊的原圖，點「複用參數」。再讓助手列出三種光線寫法，逐條核對後挑一版試畫。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gallery.webp"><img src="docs/images/readme/zh/gallery.webp" alt="本地畫廊與參數複用" width="100%"></a><br><sub>本地畫廊與參數複用</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="畫布旁的影像助手" width="100%"></a><br><sub>畫布旁的影像助手</sub></td>
  </tr>
</table>

[本地畫廊與參數複用](docs/guide/zh-TW/gallery.md) · [本機語義檢索與以圖搜圖](docs/guide/zh-TW/rag.md) · [NAI Agent 影像助手](docs/guide/zh-TW/nai-agent.md)

## 擴展功能

3.0 新增故事工坊、私人書架、遊戲庫與遊戲工坊。可以編輯 Markdown 手稿、匯出 EPUB，或把自己的立繪和背景放進可存檔的分支故事。

[故事工坊與私人書架](docs/guide/zh-TW/writing.md) · [遊戲庫與遊戲工坊](docs/guide/zh-TW/games.md)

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
