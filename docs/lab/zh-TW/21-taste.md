[專案首頁](../../../README.zh-TW.md)　/　[教程目錄](../../guide/zh-TW/README.md)　/　[創意玩法實驗室](README.md)

<p align="center"><a href="../zh-CN/21-taste.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/21-taste.md">English</a> · <a href="../ja/21-taste.md">日本語</a> · <a href="../ko/21-taste.md">한국어</a></p>

# 21 · 個人審美檔案，先遮住畫師名

用三張公開樣圖練習讀色，再從自己的收藏和落選圖裡找偏好。

**操作入口**　[本地畫廊與參數複用](../../guide/zh-TW/gallery.md) · [本機語義檢索與以圖搜圖](../../guide/zh-TW/rag.md) · [無限畫布與歷史記錄](../../guide/zh-TW/canvas.md)

## 從哪裡開始

先看下方三幅作品，每張只看三秒。記下第一眼落在哪裡、人物佔畫面多少、哪一塊最亮。給「最想掛牆上」和「最想借來畫下一張」各投一票。

### 公開作品觀察

<table>
  <tr>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c01.jpg"><img src="../../../assets/images/explore-example-c01.jpg" alt="薄荷綠色遺蹟中的小小身影" width="100%"></a><br><sub>A · 薄荷綠色遺蹟中的小小身影</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c04.jpg"><img src="../../../assets/images/explore-example-c04.jpg" alt="深藍水邊的白裙" width="100%"></a><br><sub>B · 深藍水邊的白裙</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c12.jpg"><img src="../../../assets/images/explore-example-c12.jpg" alt="粉色背景的近大遠小" width="100%"></a><br><sub>C · 粉色背景的近大遠小</sub></td>
  </tr>
</table>

三幅圖來自倉庫的畫風探索樣例。它們的題材和構圖不同，適合練習觀察。僅憑這些圖無法判斷某個標籤或參考強度的效果。

<details>
<summary>看過再展開，復算兩組像素佔比</summary>

按 A、B、C 順序，RGB 三個通道都至少為 200 的像素分別佔 12.6%、1.3%、12.5%。同一像素最大與最小通道相差至少 96 的佔 0.8%、22.1%、68.1%。這是兩種粗略的計數方式，閾值由本練習設定。它們沒有衡量美感，也無法代替人眼感受到的亮度。

在倉庫根目錄用裝有 Pillow 的 Python 執行。每行依次輸出圖號、淺亮佔比和通道差值較大的佔比。

~~~python
from PIL import Image

for number in ('01', '04', '12'):
    with Image.open(f'assets/images/explore-example-c{number}.jpg') as src:
        rgb = src.convert('RGB')
        pixels = list(rgb.get_flattened_data() if hasattr(rgb, 'get_flattened_data') else rgb.getdata())
    light = sum(min(p) >= 200 for p in pixels)
    spread = sum(max(p) - min(p) >= 96 for p in pixels)
    print(number, round(100 * light / len(pixels), 1), round(100 * spread / len(pixels), 1))
~~~

</details>

## 動手做與對照

**1.** A 的斜坡把人襯得很小，B 的白裙被深藍海面托出來，C 靠近鏡頭的腿切過大片粉色。試著用手遮住三個人物，再投一次。排名會不會變？

**2.** 展開測量說明。A 和 C 的淺亮像素佔比接近，強色差區域卻相差很大。把「我喜歡明亮」拆成「大片淺底」「深底亮點」「強烈撞色」，挑一句最接近的。

**3.** 從同一時期抽六張收藏，再取同題材六張未收藏。隱藏參數，逐對選一張並寫原因。最後才查畫師串，在兩組裡分別數同一種特徵出現幾次。

<details>
<summary>本地畫廊與圖片資訊</summary>

<a href="../../images/readme/zh/gallery.webp"><img src="../../images/readme/zh/gallery.webp" alt="本地畫廊與圖片資訊" width="100%"></a>

<sub>截圖使用 3.0 實際介面和演示資料，畫師名、提示詞、餘額及對話僅供示意。</sub>

</details>

### 試寫一頁實驗筆記

如果第一票選 A，第二票選 C，先寫「掛牆想看空間，畫下一張想學動作」。試把 C 的低機位放進 A 的遺蹟，觀察巨物的壓迫感會不會吃掉人物的衝勁。

### 哪裡容易跑偏

未收藏有時只是忘了點星。把拿不準的樣本移到待定，換一批題材複查，別把一場連抽當成長久口味。

### 再往前走一步

給下次創作寫一條可推翻的預測，例如「即使沒有人物，我仍會選暗藍底上的小塊白光」。留一張故意違反它的圖。

**[這次留下什麼](README.md#sheet)**　樣本來源及篩選條件 / 入選理由 / 一個反例 / 新收藏集或下次題目

## 順著這個思路繼續

- [23 創作習慣分析，畫得最多的真是最喜歡的嗎？](23-habits.md)
- [27 讓 Agent 做畫風研究員，找出柔光從哪裡來](27-researcher.md)

---

[← 上一篇](20-pixel.md) · [圖庫與審美](README.md#g5) · [創意玩法實驗室](README.md) · [下一篇 →](22-salvage.md)
