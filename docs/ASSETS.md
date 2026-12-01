# 外部素材與授權

所有外部素材皆為 **CC0 1.0（公眾領域貢獻）**：可商用、可修改、不需標示來源。仍在此記錄來源以便查證。
下載日期：2026-10-28。原始下載檔放在 `assets_src/`（已用 `.gdignore` 排除於匯入與匯出之外）；遊戲實際使用的副本在 `assets/`。

## Poly Haven（https://polyhaven.com，CC0）

取得方式：Poly Haven 公開 API（`api.polyhaven.com/files/<id>`），貼圖用 1k JPG（Diffuse／GL 法線／Roughness），模型用 1k glTF。下載腳本：`assets_src/fetch_polyhaven.js`。

| 類別 | 資源 id | 用途 |
| --- | --- | --- |
| 貼圖 | `beige_wall_001` | 大廳與走廊牆面（灰泥） |
| 貼圖 | `concrete_floor_worn_001` | 地板 |
| 貼圖 | `ceiling_interior` | 天花板 |
| 貼圖 | `blue_metal_plate` | 置物櫃、保安門、配電箱、門面板 |
| 模型 | `fire_alarm` | 火警警報 |
| 模型 | `metal_office_desk` | 控制室辦公桌 |
| 模型 | `classic_laptop` | 監控終端 |
| 模型 | `painted_wooden_bench` | 候車長椅 |
| 模型 | `mounted_fluorescent_lights` | 天花板日光燈 |
| 模型 | `korean_fire_extinguisher_01` | 滅火器 |
| 模型 | `metal_trash_can` | 垃圾桶 |
| 模型 | `clipboard` | 站務紀錄板上的剪貼板 |
| 模型 | `binder_notebook` | 站務紀錄板下的檔案夾 |

## Quaternius「Animated Human」（CC0）

- 來源：https://opengameart.org/content/animated-human-low-poly（作者 Quaternius）
- 檔案：`Animated Human by @Quaternius.zip`（約 5 MB）；使用其中的 `FBX/Animated Human.fbx` 與 6 張 32×32 色盤貼圖。
- 用途：警衛與訪客的人物模型與動畫（Idle／Walk／Run／Working）。遊戲內以程式依角色重新上色（警衛：深藍上衣、深色長褲；訪客：棕色外套、卡其長褲）。
- 授權檔：`assets_src/dl/human/Animated Human by @Quaternius/License.txt`（CC0 1.0 Universal）。

## Quaternius「Ultimate Modular Women」（CC0）

- 來源：https://quaternius.com/packs/ultimatemodularwomen.html（作者 Quaternius，頁面標示 CC0，個人與商用皆可）。實際檔案是你從網站下載、放在 `assets_src/dl/women/` 的 libGDX g3dj 版本（`Ultimate Modular Women1.json`、`Ultimate Modular Women2.json`，另附 `_license_cc0.txt`）。
- 用途：車站裡的女性乘客（林小姐＝Casual、王太太＝Formal、小雅＝Suit，車上的乘客＝Worker）。此外轉換了 Punk，目前沒用到。
- 處理方式：這個版本只有網格與 Mixamo 骨架，**沒有動畫**。我寫了轉檔工具 `tools/g3d/convert.js`，把各套服裝轉成帶蒙皮的 glTF（`assets/characters/women/*.gltf`），並**用程式生成** Idle／Walk／Run 三段動畫（骨架為原包的姿勢）。所以動作是簡單的擺動，不是原作者做的動畫，也不是動作捕捉。
- 皮膚顏色：原包只有一種膚色，遊戲內依角色改色。
- 同一個資料夾還有一包 `100Avatars_*`（奇幻／怪物造型，自訂 JSON 格式），沒有使用，可以刪除。

## 限制與備註

- 人物是低多邊形風格，不是寫實人物；赤腳、T 恤。找不到可自動下載、授權明確且風格寫實的 CC0 寫實人物，故先採用此套件。
- 模型皆為 1k 貼圖，未針對手機壓縮。Android 版本會增加約 25 MB；之後以實機量測再決定是否降解析度。
- 其餘視覺（置物櫃、保安門、配電箱、告示牌、電子鐘等）由程式以基本幾何與上述貼圖組成。
