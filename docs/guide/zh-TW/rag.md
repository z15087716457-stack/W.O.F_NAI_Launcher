[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/rag.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/rag.md">English</a> · <a href="../ja/rag.md">日本語</a> · <a href="../ko/rag.md">한국어</a></p>

# 本機語義檢索與以圖搜圖

記得「雨夜裡一盞橙色路燈」，忘了檔名和英文提示詞？圖庫索引可以按畫面找圖。普通檔名搜尋和標籤自動補全不需要這套元件。

## 先建一個需要的索引

**1.** 開啟「設定 → 語義檢索」。Windows 有相容 NVIDIA 顯示卡時可選 CUDA，否則先試 CPU。Apple 晶片 Mac 使用自動環境，Intel Mac 可指定相容的 Python。先完成環境檢查。

**2.** 安裝 EmbeddingGemma 2，或指定已有模型目錄，等待校驗完成。開啟總開關，在圖庫這一行點「建立索引」，看清將處理的範圍和數量後開始。

**3.** 圖片多時可以暫停，已處理部分先用起來。恢復時選「繼續」。要從頭計算才用「重建」。清除某個索引會移除該來源的檢索資料，原圖仍在。

<a href="../../../docs/images/readme/zh/settings-rag.webp"><img src="../../../docs/images/readme/zh/settings-rag.webp" alt="語義檢索與索引狀態" width="100%"></a>

## 選擇匹配方式

- 在畫廊的 RAG 選單選「僅畫面」，輸入「雨夜裡一盞橙色路燈」。找相似構圖時選「選擇圖片找相似」，用一張樣圖替代描述。

- 知道生成時用了哪些詞，選「參數」。想同時參考圖和文字，選「綜合」。沒有生成資訊的圖優先用「僅畫面」。

標籤、百科、積木和圖庫分別建索引。查不到結果時先核對來源和已索引數量。向量計算在本機進行。另行使用遠端助手分析結果時，被引用的材料會隨請求傳送給所選模型。

**接下來**　[本地畫廊與參數複用](gallery.md) · [自動補全與標籤百科](tags-wiki.md) · [NAI Agent 影像助手](nai-agent.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
