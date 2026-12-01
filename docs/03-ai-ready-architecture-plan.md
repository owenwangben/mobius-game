# AI 擴充預留：架構規劃與資料模型（僅規劃，尚未實作）

狀態：提案，等待確認。本階段**不接任何 LLM**，也不重寫現有可玩版本。

## 1. 核心原則

| 層 | 負責 | 不可做 |
| --- | --- | --- |
| **事實層（Truth）** | 謎底、時間線、事件結果、線索定義、結局條件 | 不含任何對白文字生成 |
| **狀態層（State）** | 本輪世界狀態、永久進度、調查紀錄（已發現／已驗證／矛盾） | — |
| **判定層（Judge）** | 推理是否成立、解鎖、結局判定 | 不接受 AI 的結論作為判定依據 |
| **敘事層（Narrative）** | 把「允許揭露的事實」說成自然語言；理解玩家自由提問 | 不能新增事實、不能改時間線、不能判定 |

AI 永遠只輸出「文字」＋「引用的事實 ID」；是否解鎖線索、是否通關，一律由判定層用結構化資料決定。

## 2. 現有架構需要的調整

| 現況 | 問題 | 調整（小改，不重寫） | 時機 |
| --- | --- | --- | --- |
| `Clues.DEFS` 寫在程式內 | 線索與事實混在一起，無「來源／可信度」 | 抽成 `data/*.json`，由 `Clues` 載入；線索指向 `fact_id` | **現在**（資料搬家，行為不變） |
| 線索只有「有／沒有」 | 無法表達已驗證、被反駁、不可靠 | 新增調查紀錄 `Investigation`（見 §4.3） | **現在**（模型與存取介面） |
| `Events.activate` 的 `match` 硬編碼 | 每個物件規則在程式內 | 現階段保留；新謎題改用資料描述前置條件／效果，舊物件逐步搬 | **延後** |
| `NpcActor` 只有行動邏輯 | 無身分、知識、記憶 | 新增 `NpcProfile` 資料（知識範圍、可揭露規則），行動邏輯不動 | **現在**（資料），對白延後 |
| 文字散在各腳本 | 難替換、難本地化 | 玩家看到的固定文字進 `data/text_*.json` | 隨劇情實作時 |
| 沒有存檔 | 調查紀錄、NPC 記憶需要跨啟動 | `SaveSystem` 存永久進度與調查紀錄 | **延後**（劇情定案後） |

不需要改：`TimeLoop`、`World`、`GameState`、輸入、玩家、互動射線、HUD 框架。

## 3. 服務介面（可替換，不寫死供應商）

```
NarrativeService (抽象)
  ask(request: NarrativeRequest) -> NarrativeResponse   # 非同步，有逾時
  實作：
    OfflineNarrative   # 預設：模板／罐頭文字，無網路也能玩（現在就做）
    ProxyNarrative     # 呼叫「我們自己的後端」，後端再轉給任一模型（延後）
```

- 遊戲只認識 `NarrativeService`，不認識任何模型名稱或 SDK。
- 一般互動（開門、拉警報、讀帳本…）**完全不經過**這層；只有「自由提問／NPC 自由對話／推理助手」才呼叫。
- 逾時、失敗、離線一律退回 `OfflineNarrative`，遊戲不可因 AI 失敗卡關。
- 控成本：每輪／每 NPC 次數上限、相同（事實集合＋問題類別）快取、回覆長度上限。

### 防止 AI 改謎底（Context Builder ＋ Validator）

1. **ContextBuilder**（核心系統）依「提問者＋當前狀態」組出**允許事實清單**：
   - NPC 對話：NPC 自己知道的事實 ∩ 該 NPC 此刻願意揭露的（依 §4.2 規則）。
   - 推理助手：玩家**已發現**的線索與其關聯，絕不含未發現的事實。
2. 請求只帶：角色設定、允許事實（含 ID）、對話歷史摘要、玩家問題。**不帶**完整謎底。
3. **回應格式固定**：`text` ＋ `cited_fact_ids[]` ＋ 可選 `proposed_hypothesis`（結構化）。
4. **Validator**：`cited_fact_ids` 必須是允許清單的子集；否則丟棄回覆，改用離線回覆。不通過就不顯示。
5. AI 提出的「推理假設」只是建議；玩家確認後送進**判定層**，用事實／線索的結構化關係檢查，AI 不參與判定。

> 限制要誠實說明：LLM 的自然語言內容不可能 100% 保證不暗示額外資訊。所以「不給它不該知道的事實」（最小揭露）是主要防線，Validator 只能檢查引用的 ID，無法證明文字完全無洩漏。

## 4. 資料模型（JSON 草案；欄位名稱可在實作時調整）

### 4.1 事實與事件時間線（Truth，唯讀）

```json
{
  "facts": [
    {"id": "F_PHOTO_AUTHOR", "statement": "照片是某一輪的玩家本人放進置物櫃的", "category": "truth", "secret_level": 3},
    {"id": "F_VISITOR_ARRIVAL", "statement": "訪客在循環開始後 40 秒抵達置物櫃", "category": "observable", "secret_level": 0}
  ],
  "timeline": [
    {"t": 40, "event": "visitor_arrives_locker", "preconditions": [], "effects": ["F_VISITOR_ARRIVAL"]},
    {"t": 180, "event": "incident", "preconditions": [], "outcome_rules": ["R_END_*"]}
  ],
  "solution": {"required_facts": ["F_PHOTO_AUTHOR", "..."]}
}
```

