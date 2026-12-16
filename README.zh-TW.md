<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="240">
</p>

<p align="center"><a href="README.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h3 align="center">把喜歡的畫風留下來，給故事裡的每個選擇畫一幕</h3>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下載 3.0</b></a>　·　<a href="docs/guide/zh-TW/quick-start.md"><b>快速上手</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日誌</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>回報問題</b></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-2366a8?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-333333?style=flat-square" alt="macOS Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-397464?style=flat-square" alt="MIT"></a>
</p>

**W.O.F NAI Studio** 是一款面向 Windows 與 macOS 的非官方 NovelAI 桌面客戶端。你可以用它調畫師串、管理本機圖片、整理 Markdown 書稿，也可以把自己畫的場景交給遊戲工坊，做成一段能存檔、能回頭重選的冒險。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="在無限畫布上並排比較角色設定、構圖與光線" width="100%">
</picture>

## 第一次開啟，從哪裡開始？

| 你手裡有 | 先去這裡 | 試著做一件事 |
| --- | --- | --- |
| 一張捨不得刪的圖 | 本地畫廊 | 開啟帶生成資訊的原圖，點「複用參數」，只改天氣再畫一張。 |
| 幾位喜歡的畫師 | 畫風探索 | 固定人物和構圖，用同一個種子比較兩組畫師串。 |
| 一份寫到一半的手稿 | 故事工坊 | 開啟目錄，選中最拿不準的一段，讓主筆提一版修改。 |
| 一句開場白 | 遊戲庫 → 標準 RP | 先走完一次選擇，再回到岔路試試另一個回答。 |

