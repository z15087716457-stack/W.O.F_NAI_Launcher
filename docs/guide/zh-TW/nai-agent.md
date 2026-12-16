[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/nai-agent.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/nai-agent.md">English</a> · <a href="../ja/nai-agent.md">日本語</a> · <a href="../ko/nai-agent.md">한국어</a></p>

# NAI Agent 影像助手

NAI Agent 是生圖頁裡的影像助手，3.0 內建 Pi 1.9.0。先讓它只讀分析一張圖，再看它怎樣把改動送回提示詞框。

## 接入模型，選擇權限

**1.** 在「設定 → 模型與介面」設定支援工具呼叫的模型。要它看圖時還需視覺能力。模型服務與 NovelAI 生圖帳號分開設定、分開計費。

**2.** 在生圖或畫風探索頁開啟 NAI Agent 側欄，底部選模型和「只讀」。拖入一張圖，或用 @ 引用。讓它對照當前提示詞，列出三處影響光線的詞，先不寫入。

<a href="../../../docs/images/readme/zh/gen-agent.webp"><img src="../../../docs/images/readme/zh/gen-agent.webp" alt="畫布旁的影像助手" width="100%"></a>

## 先看改動，再提交

> 保留角色、畫師和構圖。把光線拆成清晨、正午、黃昏三組，做成提示片語卡，先不要生成。

**1.** 切換到「詢問」後傳送上面的要求。點開各項核對角色、負面詞和光線，只匯入其中一版試試。組卡匯入不替你換模型和參考圖，記得檢查原有輸入。

**2.** 對長提示詞，可以請它先分成角色、環境和光線三個臨時塊。在差異卡里檢視刪改，特別留意原先的權重和角色歸屬。只想聽建議時切回只讀。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-promptset.webp"><img src="../../../docs/images/readme/zh/agent-card-promptset.webp" alt="提示片語卡" width="100%"></a><br><sub>提示片語卡</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-diff.webp"><img src="../../../docs/images/readme/zh/agent-card-diff.webp" alt="提示詞差異卡" width="100%"></a><br><sub>提示詞差異卡</sub></td>
  </tr>
</table>

「匯入」只把提示詞送回編輯器。直接點組卡某一幕的「生成」會發起這一幕的單張生成。試改某一幕可以點名要求只改該項，核對新版本的標記。想把分鏡留給下次用，在卡片選單裡存為順序積木。

## 確認用量與工具範圍

「自動」可直接處理常規工作區修改，「完全權限」還執行檔與命令操作。內建助手發起生圖或雲端影像操作時，逐次檢視價格卡，核對動作、張數、餘額和估算後再決定。顯示零費用也需要確認。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-gate.webp"><img src="../../../docs/images/readme/zh/agent-card-gate.webp" alt="操作確認" width="100%"></a><br><sub>操作確認</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-images.webp"><img src="../../../docs/images/readme/zh/agent-card-images.webp" alt="本輪結果" width="100%"></a><br><sub>本輪結果</sub></td>
  </tr>
</table>

在聊天框用 / 檢視命令和技能，長會話可用 `/compact` 壓縮上下文。設定中的 MCP 擴展可用工具。需要外部 Agent 或 Krita 時，開啟「橋接與整合」核對授權範圍。外部橋接可準備圖片草稿，實際生成在 Studio 內發起。

## 把助手用成審圖搭檔

> 對照這兩張圖，先說你能直接看到的差別，再列可能的原因。把主觀偏好單獨放。只提三個能分開驗證的改法，先從不需要重新生成的辦法開始。

例如先裁掉左邊一截，再把背景換成中性灰確認觀感，最後才去調整需要重繪的部分。想保留這種工作習慣，可以把審圖順序寫成自己的 Skill，讓助手每次按同一張清單核對。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-ask.webp"><img src="../../../docs/images/readme/zh/agent-card-ask.webp" alt="助手主動詢問" width="100%"></a><br><sub>助手主動詢問</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-settings.webp"><img src="../../../docs/images/readme/zh/agent-card-settings.webp" alt="設定變更預覽" width="100%"></a><br><sub>設定變更預覽</sub></td>
  </tr>
</table>

## 動手試一輪

把「請幫我改得好看些」改成「保留人物和藍傘，只提兩種能讓車站更空曠的辦法，列出需要刪的詞和可能失去的細節」。先唯讀拿建議，再選一條做差異卡。看到人物詞被改，先要求縮小範圍。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [26 美術指導](../../lab/zh-TW/26-direction.md) · [29 分鏡設計師](../../lab/zh-TW/29-storyboard.md)

**接下來**　[提示詞積木](blocks.md) · [本機語義檢索與以圖搜圖](rag.md) · [費用、備份與常見問題](faq.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
