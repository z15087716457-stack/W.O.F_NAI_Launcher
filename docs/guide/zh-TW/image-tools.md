[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/image-tools.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/image-tools.md">English</a> · <a href="../ja/image-tools.md">日本語</a> · <a href="../ko/image-tools.md">한국어</a></p>

# 局部重繪、導演工具與放大

想修一處袖口，先把原圖留好，用遮罩重畫。要提線稿或去背景，直接選導演工具。等構圖和細節都定下來，再做放大。

## 局部重繪與擴圖

**1.** 從原圖開啟局部重繪編輯器。放大袖口，用畫筆塗出要重畫的區域，稍帶一點相鄰布料。用橡皮擦掉誤選的手指和背景。大塊輪廓可先用套索或魔棒。

**2.** 提示詞補上 `yellow raincoat, folded cuff`。核對底圖、遮罩、強度和預估消耗，再應用並生成。按住空格檢視 OLD，檢查接縫、陰影和手指邊緣。

**3.** 需要橫向擴圖時，先在畫布尺寸工具里加寬，給新增區域和一小段接縫畫遮罩。描述延伸出去的背景。接縫明顯就回到原圖調整遮罩，避免反覆重繪整張圖。

<a href="../../../docs/images/readme/zh/tools-inpaint.webp"><img src="../../../docs/images/readme/zh/tools-inpaint.webp" alt="局部重繪編輯器" width="100%"></a>

## 導演工具與本機處理

做線稿可先清雜線，再提線和上色。做透明素材可去背景，在棋盤格上檢查髮梢。還有草圖化和表情修復。雲端工具提交前檢視費用。像素畫可用本機像素對齊整理網格。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/tools-director.webp"><img src="../../../docs/images/readme/zh/tools-director.webp" alt="導演工具" width="100%"></a><br><sub>導演工具</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/tools-upscale.webp"><img src="../../../docs/images/readme/zh/tools-upscale.webp" alt="放大選項" width="100%"></a><br><sub>放大選項</sub></td>
  </tr>
</table>

## 選擇放大方式

- **NovelAI**　雲端 2×，先核對原圖像素限制和費用。超過尺寸限制可換本機方案。

- **Real-ESRGAN**　先試內建動漫模型和 2×。需要保留透明背景時檢查輸出邊緣。本機放大不消耗 Anlas，速度取決於裝置。

- **Windows 進階放大**　在「設定 → 本機放大」看顯示卡支援情況。相容的 NVIDIA 裝置可按需設定 RTX Video 或 SeedVR2。後者需要額外模型與視訊記憶體，先查剩餘磁碟空間，試一張再批次處理。

## 做一組對話用表情，避免每張臉都變樣

從同一張中性表情的原圖各做一份驚訝、遲疑和安心。不要把剛改好的「驚訝」再當下一張底圖，反覆處理容易讓眉眼逐次偏移。把三張按對白順序鋪在畫布上，縮到遊戲裡的顯示大小。如果區別看不出來，優先調眉形和嘴角，再考慮加眼淚或紅暈。

## 動手試一輪

修手裡一隻透明杯時先做兩個遮罩草案。一個只蓋錯誤杯沿，另一個沿相鄰背景多留一圈。用 OLD 核對手指和反光線有沒有被選進去，再決定提交哪一版。匯出後同時看深淺兩色底，找透明邊緣殘留。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [18 草稿精修](../../lab/zh-TW/18-sketch.md) · [19 透明素材](../../lab/zh-TW/19-alpha.md)

**接下來**　[圖生圖、Vibe 與精準參考](references.md) · [無限畫布與歷史記錄](canvas.md) · [費用、備份與常見問題](faq.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