[下載安裝](#install) · [畫風與圖庫](#images) · [寫作與閱讀](#books) · [遊戲與世界線](#games) · [助手與外部工具](#agents) · [教學與建置](#guide)

<a id="images"></a>

## 換掉人物，還能找回昨天那束光嗎？

一張圖畫得滿意以後，最難記住的往往是最後那幾步。哪位畫師的權重調低了？那片金色是提示詞帶來的，還是參考圖起了作用？Studio 可以把原圖、參數和你當時用的提示詞一起留給下次創作。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="積木庫裡的畫風配方和預覽" width="100%"></a><br><sub>積木庫裡的畫風配方和預覽</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="畫風探索中的候選、父本和畫師權重" width="100%"></a><br><sub>畫風探索中的候選、父本和畫師權重</sub></td>
  </tr>
</table>

1. **把提示詞拆開用。** 角色、光影、服裝各存一塊。常用詞固定，服裝按順序輪換，畫師從池裡抽。抽到喜歡的組合就鎖住，繼續試其他部分。積木也能帶負面詞、參數和多張預覽圖。
2. **一次只換一件事。** 在法典圖鑑裡找畫師，送到 Tag 中轉站調順序和權重。挑幾張喜歡的候選做父本，鎖定關鍵畫師，排除不想要的方向。舊代的作品也能拉回來一起選育。
3. **在畫布上比較。** 平移、縮放、收起兩側工具欄。用 Vibe、精準參考、局部重繪或放大繼續修圖。生成前看一眼預計消耗和 V5 電池，實際用量以服務端為準。
4. **過幾個月也能找回來。** 滾動畫廊右側的時間尺定位到某一天，或建立本機語義索引，用描述和相似圖片搜尋。原圖保留生成資訊時，可以直接複用參數。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典圖鑑與 Tag 中轉站" width="100%"></a><br><sub>法典圖鑑與 Tag 中轉站</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/viewer.webp"><img src="docs/images/readme/zh/viewer.webp" alt="檢視原圖、提示詞和複用入口" width="100%"></a><br><sub>檢視原圖、提示詞和複用入口</sub></td>
  </tr>
</table>

<a id="books"></a>

## 把第七章改三次，書架上的讀者仍能看第一版

故事工坊可以直接開啟本機 Markdown 目錄。大綱、設定和幾本書可以放在一起。選定一本書後，主筆跟著這本書寫，資料員可以回到原文裡找證據。

> 「第七章裡她說自己從沒見過海。幫我翻一下前三章，列出可能矛盾的原句。先別改稿。」

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="故事工坊裡的工作區與作品目錄" width="100%"></a><br><sub>故事工坊裡的工作區與作品目錄</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="獨立上架的作品和封面" width="100%"></a><br><sub>獨立上架的作品和封面</sub></td>
  </tr>
</table>

選中原文，邊討論邊看稿。多章修訂可以逐章對照、採納或退回。儲存前會核對磁碟上的檔案。等你決定把哪一版交給讀者，再更新私人書架，或匯出 TXT 和 EPUB。書架記住每本書的進度和書籤。[看看閱讀器](docs/images/studio/reading-toc.png)

<a id="games"></a>

## 凌晨零點十二分，值班室的對講機亮了

《十三樓怪談》的第一幕裡，雨水順著窗玻璃往下爬。桌上攤著一本值班簿。你要先翻兩頁，還是等對講機那頭的人開口？

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="十三樓怪談的試玩畫面，翻看值班簿或直接等候" width="100%"></a>

**想現在就玩**，從遊戲庫選擇標準 RP。自由開局、匯入角色卡，或者寫幾句不同的開場白。選好 NovelAI 或 Pi 主持人，帶上人物和世界書。遇到想再走一次的岔路，給存檔加個備註，從那裡分出另一條世界線。

**想自己寫這兩條路**，在遊戲工坊把場景連起來，設定條件、時間和後果。列出需要的背景與立繪，從畫布或圖庫選圖交稿，再給走廊添上雨聲。試玩用的是副本，改完再推送到本機遊戲庫。舊檔留在原版本，新開局才用新規則。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="劇情圖裡的分支和結局" width="100%"></a><br><sub>劇情圖裡的分支和結局</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="對照場景需求挑選背景和立繪" width="100%"></a><br><sub>對照場景需求挑選背景和立繪</sub></td>
  </tr>
</table>

預設分支和本機規則可以離線玩。匯出遊戲包時，創作筆記、設計師對話和個人存檔留在本機。Windows 還能匯入帶互動程式碼的[專案檔案](tool/game_workshop/README.md)，請只執行來源可信的專案。[看一次分支回溯](docs/images/studio/game-branches.png) · [再看一個遊玩範例](docs/images/studio/game-play.png)

<a id="agents"></a>

## 讓助手接手哪一步，由你決定

- **影像助手**可以查標籤、整理積木、拆解提示詞。先看它準備修改哪些內容，再按當前權限確認操作。
- **主筆、資料員和遊戲設計師**各有工作區。可以請它們查原稿、提修訂，或搭一個能試玩的場景。內建執行時為 Pi 1.9.0。
- **外部 Agent** 可在「設定 → 橋接與整合」複製[全域接管說明](docs/external-agent-session-2026-11-13.md)，在同一會話裡跨工作區協作。也可以只接管當前專案。Krita 可單獨開關。外部橋接可準備生圖草稿，最終由你在 Studio 裡發起生成。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="影像助手與畫布並排工作" width="100%"></a><br><sub>影像助手與畫布並排工作</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="在局部重繪工具中指定修改區域" width="100%"></a><br><sub>在局部重繪工具中指定修改區域</sub></td>
  </tr>
</table>

<a id="install"></a>

## 下載與升級

前往 [GitHub Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 選擇安裝包。介面支援簡體中文、繁體中文、English、日本語和한국어。

| 系統 | 檔名結尾 | 怎麼用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推薦。安裝到當前使用者目錄，建立快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解壓到獨立目錄，開啟 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 晶片和 Intel | `_macOS_3.0.0_Portable.zip` | 解壓後將應用移入「應用程式」。更新時退出並用 Finder 替換。 |

**升級前**，從系統匣完全退出應用，備份外部書稿、圖庫和程式旁已有的 `user-data/`、`agent-data/`、`text-agent-data/`、`writing-studio-data/`。Windows 安裝版與 2.2.4 起的免安裝版支援應用內更新。更早的免安裝版需手動解壓覆蓋並保留資料。舊預覽版的作品庫會在遷移前備份索引，降級前請讀[遷移說明](CHANGELOG.md#300---2026-12-16)。

macOS 資料位於 Application Support。應用尚未經過 Apple 公證。首次開啟若被攔截，請核對下載來源與釋出頁的 SHA-256，再到「系統設定 → 隱私權與安全性」檢視開啟選項。Windows 也可能顯示未識別釋出者提示。

**帳號與費用**　Studio 與 NovelAI 無隸屬關係。本機整理和閱讀可先用遊客模式。線上生成需要自己的帳號或相容服務，可能產生費用。提示詞、附件或書稿片段會隨請求傳送給你選擇的服務商。使用前請了解 [NovelAI 服務條款](https://novelai.net/terms)及相應服務商的資料政策。

<a id="guide"></a>

## 教學與建置

[快速上手](docs/guide/zh-TW/quick-start.md) · [積木](docs/guide/zh-TW/blocks.md) · [畫風探索](docs/guide/zh-TW/style-explore.md) · [翻譯](docs/guide/zh-TW/translation.md) · [標籤百科](docs/guide/zh-TW/tags-wiki.md) · [本機語義檢索](docs/guide/zh-TW/rag.md) · [NAI Agent](docs/guide/zh-TW/nai-agent.md) · [畫布](docs/guide/zh-TW/canvas.md) · [畫廊](docs/guide/zh-TW/gallery.md) · [影像工具](docs/guide/zh-TW/image-tools.md) · [常見問題](docs/guide/zh-TW/faq.md)

從原始碼建置請先安裝 Git LFS，使用 Flutter 3.47.7。Windows 需要 Visual Studio 2022 C++ 桌面開發工具和 NuGet。雙平台建置與封裝步驟見 [開發指南](DEVELOPMENT.md)。

<sub>截圖由 3.0 的 Flutter 介面使用隔離示範資料實繪。範例畫師名、提示詞、額度和助手記錄僅供示範。</sub>

## 致謝與授權

本專案從 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）獨立發展。感謝 [Miint-Sunny](https://github.com/Miint-Sunny) 貢獻 macOS 支援、畫廊與生圖改進及測試。請向[本儲存庫](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)回報本分支的問題。

畫風選育借鑑了 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）的演算法思路，以 Dart 獨立實現。感謝 QuickTagCloud 社群的法典整理者。助手基於 [Pi](https://github.com/earendil-works/pi)（MIT）。本專案採用 [MIT 授權](LICENSE)，隨附資料、字型和元件另見[第三方聲明](THIRD_PARTY_NOTICES.md)。
