[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/references.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/references.md">English</a> · <a href="../ja/references.md">日本語</a> · <a href="../ko/references.md">한국어</a></p>

# 圖生圖、Vibe 與精準參考

把圖片拖進生圖視窗，先決定希望下一張保留什麼。只想取回提示詞和參數時，選擇讀取生成資訊。

## 按目標選入口

- **圖生圖**　沿用草稿或照片的大致構圖。載入底圖，提示詞描述想得到的畫面，先小幅調整重繪強度。強度提高後，更容易偏離原有輪廓。

**模型支援**　V4 可用 Vibe。V4.5 可在 Vibe 和精準參考之間選擇。V5 使用精準參考，支援單獨參考服裝。Vibe 當前不支援 V5。

- **Vibe 風格遷移**　需要接近樣圖的顏色和筆觸時，從 Vibe 庫選圖，檢視當前模型的編碼狀態，調整資訊提取量和強度。首次編碼可能產生費用，保留可複用的編碼。

- **精準參考**　V4.5 可選角色、風格或兩者。V5 還能單獨指定服裝，或讓角色參考同時帶上衣服。確認每張圖右邊的類型和啟用狀態。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/refs-vibe.webp"><img src="../../../docs/images/readme/zh/refs-vibe.webp" alt="Vibe 參考庫" width="100%"></a><br><sub>Vibe 參考庫</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/refs-precise.webp"><img src="../../../docs/images/readme/zh/refs-precise.webp" alt="精準參考的類型與強度" width="100%"></a><br><sub>精準參考的類型與強度</sub></td>
  </tr>
</table>

## 實例　讓角色換一件雨衣

**1.** 選擇 V5。第一張設為角色參考，關掉「同時參考服裝」。第二張用雨衣的參考圖，類型選「服裝」。

**2.** 提示詞寫人物動作和環境，去掉與新衣服衝突的描述。先出一張看臉和衣領。若衣服沒跟上，只調服裝參考強度再比。

## 參考圖沒生效時

同時掛載兩類參考時，精準參考優先於 Vibe。V5 局部重繪會暫停精準參考，有效精準參考也可能讓 Turbo 切到 Full。檢查模式、暫停標記、實際生效的參考和重新計算的消耗。

## 給角色做一張參考診斷表

固定相同的模型、角色描述和種子，分別試無參考、只掛角色、只掛衣服、兩者都掛。每張表格裡單獨記臉、髮型、衣領、袖口四項。單掛時都好、一起掛就跑偏，先看角色圖是否也在參考服裝，再調整其中一項的強度。試驗中人物變得太像參考圖的姿勢，可以換一張背景更乾淨、動作更中性的參考。

## 動手試一輪

做一份參考清單。按圖片順序記下「想借什麼、最不希望帶進什麼、實際啟用類型」。讓一張夜景提供冷光時，先用白牆和勺子檢查會不會連招牌都帶來。換模型時重新看生效狀態，再比較強度。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [12 換裝圖鑑](../../lab/zh-TW/12-wardrobe.md) · [16 Vibe 配方](../../lab/zh-TW/16-vibe.md)

**接下來**　[局部重繪、導演工具與放大](image-tools.md) · [生圖參數與多角色構圖](generation.md) · [本地畫廊與參數複用](gallery.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
