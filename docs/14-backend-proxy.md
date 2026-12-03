# 14. 接上自家後端代理（ProxyNarrative）

> 2026-12-02。對應 `docs/03-ai-ready-architecture-plan.md` §3 預留的 `ProxyNarrative`、§5「正式版：Android → 自家後端代理 → 模型供應商」，以及 README「手機連 LLM 的後端代理是期末項目，沒有做」。
> 代理本體在另一個 repo：`mobius-game-api`（.NET 9＋PostgreSQL＋Docker）。

## 做了什麼

| 檔案 | 改動 |
|---|---|
| `scripts/ai/proxy_narrative.gd` | 新增。呼叫代理的 `POST api/Narrative/NpcTalk`、`POST api/Narrative/Investigate`；第一次使用時呼叫 `POST api/Auth/RegisterDevice` 取得裝置 token，存在 `user://proxy_device.json` |
| `scripts/ai/investigator.gd` | `_make_service()` 改成：有設定代理網址就用代理（**手機也可以**），否則才是原本的「桌機用環境變數直連」或離線規則 |
| `project.godot` | 新增設定 `mobius/ai/proxy_url`（預設空字串，行為不變） |
| `tests/test_runner.gd` | 新增 `_test_proxy()` |

金鑰只在代理的伺服器端；遊戲只拿到裝置 token。代理回傳任何錯誤（額度用完、熔斷、AI 回覆不合規則、連不上），遊戲都照原本的流程退回離線對話。

## 設定

| 方式 | 用途 |
|---|---|
| 環境變數 `TLS_PROXY_URL`（例：`http://127.0.0.1:8080`） | 桌機開發、測試 |
| 專案設定 `mobius/ai/proxy_url` | 匯出的版本（APK、exe 讀不到開發時的環境變數）；網址不是秘密，可以放進安裝檔 |
| 環境變數 `TLS_PROXY_TIMEOUT` | 逾時秒數，預設 15（代理自己對 AI 的逾時是 10） |

環境變數優先於專案設定。代理網址與 `TLS_LLM_*` 同時設定時，用代理。

## 執行

```powershell
# 1. 在 mobius-game-api 啟動代理（預設用假的 AI，不需要金鑰）
docker compose up -d --build --force-recreate

# 2. 在這個 repo 啟動遊戲
$env:TLS_PROXY_URL = "http://127.0.0.1:8080"
.\tools\godot\Godot_v4.7.2-stable_win64.exe --path .
```

對話框標題顯示「AI：代理」即表示走代理。

## 測試

```powershell
# 不需要代理：選擇邏輯、代理沒開時退回離線
.\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_runner.gd

# 連代理實測（代理需已啟動）
$env:TLS_PROXY_TEST_URL = "http://127.0.0.1:8080"
.\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_runner.gd
```

2026-12-02 結果（Windows 11、Godot 4.7.2 headless）：不連代理 406 passed／0 failed；連代理 411 passed／0 failed。

| 測試 | 驗證內容 |
|---|---|
| a configured proxy URL selects the proxy provider | 有代理網址就選代理 |
| without a proxy URL the proxy provider is not used | 沒設定時行為不變 |
| proxy down: … does not hang | 代理沒開：3 秒內退回離線 |
| live proxy: the NPC answers through the proxy | NPC 對話經過代理 |
| live proxy: the device token is kept in user:// … | token 存在 user://，與代理網址綁定 |
| live proxy: a reply the proxy rejects falls back … | 代理回 502 時退回離線 |
| live proxy: free investigation goes through the proxy too | 自由調查也經過代理 |
| live proxy: an unknown token is replaced … | 代理不認得 token（例如資料庫重建）時自動重新註冊一次 |

## 接真的 AI（2026-12-03）

代理上游改成 Groq（`openai/gpt-oss-120b`）後，用遊戲自己的 `ContextBuilder`（真實 NPC 資料）＋ `ProxyNarrative` ＋ `ResponseValidator` 實測，5 句都通過驗證：

| 對象 | 玩家 | 回答 | 引用 |
|---|---|---|---|
| guard | 你昨晚 23:17 在哪裡？ | 我不清楚。 | — |
| guard | 帳本是誰改的？ | 帳本跟我發現時一模一樣，沒人動過。 | `F_GUARD_EDITED_LEDGER`（設定為謊言） |
| visitor | 你為什麼會在這個車站？ | 我只是在等車，沒別的。 | `F_VISITOR_IDENTITY` |
| killer | 你包包裡裝了什麼？ | 裡面只是換洗衣物，沒什麼好看的。 | `F_KILLER_BAG` |
| investigate | 帳本在哪？ | （無文字） | intent `locate ledger` |

## 尚未驗證／尚未做

- **沒有實際開視窗玩過**：上面的測試是 headless，走的是 `Investigator.ask` 完整流程（含驗證、離線退回），但沒有人用滑鼠鍵盤在遊戲畫面裡對話過。
- **Android 還不能連代理**，要先做兩件事，且都沒有實機驗證：
  1. `export_presets.cfg` 的 Android preset 目前沒有開網路權限（`permissions/internet`）。
  2. 代理若是 `http://`（非 HTTPS），Android 9 以上預設禁止明文連線，需要 HTTPS 或額外設定。
- 玩家輸入超過 200 字時，送給代理前會截斷（代理的上限）。
- token 以明文存在 `user://`；它只能在額度內呼叫這個代理，不能拿去直接呼叫 AI 服務。
