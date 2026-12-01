# 23:17 APK 檢查紀錄（2026-11-04）

## 結論

`dist/23-17_v0.2.0.apk` 可在本次 Android 15 / API 35 模擬器安裝、啟動、進入遊戲並操作。現有專案的遊戲程式與匯出資源沒有漏包，核心遊戲不需要外部 AI 服務即可運作。

這是「內容完整性通過、基本 Android 操作通過、仍有穩定性與實機驗證待辦」的結果，不代表所有手機或全部通關路線都已驗收。

沒有修改遊戲原始碼、匯出設定或原本 APK。新增內容為本報告及 `build/apk-review/` 的驗證資料。

## 受測檔案與環境

| 項目 | 實際結果 |
| --- | --- |
| 受測原檔 | `dist/23-17_v0.2.0.apk` |
| 大小 | 71,408,900 bytes |
| SHA-256 | `FAF9778E066C4E9604D60817A3081089B46B5714F709DB6E23CE874DFE1881AD` |
| 與 build 版本關係 | 與 `build/timeloop-release.apk` 的 SHA-256 完全相同 |
| 簽章 | apksigner 驗證成功，v2、v3 |
| package | `com.example.timeloopstation` |
| APK 內部版本 | versionName=`0.1.0`、versionCode=`1`，與檔名 v0.2.0 不一致 |
| 架構 | ARM64（arm64-v8a） |
| manifest 條件 | minSdk 24（Android 7.0）、OpenGL ES 3.0；targetSdk 36 |
| 網路 | manifest 沒有 INTERNET 權限；本次不接外部 AI |
| 執行環境 | 專案既有 pixel_api35 AVD，Android 15 / API 35，x86_64 + libndk_translation ARM64 轉譯、主機 GPU |

安裝、啟動使用上列原始 APK；沒有改用重新匯出的 x86_64 APK 代替。ARM64 轉譯下的啟動時間、幀時間不能當成實體手機效能數據。

## 打包完整性

用目前專案與同一個 Android Release preset 另外匯出「資源 ZIP」，逐一比對 APK 內資源的 SHA-256。這個 ZIP 僅供比對，沒有覆蓋交付 APK。

- 預期的 214 個資源全部存在，缺檔 0。
- 213 個檔案逐位元組相同。
- 32 份編譯後遊戲程式（GDC）全部逐位元組相同。
- NPC 設定、世界事實、主場景、貼圖、模型、資源對應及 project.binary 都在一致的比對集合內。
- 唯一位元組差異是 `.godot/uid_cache.bin`。解析後兩邊都是相同的 103 筆 UID→路徑對應，僅儲存順序不同。

因此目前已實作的車站／月台／列車、時間循環、凶手與背包、拆彈與持刀事件、制伏／說服、乘客幫手、證據與結局、存讀檔、字幕與離線對話程式均有打包。這個結論以現有實作為範圍，不把早期設計提案中的未實作玩法算成已完成。

逐檔結果：`build/apk-review/resource-comparison.csv`；摘要：`content-summary.json`；UID 解析：`apk-uids.json`、`current-uids.json`。

## 手機版與桌機版的差異

這些是目前程式對 mobile 分支的明確設定，不是匯出漏檔：

- 月台普通乘客 p0、p1 不生成，其他四位月台乘客仍生成；核心幫手 p3、p4、p5 仍在。
- 減少月台、軌道與車廂燈光，關閉陰影、泛光、顆粒與灰塵等部分效果。
- 外部 LLM 提供者在 mobile 分支停用，改用離線規則；實際 APK 詢問面板也顯示「離線規則」，並成功回覆輸入。

因此若「所有內容」指桌機每一名背景乘客與每一項畫面效果都原樣出現，手機版目前並非完全相同；核心解謎與結局內容則有包含。

## 本次實際 Android 操作

