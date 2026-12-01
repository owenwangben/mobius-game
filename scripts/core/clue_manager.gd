extends Node
## Clue records = what the PLAYER knows. World state lives in World; nothing here
## ever opens a door or a locker. Permanent clues survive loop resets; non-permanent
## ones are cleared by them.

signal clue_found(id: String)

const DEFS := {
	"ledger": {
		"name": "被改過的帳本",
		"text": "車站帳本把事件時間記為 23:37。那一欄的墨跡，比整頁其他地方新。",
		"source": "document",
		"permanent": true,
		"links": ["time_mismatch"],
	},
	"incident_time": {
		"name": "起火的時刻",
		"text": "時間歸零的瞬間，列車駛離月台，車廂內爆炸起火，大廳的電子鐘定格在 23:17:00。你親眼看到了。",
		"source": "first_hand",
		"permanent": true,
		"links": ["time_mismatch"],
	},
	"time_mismatch": {
		"name": "時間對不上",
		"text": "帳本寫事件發生在 23:37，但你親眼看到起火時電子鐘是 23:17:00。再加上較新的墨跡，帳本被人動過手腳。",
		"source": "derived",
		"permanent": true,
		"links": ["ledger", "incident_time"],
	},
	"cctv_route": {
		"name": "警衛巡邏（監視器）",
		"text": "剩餘 2:00 到 1:20 之間，警衛會進控制室，但前提是保安門已解鎖；否則他會待在大廳。",
		"source": "device",
		"permanent": true,
		"links": ["alarm_response"],
	},
	"locker_code": {
		"name": "置物櫃密碼 4-7-1",
		"text": "剩餘 2:14 到 1:49 之間（約 25 秒），訪客會站在置物櫃前輸入 4-7-1。密碼只有你記得，置物櫃每一輪都會重新上鎖。",
		"source": "first_hand",
		"permanent": true,
		"unlocks": "locker",
		"links": ["order_sheet", "visitor_timing"],
	},
	"order_sheet": {
		"name": "備援電源停用指令單",
		"text": "三週前的書面指令：停用控制室的備援電源，不要登記。落款是主管。",
		"source": "document",
		"permanent": true,
		"links": ["time_mismatch"],
	},
	"torn_photo": {
		"name": "撕破的舊合影",
		"text": "一張撕破的舊合影，拍的是這個月台上的幾個人，其中一個長得有點像你。背面沒有日期。",
		"source": "document",
		"permanent": true,
		"links": [],
	},
	"alarm_response": {
		"name": "警報規程",
		"text": "拉警報會讓警衛去警報面板待 30 秒；其他不該在這裡的人會衝向出口。",
		"source": "first_hand",
		"permanent": true,
		"links": ["cctv_route"],
	},
	"visitor_timing": {
		"name": "訪客的驚慌",
		"text": "訪客受到驚嚇就會衝向出口。他不是帳本暗示的小偷：他在事件發生很久以前就在這裡了。",
		"source": "first_hand",
		"permanent": true,
		"links": ["ledger", "locker_code"],
	},
	"suspect_man": {
		"name": "形跡可疑的男乘客",
		"text": "月台上有個男人，背包一刻也沒離過身，眼睛一直盯著發車看板，避開每個人的視線。",
		"source": "first_hand",
		"permanent": true,
		"links": ["bomb_seen"],
	},
	"bomb_seen": {
		"name": "背包裡的炸彈",
		"text": "背包裡是計時器接著一串雷管，一條紅線連到電池盒。剪斷紅線應該能拆，但需要工具，而且他不能在旁邊。",
		"source": "first_hand",
		"permanent": true,
		"links": ["suspect_man"],
	},
	"knife_seen": {
		"name": "他還藏著一把刀",
		"text": "炸彈沒了，他從背包旁抽出一把刀，朝乘客走去。要制伏他，不能讓他看見你靠近，或讓他看不見。",
		"source": "first_hand",
		"permanent": true,
		"links": ["bomb_seen"],
	},
	"cctv_snapshot": {
		"name": "監視器快照（本輪）",
		"text": "你查看監視器時，所有人所在位置的定格畫面。這一輪結束後就失效。",
		"source": "device",
		"permanent": false,
		"links": [],
	},
}

