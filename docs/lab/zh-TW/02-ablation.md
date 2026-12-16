[專案首頁](../../../README.zh-TW.md)　/　[教程目錄](../../guide/zh-TW/README.md)　/　[創意玩法實驗室](README.md)

<p align="center"><a href="../zh-CN/02-ablation.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/02-ablation.md">English</a> · <a href="../ja/02-ablation.md">日本語</a> · <a href="../ko/02-ablation.md">한국어</a></p>

# 02 · 畫師消融實驗，拿掉誰，玻璃才失去透明感？

逐項移除標籤、再放回來，區分單個畫師的貢獻和兩位畫師共同出現時的效果。

**操作入口**　[畫風探索與選育](../../guide/zh-TW/style-explore.md) · [提示詞積木](../../guide/zh-TW/blocks.md) · [無限畫布與歷史記錄](../../guide/zh-TW/canvas.md)

## 從哪裡開始

找一張喜歡的原圖，複用參數後另存完整配方。選其中四個畫師標籤，按原順序記作 A、B、C、D。下方是可替換的靜物題。字母只用來記筆記。

### 提示詞素材

~~~text
still life, glass bottle, striped cloth behind glass, single pear, plain wall, morning light
~~~

## 動手做與對照

**1.** 把四位畫師分成四個臨時塊。讓條紋從瓶子背後穿過去。鎖種子，保留總圖，先給「透明」定個可見標準，例如透過瓶身能否看見錯位的條紋。

**2.** 從完整版本出發，先停用 A，恢復後再停用 B。預算有限就先做這兩次。把圖釘在畫布上，同倍率只比較瓶身中央和邊緣。

**3.** 若兩次都丟了折射，補一版只留 C、D，再依次加回 A、B。用第二顆種子複查最明顯的一對。保留原權重、括號和順序，防止刪標籤時連帶改了相鄰詞。

<details>
<summary>鎖定抽取結果</summary>

<a href="../../images/readme/zh/blocks-locked.webp"><img src="../../images/readme/zh/blocks-locked.webp" alt="鎖定抽取結果" width="100%"></a>

<sub>截圖使用 3.0 實際介面和演示資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

</details>

### 試寫一頁實驗筆記

若 ABCD 和 BCD 都有折射，ACD 和 CD 都沒有，下一輪先單獨比 B 與空白基準。現階段只知道 B 在這幾組裡很關鍵，單用它會怎樣還沒測。

### 哪裡容易跑偏

如果去掉 A 後連瓶子都不見了，這張只能記錄為「構圖改變」。換更簡單的背景重測。兩顆種子結果相反時，在卡片上註明條件，不給畫師貼永久標籤。

### 再往前走一步

把玻璃瓶換成浸水的瓷磚。若留下的只有亮白小點，你發現的也許是高光處理。把「折射」和「高光」分別存成兩條待驗證的筆記。

**[這次留下什麼](README.md#sheet)**　實際畫師串和權重 / 對照圖編號 / 換題材後仍保留的特徵

## 順著這個思路繼續

- [03 畫師權重怎麼調，線條變粗之前先變了什麼？](03-weights.md)
- [04 一套畫風過八關，換了題材還能認出來嗎？](04-transfer.md)

---

[← 上一篇](01-breed.md) · [畫風研究](README.md#g1) · [創意玩法實驗室](README.md) · [下一篇 →](03-weights.md)
