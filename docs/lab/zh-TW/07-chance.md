[專案首頁](../../../README.zh-TW.md)　/　[教程目錄](../../guide/zh-TW/README.md)　/　[創意玩法實驗室](README.md)

<p align="center"><a href="../zh-CN/07-chance.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/07-chance.md">English</a> · <a href="../ja/07-chance.md">日本語</a> · <a href="../ko/07-chance.md">한국어</a></p>

# 07 · 給日常插畫埋一個低機率事件

在普通街角偶爾出現第二個月亮。用可控的偶然性找下一張圖的故事開頭。

**操作入口**　[提示詞積木](../../guide/zh-TW/blocks.md) · [無限畫布與歷史記錄](../../guide/zh-TW/canvas.md) · [本地畫廊與參數複用](../../guide/zh-TW/gallery.md)

## 從哪裡開始

首行放基礎提示詞，後面三行作為一個隨機事件塊的三個候選。用完整片語保護逗號，每次抽一項。出現機率和詞的強調權重分別調整。

### 提示詞素材

~~~text
quiet street corner, closed bakery, evening sky, reflective windows
1::two moons, pale sky::
1::paper fish floating in the air::
1::a single glowing footprint, sidewalk::
~~~

## 動手做與對照

**1.** 先把事件塊設成必定出現，單獨試驗某一項是否能被模型讀懂。把月亮放進有大片天空的構圖。先看文字預覽，找到合適的項再考慮出圖。

**2.** 調回 15% 作為練習值。這個機率管的是整塊會不會被抽到。即使寫進最終提示詞，畫面也可能沒出現它。記錄「詞出現」與「圖上可見」兩列。

**3.** 抽到雙月後鎖住這次結果，把視角移到櫥窗。嘗試只在玻璃倒影裡留下第二個月亮。接著換成店主開門的清晨，保留一處夜裡留下的線索。

<details>
<summary>生圖頁塊側欄</summary>

<a href="../../images/readme/zh/blocks-dock.webp"><img src="../../images/readme/zh/blocks-dock.webp" alt="生圖頁塊側欄" width="100%"></a>

<sub>截圖使用 3.0 實際介面和演示資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

</details>

### 試寫一頁實驗筆記

假設每次獨立重抽，15% 的事件塊連續十次沒出現的機率約為 0.85¹⁰ ≈ 19.7%。若三項等可能，指定的「雙月」每次寫入文字的機會只有 5%。同一請求裡的多張圖片共用一次抽取。

### 哪裡容易跑偏

連續幾次沒抽到很正常。想看指定結果就臨時固定那項。事件過多時，把互斥的三個故事放進同一池，別讓三個獨立塊同時搶主角。

### 再往前走一步

做一對找不同插畫。先保留普通版，再在同一底圖上用局部重繪增加一個異象。把事件塊存成「讓觀眾多看三秒」。

**[這次留下什麼](README.md#sheet)**　固定塊 / 變化行或抽取結果 / 預想畫面 / 實際第一眼看到的東西

## 順著這個思路繼續

- [06 抽出一個能住人的世界，給沒有海的城市設計港口](06-world-draw.md)
- [26 讓 Agent 做美術指導，策劃十二個月的海上郵局](26-direction.md)

---

[← 上一篇](06-world-draw.md) · [提示詞創作](README.md#g2) · [創意玩法實驗室](README.md) · [下一篇 →](08-camera.md)