| 操作 | 結果／證據 |
| --- | --- |
| 安裝、啟動、繁體中文主選單、進入 3D 場景 | 通過；01-menu.png、02-game.png |
| 左側搖桿前進 | 通過；03-movement.png |
| 右側滑動轉視角 | 通過；14-look.png |
| 暫停選單、字幕開關顯示 | 通過；04-pause.png；未把開關持久化另作裝置測試 |
| 跳到本輪結束，爆炸結算並取得「起火的時刻」 | 通過；05-loop-end.png |
| 下一輪線索仍在、線索日誌顯示 | 通過；06-journal.png |
| 強制停止後重開，出現「繼續（第 2 輪，已有 1 條線索）」 | 通過；08-restart-menu.png |
| 點繼續回到第 2 輪的 3:00 | 通過；09-resumed.png |
| 遊玩中按 Home，返回後暫停，時間固定 22.3 秒 | 通過；10-background-repeat.png、logcat |
| 線索面板開啟時按 Home 再返回（重測） | 通過；11-journal-background-repeat.png |
| 詢問面板與離線 NPC 回覆 | 通過；12-offline-chat.png、13-offline-reply.png；輸入 hello，陳先生回覆 |
| 廣播字幕 | 實際場景可見；02-game.png |

截圖與 log 均位於 `build/apk-review/`。

## 發現與待確認項目

1. **背景返回曾持續黑畫面一次。** 第一次在開啟線索日誌、按 Android 返回鍵、Home，再由 launcher alias 返回遊戲後發生。螢幕為 Awake、App 在前景、程序仍存在，畫面持續全黑；記錄包含 `BufferQueue has been abandoned`。強制停止再開啟可恢復且存檔正常。之後從遊玩狀態、線索面板狀態各重測一次都正常。現階段是一次實際觀察到、尚未穩定重現的問題；未證實是遊戲、引擎、ARM 轉譯或模擬器圖形問題。證據：07-background-pause.png、android-full-logcat.txt。
2. **版本標示不一致。** 檔名 v0.2.0，但 APK 與 export_presets.cfg 都仍是 versionName 0.1.0、versionCode 1。下次打包應同步更新內部版本號，避免交件與更新時混淆。
3. **語音初始化有一次錯誤。** 首次廣播時記錄 `Text to Speech not initialized`；稍後 Android log 有連上 Google TTS。字幕正常，因此不能直接判定整個遊戲語音失效，也不能回報語音已驗收。需在有中文語音的實機確認首次廣播、NPC 男女聲及背景恢復。官方說明也指出文字轉語音依賴系統語音，且 Android 可能有延遲：[Godot 文字轉語音說明](https://docs.godotengine.org/en/stable/tutorials/audio/text_to_speech.html)。
4. **實機與完整流程仍未驗收。** 尚未用實體手機測效能、雙指同時移動與轉視角、中文輸入法及實際聽音效；也沒有在這份 APK 內手動走完拆彈、制伏與所有結局。這些路線的核心規則有自動測試覆蓋，不能等同 Android UI 全流程已通過。

## 自動測試

既有 `tests/test_runner.gd` 在隔離的 APPDATA／LOCALAPPDATA 資料目錄重跑：**402 passed, 0 failed，程序結束碼 0**。包括時間循環、線索／NPC、炸彈與刀、制伏／說服／幫手、結局規則、存讀檔、背景暫停邏輯、字幕、碰撞、觸控邏輯、場景載入，以及原有的本機模擬 LLM 測試；未呼叫真實 AI。

最初受限環境禁止寫入預設 user:// 目錄而出現的存檔失敗，在使用專案內隔離目錄重跑後已消失，未當成 APK 缺陷。最終測試中的故意損壞 JSON 訊息是存檔容錯測試產生；結束時另有 48 個 ObjectDB instance 洩漏警告，屬這次 headless 測試程序的退出警告，未據此斷言 APK 有相同洩漏。

測試輸出：`build/apk-review/tests-final-console.txt`。這些是 Windows headless 邏輯／場景測試，與上面的 Android 原檔 UI 測試分開認定。

## 後續處理順序

先用預計展示的實體手機確認背景返回與完整通關，再調整版本號及語音初始化。外部 AI 代理可依原定計畫留到期末；現在離線規則與核心遊戲已有可用路徑。

本次啟動的模擬器已關閉；未刪除既有 AVD 或 App 資料。專案 AVD 中保留本次第二輪、一條永久線索的測試存檔。
