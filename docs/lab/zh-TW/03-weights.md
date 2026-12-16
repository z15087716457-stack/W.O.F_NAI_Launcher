[專案首頁](../../../README.zh-TW.md)　/　[教程目錄](../../guide/zh-TW/README.md)　/　[創意玩法實驗室](README.md)

<p align="center"><a href="../zh-CN/03-weights.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/03-weights.md">English</a> · <a href="../ja/03-weights.md">日本語</a> · <a href="../ko/03-weights.md">한국어</a></p>

# 03 · 畫師權重怎麼調，線條變粗之前先變了什麼？

做一條三檔對照帶，找出保留鉛筆顆粒又不讓陰影糊成一片的可用區間。

**操作入口**　[提示詞積木](../../guide/zh-TW/blocks.md) · [法典圖鑑與線上畫廊](../../guide/zh-TW/codex.md) · [生圖參數與多角色構圖](../../guide/zh-TW/generation.md)

## 從哪裡開始

固定一位主畫師，把待測的另一位單獨放進可調權重的一項。下方三行分別使用，只在每行後面加相同的畫師組合。若測試畫師權重，先僅用第一行作共同底稿。

### 提示詞素材

~~~text
pencil drawing, ceramic cup, handle, folded napkin, cast shadow
pencil drawing, wire basket, white cloth, cast shadow
pencil drawing, curly hair, white collar, side light
~~~

## 動手做與對照

**1.** 在中轉站或提示詞框中把第二位的權重調為 0.7、1.0、1.3 三檔。每檔只做一張，同種子、同尺寸。把數字寫在各自的記錄裡，避免把係數當普通文字寫入提示詞。

**2.** 先看把手內側的負空間，再看餐巾陰影的網紋。寫下兩件事各自從哪一檔開始變。如果把手還很清楚但紙紋消失了，記錄這個先後順序。

**3.** 若 1.0 太淡、1.3 太重，只補一檔 1.15。找到適合的區間後，把上限、最常見值和下限填進隨機塊，先看四次文字預覽，確認抽到的權重在範圍內。

<details>
<summary>隨機權重分佈與抽取預覽</summary>

<a href="../../images/readme/zh/blocks-rules.webp"><img src="../../images/readme/zh/blocks-rules.webp" alt="隨機權重分佈與抽取預覽" width="100%"></a>

<sub>截圖使用 3.0 實際介面和演示資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

</details>

### 試寫一頁實驗筆記

示例記錄「0.7 杯把完整，影子平。1.0 影子有排線。1.3 杯把中間封死」。如果目標是漫畫縮印，先拿 1.0 做小尺寸檢查，原圖上的排線可能在縮印時併成黑塊。

### 哪裡容易跑偏

三張差不多時，查最終提示詞裡該標籤是否出現兩次、塊是否停用。若中間檔反而最重，換種子重測。權重和視覺變化未必呈直線關係。

### 再往前走一步

把選中的中間檔用到金屬籃和捲髮上。如果細線密集時更容易糊，另存一份適合複雜紋理的弱權重版本。

**[這次留下什麼](README.md#sheet)**　實際畫師串和權重 / 對照圖編號 / 換題材後仍保留的特徵

## 順著這個思路繼續

- [02 畫師消融實驗，拿掉誰，玻璃才失去透明感？](02-ablation.md)
- [05 反常識混搭，給工業廢墟配一本兒童繪本的顏色](05-collisions.md)

---

[← 上一篇](02-ablation.md) · [畫風研究](README.md#g1) · [創意玩法實驗室](README.md) · [下一篇 →](04-transfer.md)