### 4.2 線索與 NPC 設定

```json
{
  "clues": [{
    "id": "ledger", "name": "Doctored Ledger", "permanent": true,
    "reveals_facts": ["F_LEDGER_EDITED"],
    "obtained_by": {"interaction": "ledger", "requires": []},
    "supports": ["puzzle_timeline"], "relates_to": ["torn_photo"],
    "reliability": "unreliable"
  }],
  "npc_profiles": [{
    "id": "guard",
    "identity": {"name": "…", "role": "夜班警衛", "background": "…", "personality": ["謹慎", "不愛多話"]},
    "knows": [
      {"fact": "F_GUARD_ROUTE", "confidence": "certain"},
      {"fact": "F_LEDGER_EDITED", "confidence": "suspects"}
    ],
    "lies_about": [{"fact": "F_GUARD_LEFT_POST", "claims": "一直在崗位"}],
    "disclosure_rules": [
      {"fact": "F_GUARD_LEFT_POST", "when": {"player_has_clues": ["cctv_route"], "loop_min": 2}}
    ],
    "memory": {"scope": "per_loop", "tracked": ["player_pulled_alarm", "player_seen_in_restricted_area"]},
    "cannot_know": ["任何發生在他不在場時、且無人告知他的事"]
  }]
}
```

- NPC 的「記憶」預設**每輪重置**（符合循環設定）；若劇情要某 NPC 保留跨輪記憶，必須是**顯式的設定與謎題**，不是副作用。
- `lies_about` 是為「不可靠證詞」服務：謊言的內容與被揭穿的條件都由事實層決定，AI 只負責說得像。

### 4.3 調查紀錄（取代現在的「有／沒有」）

```json
{
  "investigation": {
    "clues": {"ledger": {"state": "discovered", "found_loop": 1, "source": "interaction:ledger"}},
    "claims": [{"id": "C_001", "source": "npc:guard", "text": "我整晚都在崗位", "state": "contradicted", "by": ["cctv_route"]}],
    "hypotheses": [{"id": "H_001", "facts": ["F_LEDGER_EDITED"], "state": "unverified"}],
    "verified_facts": []
  }
}
```

狀態：`undiscovered`（UI 顯示 ???）→ `discovered` →（`verified` / `contradicted`）。
「證詞」（claim）與「線索」（clue）分開：證詞可以是謊言，被其他線索驗證或反駁後才改變狀態。

### 4.4 AI 請求／回應

```json
{
  "request": {
    "kind": "npc_dialogue", "speaker": "guard", "player_text": "你昨晚在哪？",
    "allowed_facts": [{"id": "F_GUARD_ROUTE", "statement": "…", "stance": "tell_truth"},
                      {"id": "F_GUARD_LEFT_POST", "statement": "…", "stance": "lie_as: 一直在崗位"}],
    "history_summary": "…", "limits": {"max_chars": 280}
  },
  "response": {"text": "…", "cited_fact_ids": ["F_GUARD_ROUTE"], "proposed_hypothesis": null}
}
```

## 5. 安全（Android 與 API Key）

- **API Key 絕不放進 APK**：APK 可被反編譯，混淆也擋不住。
- 正式版：Android → **自家後端代理** → 模型供應商。金鑰只存在後端環境變數／密鑰管理服務。
- 後端需有：每裝置／每使用者配額與速率限制、請求大小上限、逾時、日誌（含成本統計）、回應內容審核與 ID 白名單驗證（把 Validator 放在後端更可靠）。
- 客戶端身分：可評估 Play Integrity 之類的裝置完整性驗證、短效 session token；不得把長期憑證寫進客戶端。
- 提示注入：玩家輸入視為不可信資料；系統指令與玩家文字分離；後端驗證輸出格式，不執行任何模型輸出的「動作」，只當文字。
- 隱私：玩家自由輸入會送到外部服務，需要在遊戲內明示、可關閉（退回離線模式）。
- 這些是**評估方向**，具體方案（供應商、驗證機制、費用）等正式版再決定。

## 6. 實作排程

**現在做（小，且不影響可玩版）**
1. 線索定義搬到 `data/clues.json`（行為不變，測試照跑）。
2. `Investigation` 模型與存取 API（先只有 discovered；journal 顯示維持現狀）。
3. `NpcProfile` 資料格式與兩位現有 NPC 的檔案（尚未用於對話）。
4. `NarrativeService` 抽象介面＋`OfflineNarrative` 空實作與單元測試。

**延後**
- 事實／時間線資料化與資料驅動的 Events（隨新劇情定案後一起做）。
- ContextBuilder／Validator 完整實作、HTTP 客戶端、後端代理。
- 自由輸入 UI（Android 螢幕鍵盤、輸入法、字型/中文顯示）。
- 存檔、本地化、對話記憶、AI 推理助手。

**需要你決定（不急）**：AI 功能是「輔助」（可關閉，核心玩法不依賴）還是「核心」（沒有 AI 就缺一塊）。建議前者：離線版始終完整可玩，AI 只是加值，這樣測試、成本、審核風險都小很多。