## What a derived clue is concluded from (shown in the journal).
const DERIVED_FROM := {"time_mismatch": ["ledger", "incident_time"]}

## id -> loop number in which it was found
var found := {}


func _ready() -> void:
	TimeLoop.loop_reset.connect(_on_loop_reset)


func add(id: String) -> bool:
	if not DEFS.has(id) or found.has(id):
		return false
	found[id] = GameState.loop_count
	clue_found.emit(id)
	_derive()
	return true


func has(id: String) -> bool:
	return found.has(id)


## Conclusions the player can reach from what they already know. Order-independent:
## it does not matter whether the ledger or the fire was seen first.
func _derive() -> void:
	if found.has("ledger") and found.has("incident_time") and not found.has("time_mismatch"):
		add("time_mismatch")


func permanent_count() -> int:
	var n := 0
	for id in found:
		if DEFS[id]["permanent"]:
			n += 1
	return n


func total_permanent() -> int:
	var n := 0
	for id in DEFS:
		if DEFS[id]["permanent"]:
			n += 1
	return n


func found_in_loop(loop_number: int) -> Array:
	var out := []
	for id in found:
		if found[id] == loop_number:
			out.append(id)
	return out


func reset_all() -> void:
	found.clear()


func _on_loop_reset(_loop_number: int) -> void:
	for id in found.keys():
		if not DEFS[id]["permanent"]:
			found.erase(id)


## Objective facts a clue reveals (used to limit what the AI may cite).
const FACTS_OF := {
	"ledger": ["F_LEDGER_EDITED"],
	"incident_time": ["F_INCIDENT_TIME"],
	"time_mismatch": ["F_LEDGER_EDITED", "F_INCIDENT_TIME"],
	"suspect_man": ["F_KILLER_IDENTITY"],
	"bomb_seen": ["F_KILLER_BAG"],
	"knife_seen": ["F_KILLER_KNIFE"],
	"cctv_route": ["F_GUARD_ROUTE"],
	"locker_code": ["F_VISITOR_LOCKER_CODE"],
	"order_sheet": ["F_BACKUP_DISABLED"],
	"torn_photo": ["F_LOCKER_PHOTO"],
	"alarm_response": ["F_ALARM_RESPONSE"],
	"visitor_timing": ["F_VISITOR_IDENTITY"],
}

## Ordered nudges; each points at a place or a kind of experiment, never at the answer.
## They are suggestions only: nothing requires the player to follow this order.
const HINTS := [
	["ledger", "大廳北牆上有東西記錄著車站的過往，去讀讀看。"],
	["incident_time", "讓時間走完一輪，親眼看看歸零的那一刻會發生什麼。"],
	["suspect_man", "月台上有人的舉動不太對勁，去月台上留意每個人。"],
	["bomb_seen", "趁那個人離開長椅的時候，看看他放下的東西。月台上的人，也許有人願意幫你。"],
	["locker_code", "訪客會在循環前段去置物櫃。他站在那裡的那段時間，你要在附近觀察。"],
	["order_sheet", "知道密碼就能打開置物櫃，只是每一輪都要自己再開一次。他想藏的東西也許在裡面。"],
	["cctv_route", "控制室在保安門後面，有人用螢幕監看車站。"],
	["alarm_response", "看看車站受到驚擾時，大家會有什麼反應。大廳裡有東西能驚擾它。"],
	["visitor_timing", "驚嚇訪客，看看他會怎麼做。"],
]


func facts_of(id: String) -> Array:
	return FACTS_OF.get(id, [])


func next_hint() -> String:
	for h in HINTS:
		if not found.has(h[0]):
			return h[1]
	return "線索已經很完整。想想怎麼把他引開、取得工具，並把備援電源接回去，讓控制室的廣播能用。"
