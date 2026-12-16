[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/generation.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/generation.md">English</a> · <a href="../ja/generation.md">日本語</a> · <a href="../ko/generation.md">한국어</a></p>

# 生圖參數與多角色構圖

畫一張雙人站臺圖。目標是左邊的人穿紅外套，右邊的人打藍傘。先把兩人放對，再微調衣服。

## 分開寫共用場景和角色

**1.** **基礎提示詞**裡放人數、地點、時間、鏡頭和畫風。這裡用橫圖，留出左右兩人的空間。

~~~text
2girls, train station, rainy night, full body, wide shot
~~~

**2.** 加入兩個角色，第一欄寫左邊的人，第二欄寫右邊的人。將「定位」從「AI 選擇」切到「自訂」，在「角色位置」面板把兩人分別拖到左右兩側。網格模式會吸附到格子中心。

~~~text
girl, short black hair, red coat, hands in pockets
girl, long brown hair, holding blue umbrella, white jacket
~~~

**3.** 負面提示詞裡寫全圖想減少的內容，例如 `text, watermark`。特定人物的限制放在對應角色欄。先生成一張，檢查兩個人是否串色、重疊或左右互換。

<p align="center"><sub>下圖是助手的角色位置預覽。手動擺放時，在生圖頁開啟「角色位置」。</sub></p>

<a href="../../../docs/images/readme/zh/agent-card-position.webp"><img src="../../../docs/images/readme/zh/agent-card-position.webp" alt="助手顯示的角色位置" width="440"></a>

## 每次只改一個參數

- **種子**　從滿意的樣圖讀回並鎖住種子，保留模型、尺寸和取樣器，只改一個詞。固定種子便於對照，改提示詞仍可能改變構圖。

- **權重**　選中 `red coat`，用 Alt 加滾輪小幅調整。若兩個人都變紅，檢查基礎提示詞裡是否也寫了紅色，或改用角色參考。

- **尺寸、步數與張數**　先用模型預設步數、單張預覽。換尺寸可能改變構圖和可選張數。調整步數、開啟參考圖或增加張數後，重新看 V5 電池和 Anlas 估算。

## 人物位置也可以拿來擺道具

試試畫一張桌面靜物。主提示詞裡只寫俯拍、木桌和窗邊光線。第一個框選擇「其他」，寫 `open book`，拖向左下。第二個框寫 `cup of coffee`，拖向右上。把兩者的站位交換，檢查光影有沒有跟著改變。錨點是位置引導，想精確控制杯口和書角的距離，可以先畫底圖再圖生圖。

## 動手試一輪

試一次左右互換。先儲存紅衣和藍傘的雙人草稿，只交換位置點，人物框內容保持原樣。核對顏色跟著人走還是留在了原來的半邊。若兩邊都出現藍傘，檢查公共提示裡有無持傘動作，再去查人物框。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [14 多人關係](../../lab/zh-TW/14-distance.md) · [15 跨場景一致性](../../lab/zh-TW/15-continuity.md)

**接下來**　[自動補全與標籤百科](tags-wiki.md) · [圖生圖、Vibe 與精準參考](references.md) · [無限畫布與歷史記錄](canvas.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
