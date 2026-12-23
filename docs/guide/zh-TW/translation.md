[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# 提示詞翻譯

提示詞翻譯讓你在英文原文旁核對意思，生成和複製仍然使用原文。只想查單個標籤時，也可以直接用離線百科。

## 輕量翻譯

輕量翻譯預設開啟，在標籤下方顯示本機精確比對的譯名。點選翻譯圖示可隱藏或顯示。翻譯塊保留模型翻譯和雙向編輯。

輸入 `1girl, 1.2::blue eyes::, long hair`，找到的標籤下方會顯示簡短譯名。`blue eyes` 和 `blue_eyes` 會找到相同的標籤。查無譯名時只顯示原文，不會呼叫模型。

## 設定翻譯塊

**1.** 在「設定 → 模型與介面」新增服務商，填寫地址和憑證，選一個能處理文本的模型。也可連線已執行的本機 Ollama。

**2.** 開啟「功能分配」，給「提示詞翻譯」指定模型。標籤翻譯和百科翻譯有單獨的選擇項。遠端模型會接收待譯文本，費用由服務商結算。

<a href="../../../docs/images/readme/zh/settings-models.webp"><img src="../../../docs/images/readme/zh/settings-models.webp" alt="模型與功能分配" width="100%"></a>

## 使用翻譯塊

- **翻譯塊**　在翻譯按鈕旁的選單切換。點譯文開啟雙向編輯窗，把「陰雨天的站臺」轉回英文，檢查模型是否誤改人名、數字和權重，滿意再應用。中鍵可在原文和譯文間切換。

<a href="../../../docs/images/readme/zh/translation.webp"><img src="../../../docs/images/readme/zh/translation.webp" alt="提示詞翻譯" width="100%"></a>

配圖為舊版介面。需要依上下文翻譯整句時，可切換至翻譯塊。

**接下來**　[自動補全與標籤百科](tags-wiki.md) · [提示詞積木](blocks.md) · [NAI Agent 影像助手](nai-agent.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
