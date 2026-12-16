[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/quick-start.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/quick-start.md">English</a> · <a href="../ja/quick-start.md">日本語</a> · <a href="../ko/quick-start.md">한국어</a></p>

# 安裝與首次生圖

這次只做兩張圖。第一張確認帳號和儲存路徑可用，第二張從原圖讀回參數，只改天氣。

## 1　下載與安裝

**[正式版下載](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 系統 | 檔名結尾 | 怎麼用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推薦。安裝到當前使用者目錄，建立快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解壓到獨立目錄，開啟 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 晶片和 Intel | `_macOS_3.0.0_Portable.zip` | 解壓後將應用移入「應用程式」。更新時退出並用 Finder 替換。 |

已經有舊版本？先按[備份說明](faq.md)儲存資料。首次啟動若出現系統警告，先核對下載來源和校驗值。

## 2　連線生圖服務

- **NovelAI**　用帳號登入，或在 NovelAI 帳戶設定裡建立 Persistent Token，貼上到登入頁。請勿把 Token 發到聊天或回報截圖裡。

- **相容服務**　填寫服務方給出的地址和憑證。Studio 顯示的官網估算可能與服務方的賬單不同。

- **遊客**　跳過登入，先試[標籤百科](tags-wiki.md)或[本地畫廊](gallery.md)。線上生圖前再接入帳號。

## 3　畫一張雨夜車站

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/readme/zh/hero-dark.webp">
  <img src="../../../docs/images/readme/zh/hero.webp" alt="生圖頁和無限畫布" width="100%">
</picture>

**1.** 開啟「生圖」，左上選可用的 V5 或 V4.5 模型。先用預設尺寸，張數選 1。把下面這行放進基礎提示詞，暫時留空角色框。

~~~text
train station, night, rain, empty platform, streetlight, reflection, wide shot
~~~

**2.** 看生成按鈕附近的預計用量和可用額度。確認後點「生成」。中間畫布出現結果後，從右側歷史記錄開啟大圖。

**3.** 在設定的「儲存與圖庫」確認儲存位置，在本地畫廊找到原圖。點「複用參數」，把 `rain` 換成 `snow`，確認本次費用後再生成。保留原檔案，截圖通常無法讀回參數。

## 不想先花額度，也能熟悉這三個入口

用遊客模式新增一個已有圖片的小資料夾，在畫廊試日期篩選和雙圖對比。再到標籤百科搜 `train station`，把站臺、反光、長椅存進積木。回生圖頁插入它，試著在固定和隨機之間切換。到這裡都不必點「生成」。

## 動手試一輪

留一張可以找回來的首圖。用一件黃色外套和空車站做題，生成前記下模型、尺寸和單張估算。完成後在本地畫廊按今天的日期找到原件，開啟右側核對種子，再回到生圖頁。下次即使忘了自己寫過什麼，也有一條回去的路。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [08 鏡頭語言](../../lab/zh-TW/08-camera.md) · [10 色彩實驗](../../lab/zh-TW/10-palette.md)

**接下來**　[生圖參數與多角色構圖](generation.md) · [本地畫廊與參數複用](gallery.md) · [費用、備份與常見問題](faq.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
