[專案首頁](../../../README.zh-TW.md)　/　[教程目錄](../../guide/zh-TW/README.md)　/　[創意玩法實驗室](README.md)

<p align="center"><a href="../zh-CN/20-pixel.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/20-pixel.md">English</a> · <a href="../ja/20-pixel.md">日本語</a> · <a href="../ko/20-pixel.md">한국어</a></p>

# 20 · 像素遊戲資產，背包裡一眼認出三把鑰匙

把大圖裡的裝飾減到 32 × 32 仍有用，驗證像素對齊、輪廓和讀圖順序。

**操作入口**　[局部重繪、導演工具與放大](../../guide/zh-TW/image-tools.md) · [無限畫布與歷史記錄](../../guide/zh-TW/canvas.md) · [遊戲庫與遊戲工坊](../../guide/zh-TW/games.md)

## 從哪裡開始

假設遊戲裡有鐘樓、溫室和船塢三扇門。第一行固定，再從後三行各取一個鑰匙柄。先做一把，從頭走完流程再處理整套。

### 提示詞素材

~~~text
pixel art, single brass key, centered, upright, limited palette, plain background
round clock face handle
leaf shaped handle
anchor shaped handle
~~~

## 動手做與對照

**1.** 在畫布放大檢查仿像素塊是否忽大忽小。試本機像素對齊，保留前後副本，對照斜線臺階、單像素雜點與齒槽。

**2.** 在像素編輯器裁邊，統一軸線和留白，按專案需要整理成 32 × 32。縮放用最近鄰，再手修最細的鑰匙齒。對齊工具不會替你決定哪些細節該刪。

**3.** 三把都填成純黑看剪影，再放回淺色與暗色背包格。快速報出各自對應的門。只有顏色在區分時，把葉柄拉長、錨爪向外張開。

<details>
<summary>放大選項</summary>

<a href="../../images/readme/zh/tools-upscale.webp"><img src="../../images/readme/zh/tools-upscale.webp" alt="放大選項" width="100%"></a>

<sub>截圖使用 3.0 實際介面和演示資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

</details>

### 試寫一頁實驗筆記

試給 32 格寬的圖示左右各留 2 格，鑰匙最寬處最多 28 格。若錨尖伸到邊界，先收短兩側，別把整把鑰匙縮小到和另外兩把不一樣。

### 哪裡容易跑偏

細孔被填滿就減少外圈紋飾，放大孔。最終在 1 倍與整數倍顯示下複查，關閉預覽平滑。

### 再往前走一步

把鑰匙柄輪廓刻在門楣，玩家看圖就能配對。額外保留一把缺角的版本作為誤導線索。

**[這次留下什麼](README.md#sheet)**　原件編號 / 處理順序與強度 / 局部放大結果 / 實際使用尺寸下的檢查

## 順著這個思路繼續

- [19 透明素材，玻璃燈籠該留下多少背景？](19-alpha.md)
- [32 視覺小說，一間候船室演出兩個結局](32-visual-novel.md)

---

[← 上一篇](19-alpha.md) · [影像實驗](README.md#g4) · [創意玩法實驗室](README.md) · [下一篇 →](21-taste.md)
