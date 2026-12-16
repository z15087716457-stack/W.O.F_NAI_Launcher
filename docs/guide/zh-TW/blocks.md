[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/blocks.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/blocks.md">English</a> · <a href="../ja/blocks.md">日本語</a> · <a href="../ko/blocks.md">한국어</a></p>

# 提示詞積木

積木是一組能反覆插入提示詞的內容。試著做一個「雨夜通勤」系列，人物不變、衣服輪換、背景隨機。

## 拆成三個積木

**1.** 選中 `short hair, green eyes`，右鍵「存為塊」，命名為「通勤者」。也能到「提示詞塊」新增。插入後點塊卡，模式選「固定」，每次帶入全部詞。

**2.** 新增「衣服」，逐行貼上下面三項。逗號通常會拆開詞項，用 `1::…::` 把整套衣服作為一個選項。插入角色欄，選擇「順序」。

~~~text
1::yellow raincoat, rain boots::
1::white sweater, long skirt::
1::school uniform, blue ribbon::
~~~

**3.** 把 `train station`、`bus stop`、`crosswalk` 分成三項存為「背景」，放在基礎提示詞裡。選「隨機」，數量設 1，出現機率設 100%。生成前檢查三塊當前的抽取結果。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-sequential.webp"><img src="../../../docs/images/readme/zh/blocks-sequential.webp" alt="順序與下一項" width="100%"></a><br><sub>順序與下一項</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-random.webp"><img src="../../../docs/images/readme/zh/blocks-random.webp" alt="隨機抽取設定" width="100%"></a><br><sub>隨機抽取設定</sub></td>
  </tr>
</table>

## 控制下一次抽取

- 順序塊按**請求**推進。一次生成四張會共用一套衣服。用左右箭頭回到上一套，鎖住滿意的項，重抽背景。要讓背景偶爾出現，降低出現機率。

- 隨機塊可以另設權重範圍。抽到哪一項由抽取設定決定，抽到後強調多少由權重控制。第一次比較時先固定權重，分開測試兩個變數。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-locked.webp"><img src="../../../docs/images/readme/zh/blocks-locked.webp" alt="鎖定抽取結果" width="100%"></a><br><sub>鎖定抽取結果</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-dock.webp"><img src="../../../docs/images/readme/zh/blocks-dock.webp" alt="生圖頁塊側欄" width="100%"></a><br><sub>生圖頁塊側欄</sub></td>
  </tr>
</table>

## 保留原塊，另存一份畫風

只用一次可以直接插入純文本。想在草稿裡試改，使用臨時塊，隨時對比或還原原塊。定稿後另存為新塊，帶上畫師串、配套負面詞和參數。把幾張成圖拖進編輯器，調整封面和預覽順序。

<a href="../../../docs/images/readme/zh/blocks-library.webp"><img src="../../../docs/images/readme/zh/blocks-library.webp" alt="帶預覽的積木庫" width="100%"></a>

## 隨機權重怎麼設才有驚喜又不常失控？

給兩個畫師各設一個試驗範圍，比如最小 0.6、最常見 0.9、最大 1.3。先選「集中」看四次預覽，再選「發散」看差異。希望偶爾出現很強的線條，就增加偏高一側的離散。幾位畫師碰巧同時抽到高權重時，試試軟平衡，讓總量別偏得太遠。數值只是練習用的起點。

<a href="../../../docs/images/readme/zh/blocks-rules.webp"><img src="../../../docs/images/readme/zh/blocks-rules.webp" alt="隨機權重分佈與抽取預覽" width="100%"></a>

先鎖住抽到的畫師，再單獨重抽背景。反過來也試一次。把最喜歡的兩版各存一份，寫清哪些是刻意鎖定、哪些靠隨機，隔一週還能接著調。

## 動手試一輪

把白天、深夜放在時間塊，把點亮的路燈和熄滅的招牌捆成一個候選。先讀幾輪預覽，記錄衝突組合。若某兩項必須同時出現，儲存成一個完整片語。把偶然抽中的好組合連同實際展開文字一起記下來。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [06 世界觀抽籤](../../lab/zh-TW/06-world-draw.md) · [07 低機率事件](../../lab/zh-TW/07-chance.md)

**接下來**　[畫風探索與選育](style-explore.md) · [提示詞翻譯](translation.md) · [NAI Agent 影像助手](nai-agent.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
