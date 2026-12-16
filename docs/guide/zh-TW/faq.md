[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/faq.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/faq.md">English</a> · <a href="../ja/faq.md">日本語</a> · <a href="../ko/faq.md">한국어</a></p>

# 費用、備份與常見問題

## 升級前要備份哪些東西？

**1.** 先儲存當前工作，從系統匣完全退出。Windows 複製程式旁實際存在的下列目錄到另一個位置。macOS 備份使用者 Library 下 Application Support 中的應用資料目錄。

~~~text
user-data/
agent-data/
text-agent-data/
writing-studio-data/
~~~

**2.** 另存自訂圖庫、外部 Markdown 書稿、工作區和媒體。升級前抽查一張原圖和一章正文，確認副本能開啟。先保留備份，尤其是準備使用舊卸載器時。

**3.** 舊作品庫首次開啟會先備份索引再遷移到 v12。舊版可能讀不了新索引。需要回退時同時保留對應版本的資料庫、媒體和原稿。

## 怎麼選包和更新？

**[正式版下載](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 系統 | 檔名結尾 | 怎麼用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推薦。安裝到當前使用者目錄，建立快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解壓到獨立目錄，開啟 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 晶片和 Intel | `_macOS_3.0.0_Portable.zip` | 解壓後將應用移入「應用程式」。更新時退出並用 Finder 替換。 |

Windows 安裝版和 2.2.4 起的便攜版支援應用內更新。更早的便攜版要手動更新並保留資料目錄。遷移 Windows 舊安裝目錄時，從「設定 → 備份與重設」開啟遷移預覽，核對圖庫路徑。macOS 退出後用 Finder 替換應用。

Windows 可能提示釋出者未知，macOS 包尚未經過 Apple 公證。請核對倉庫、版本、檔名和釋出頁對應的 SHA-256。校驗不一致就停止安裝。

## 為什麼費用或可選張數變了？

先檢查模型、解析度、步數、張數和參考圖編碼。單張尺寸變化會影響批次上限。用 V5 時留意電池和切換 Anlas 的確認。相容服務按自己的規則結算。翻譯和助手使用的模型可能另外計費。本機放大和本機檢索不扣 Anlas。

<a href="../../../docs/images/readme/zh/stats.webp"><img src="../../../docs/images/readme/zh/stats.webp" alt="統計與用量趨勢" width="100%"></a>

## 登入失敗或請求沒返回怎麼辦？

先確認當前帳號、端點和網路，區分生圖服務與助手模型。逾時後先查歷史記錄和服務端用量，再決定是否重試。生成請求會上傳提示詞和生效的圖片，線上搜尋會發送查詢，遠端助手會接收相關上下文。

仍有問題可到 [GitHub Issues](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues) 提供 Studio 版本、系統、安裝方式、復現步驟和脫敏後的錯誤資訊。請遮住 Token、金鑰、私人路徑和未公開的原圖或書稿。

## 如何把一次異常說清楚？

例如「Windows 便攜版 3.0，在生圖頁匯入帶參數的 PNG，選擇讀取提示詞並取消勾選種子，返回後種子發生變化」。再補充這是每次都出現，還是隻發生在某個模型。這個句式只是報告範例。能提供不含私密資訊的最小樣張，就不必上傳整個工作區。

## 動手試一輪

做一次不覆蓋原件的備份抽查。在單獨位置開啟一張備份 PNG 和一份書稿，確認原始尺寸、可讀正文、引用的外部圖片都在。記錄程式版本和備份日期。遇到賬單爭議另保留請求時間和服務端記錄，對外分享前遮掉帳號與金鑰。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [23 創作習慣](../../lab/zh-TW/23-habits.md) · [28 素材管理員](../../lab/zh-TW/28-curator.md)

**接下來**　[安裝與首次生圖](quick-start.md) · [本地畫廊與參數複用](gallery.md) · [NAI Agent 影像助手](nai-agent.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
