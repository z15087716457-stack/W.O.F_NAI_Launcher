[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# 提示詞翻譯

提示詞翻譯讓你在英文原文旁核對意思，生成和複製仍然使用原文。只想查單個標籤時，也可以直接用離線百科。

## 設定翻譯服務

**1.** 在「設定 → 模型與介面」新增服務商，填寫地址和憑證，選一個能處理文本的模型。也可連線已執行的本機 Ollama。

**2.** 開啟「功能分配」，給「提示詞翻譯」指定模型。標籤翻譯和百科翻譯有單獨的選擇項。遠端模型會接收待譯文本，費用由服務商結算。

<a href="../../../docs/images/readme/zh/settings-models.webp"><img src="../../../docs/images/readme/zh/settings-models.webp" alt="模型與功能分配" width="100%"></a>

## 兩種模式各試一次

- **輕量翻譯**　在提示詞工具欄選輕量模式，輸入 `rain, warm light, wet pavement` 並點翻譯。把 `warm` 改成 `cold`，看到待更新標記後選「翻譯新增 / 改動內容」。其他詞的譯文會保留。

- **翻譯塊**　在翻譯按鈕旁的選單切換。點譯文開啟雙向編輯窗，把「陰雨天的站臺」轉回英文，檢查模型是否誤改人名、數字和權重，滿意再應用。中鍵可在原文和譯文間切換。

<a href="../../../docs/images/readme/zh/translation.webp"><img src="../../../docs/images/readme/zh/translation.webp" alt="提示詞翻譯" width="100%"></a>

自動補譯預設關閉。開啟後會優先查快取，停筆後補譯改動部分。若某個畫師名被當成普通詞，核對標籤類別、別名和命中術語。若整段沒有返回，先看功能分配和服務商錯誤。

## 看懂一段帶權重的舊提示詞

用 `1.2::warm light, window light::` 試一下。顯示譯文後對照原文，檢查數值、雙冒號和片語邊界。只改第二個詞，再用補譯。碰到畫師名和普通詞同名，先到百科看標籤類別，保留確認過的原拼寫。

## 動手試一輪

拿「她看著玻璃裡的人」試譯。你想要玻璃另一側的陌生人，還是她自己的倒影？分別寫成兩句，核對譯文保留了人物數量、視線方向和玻璃兩側的關係。先把這個區別寫清，再考慮給關鍵詞加權。

[創意玩法實驗室](../../lab/zh-TW/README.md) · [06 世界觀抽籤](../../lab/zh-TW/06-world-draw.md) · [08 鏡頭語言](../../lab/zh-TW/08-camera.md)

**接下來**　[自動補全與標籤百科](tags-wiki.md) · [提示詞積木](blocks.md) · [NAI Agent 影像助手](nai-agent.md)

---

[專案首頁](../../../README.zh-TW.md)　/　[教學目錄](README.md)
