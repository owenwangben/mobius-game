extends Node

const Passenger := preload("res://scripts/npc/passenger.gd")
## Rule engine for interactions: preconditions, effects, time cost, feedback.
## Pure logic (no scene access) so it can be tested headless. The AI layer never
## writes world state: it can only ask for an interaction, and this file decides.

## title, text, modal (modal = reading panel that slows time)
signal result(title: String, text: String, modal: bool)

## Evidence needed to file the report (plus the guard's admission, see report_missing()).
const REPORT_CLUES := ["ledger", "time_mismatch", "order_sheet"]

const KINDS := {
	"door_panel": "door",
	"terminal": "device",
	"ledger": "read",
	"locker": "investigate",
	"alarm": "device",
	"backup_switch": "device",
	"npc_guard": "npc",
	"npc_visitor": "npc",
	"npc_killer": "npc",
	"bag": "investigate",
	"toolbox": "grab",
	"extinguisher": "grab",
	"pa_mic": "broadcast",
}

## NPC state ids (used by the AI and tests) -> text shown to the player.
const STATE_ZH := {
	"idle": "待命", "patrol": "巡邏中", "respond": "趕往處理警報", "waiting": "等待中",
	"to_locker": "走向置物櫃", "at_locker": "在置物櫃前", "leaving": "正在離開",
	"flee": "逃離中", "gone": "已離開", "rescue": "衝向持刀的男人",
}
const NPC_ZH := {"guard": "警衛老吳", "visitor": "訪客陳先生", "killer": "男乘客"}


func state_label(state: String) -> String:
	return STATE_ZH.get(state, Threat.STATE_ZH.get(state, state))


## Prompt text for the crosshair target; "" means NOT interactable right now.
func prompt_for(id: String) -> String:
	if _is_passenger(id):
		return "和乘客說說話" if World.npc.has(id.substr(4)) else ""
	match id:
		"door_panel":
			return "鎖上保安門" if World.door_unlocked else "解鎖保安門"
		"terminal":
			return "查看監視器終端"
		"ledger":
			return "閱讀車站帳本"
		"locker":
			if World.locker_open:
				return ""
			return "打開置物櫃" if Clues.has("locker_code") else "試試置物櫃的密碼鍵盤"
		"alarm":
			return "" if World.alarm_active() else "拉下火警警報"
		"backup_switch":
			if World.backup_restored:
				return ""
			return "復原備援電源" if Clues.has("order_sheet") else "查看這個開關"
		"npc_guard":
			return "觀察警衛"
		"npc_visitor":
			var info: Dictionary = World.npc.get("visitor", {})
			return "" if info.get("state", "") == "gone" else "觀察訪客"
		"npc_killer":
			if not Threat.present() or Threat.state in ["subdued"]:
				return ""
			if Threat.has_extinguisher and Threat.blinded(TimeLoop.elapsed):
				return "壓制他"
			if Threat.has_extinguisher and Threat.state != "boarded":
				return "用滅火器噴他"
			return "觀察這個人"
		"bag":
			if not Threat.bag_on_bench() or Threat.bomb_defused:
				return ""
			return "拆除炸彈" if Clues.has("bomb_seen") else "查看這個背包"
		"toolbox":
			return "" if Threat.has_cutters else "翻找工具箱"
		"extinguisher":
			return "" if Threat.has_extinguisher else "取下滅火器"
		"pa_mic":
			return "" if Threat.pa_time >= 0.0 else "使用廣播麥克風"
	return ""


## A non-modal line for other systems (e.g. the threat simulation) to report through.
func announce(title: String, text: String) -> void:
	_say(title, text, false)


## Last feedback emitted; lets the action executor report an outcome as chat text.
var last_result := {}


func _say(title: String, text: String, modal: bool) -> void:
	last_result = {"title": title, "text": text}
	result.emit(title, text, modal)


## Categories of evidence still missing for the report (never the answers themselves).
func report_missing() -> Array:
	var out := []
	if not Clues.has("ledger") or not Clues.has("time_mismatch"):
		out.append("能證明帳本被動過手腳的證據")
	if not Clues.has("order_sheet"):
		out.append("備援電源被停用的書面證據")
	if not Investigator.has_admission():
		out.append("當事人（警衛）的說法")
	return out


## [proof the ledger was altered, proof backup power was disabled, the guard's account]
func report_progress() -> Array:
	return [Clues.has("ledger") and Clues.has("time_mismatch"), Clues.has("order_sheet"), Investigator.has_admission()]


func can_report() -> bool:
	return report_missing().is_empty()


## Cost shown in the prompt. A refused attempt at the backup switch is cheaper (2 s).
func cost_for(id: String) -> float:
	if _is_passenger(id):
		return TimeLoop.cost_of("npc")
	if id == "backup_switch" and not Clues.has("order_sheet"):
		return TimeLoop.cost_of("npc")
	if id == "bag":
		return TimeLoop.cost_of("defuse" if Clues.has("bomb_seen") else "investigate")
	if id == "npc_killer":
		if Threat.has_extinguisher and Threat.blinded(TimeLoop.elapsed):
			return TimeLoop.cost_of("restrain")
		return TimeLoop.cost_of("spray" if Threat.has_extinguisher and Threat.state != "boarded" else "npc")
	return TimeLoop.cost_of(KINDS.get(id, ""))


func _is_passenger(id: String) -> bool:
	return id.begins_with("npc_p") and id.substr(5).is_valid_int()


func activate(id: String) -> bool:
	if prompt_for(id) == "":
		return false
	if _is_passenger(id):
		_say("乘客", Passenger.remark(int(id.substr(5)), TimeLoop.elapsed), false)
		TimeLoop.spend("npc")
		return true
	var kind: String = KINDS[id]
	match id:
		"door_panel":
			World.door_unlocked = not World.door_unlocked
			World.changed.emit()
			_say("保安門", "門已%s。" % ("解鎖" if World.door_unlocked else "上鎖"), false)
		"terminal":
			_use_terminal()
		"ledger":
			Clues.add("ledger")
			var text: String = Clues.DEFS["ledger"]["text"]
			if Clues.has("time_mismatch"):
				text += "\n\n" + Clues.DEFS["time_mismatch"]["text"]
			_say("車站帳本", text, true)
		"locker":
			_use_locker()
		"alarm":
			World.alarm_time = TimeLoop.elapsed
			World.changed.emit()
			_say("火警警報", "警報聲響徹整個車站。", false)
		"backup_switch":
			kind = _use_backup_switch()
		"npc_guard":
			_observe_guard()
		"npc_visitor":
			_observe_visitor()
		"npc_killer":
			var out := _use_killer()
			if out == "":
				return true  # the loop already ended (he detonated the bomb)
			kind = out
		"bag":
			kind = _use_bag()
		"toolbox":
			Threat.has_cutters = true
			Threat.changed.emit()
			_say("工具箱", "你翻出一把剪線鉗，收進口袋。", false)
		"extinguisher":
			Threat.has_extinguisher = true
			Threat.changed.emit()
			_say("滅火器", "你把滅火器從牆上取了下來。", false)
		"pa_mic":
			kind = _use_pa()
	TimeLoop.spend(kind)
	return true


func _use_terminal() -> void:
	var lines := PackedStringArray()
	var watched := ["guard", "visitor"]
	if World.npc.has("killer") and Clues.has("suspect_man"):
		watched.append("killer")
	for npc_id in watched:
		var info: Dictionary = World.npc.get(npc_id, {})
		if info.is_empty() or info["state"] == "gone":
			lines.append("%s：不在畫面中" % NPC_ZH[npc_id])
		else:
			lines.append("%s：%s，%s" % [NPC_ZH[npc_id], state_label(info["state"]), World.zone_of(info["pos"])])
	Clues.add("cctv_route")
	Clues.add("cctv_snapshot")
	var text := "\n".join(lines)
	if Clues.has("ledger") or Clues.has("order_sheet") or Investigator.has_admission():
		if can_report():
			text += "\n\n（證據已齊全：帳本被改、備援被停用、警衛承認。）"
		else:
			text += "\n\n（證據尚缺：%s）" % "、".join(report_missing())
	_say("監視器終端", text, true)


func _use_locker() -> void:
	if not Clues.has("locker_code"):
		_say("置物櫃", "置物櫃被密碼鍵盤鎖住，你不知道密碼。", false)
		return
	World.locker_open = true
	World.changed.emit()
	Clues.add("torn_photo")
	Clues.add("order_sheet")
	_say("置物櫃", "%s\n\n%s" % [Clues.DEFS["order_sheet"]["text"], Clues.DEFS["torn_photo"]["text"]], true)


## Returns the time-cost kind of what happened (a refused attempt is cheaper).
func _use_backup_switch() -> String:
	if not Clues.has("order_sheet"):
		_say("備援開關", "開關的標籤磨損了，看不出它控制什麼。", false)
		return "npc"
	if World.guard_in_control_room() and not World.guard_cleared:
		var hint := "你手上已有證據，也許該直接問他帳本的事。" if Clues.has("time_mismatch") \
				else "他似乎在隱瞞什麼。你可以等他離開控制室，或先找出他不想讓你知道的事。"
		_say("備援開關", "老吳擋在開關前：「別碰那個，主管交代過不能動。」\n（%s）" % hint, false)
		return "npc"
	World.backup_restored = true
	World.changed.emit()
	_say("備援電源", "你扳回開關，備援電源重新接上了。控制室的燈穩了下來。", false)
	return "device"


## Returns the time-cost kind, or "" when the loop already ended.
func _use_killer() -> String:
	var t: float = TimeLoop.elapsed
	if Threat.has_extinguisher and Threat.blinded(t):
		var r := Threat.try_restrain(t)
		_say("男乘客", r["text"], false)
		return "restrain" if r["ok"] else "npc"
	if Threat.has_extinguisher and Threat.state != "boarded":
		var r := Threat.try_spray(t)
		_say("男乘客", r["text"], false)
		if r.get("blast", false):
			TimeLoop.skip_to_end()
			return ""
		return "spray" if r["ok"] else "npc"
	Clues.add("suspect_man")
	_say("男乘客", "他的背包一刻也沒離過身，眼睛一直盯著發車看板，避開每個人的視線。", true)
	return "npc"


func _use_bag() -> String:
	var t: float = TimeLoop.elapsed
	if Threat.killer_near_bag():
		_say("背包", "那個男人就在旁邊，你不敢碰他的背包。", false)
		return "npc"
	if not Clues.has("bomb_seen"):
		Clues.add("bomb_seen")
		_say("背包", "拉鍊裡露出一個計時器，接著一串雷管。有一條紅線連到電池盒，剪斷它應該就能拆。你需要工具，而且得趁他不在的時候。", true)
		return "investigate"
	var r := Threat.try_defuse(t)
	_say("背包", r["text"], false)
	return "defuse" if r["ok"] else "npc"


func _use_pa() -> String:
	if not World.backup_restored:
		_say("廣播", "麥克風沒有反應。控制室的備援電源被切斷了，廣播系統沒有電。", false)
		return "npc"
	Threat.pa_time = TimeLoop.elapsed
	_say("廣播", "你對著麥克風說：「揹黑色背包的旅客，請到月台入口的服務台。」", false)
	return "broadcast"


func _observe_guard() -> void:
	var info: Dictionary = World.npc.get("guard", {})
	if info.get("state", "") == "respond":
		Clues.add("alarm_response")
		_say("警衛", "他直奔警報面板，其他事一概不理。", true)
	else:
		_say("警衛", "警衛：%s，%s。" % [state_label(info.get("state", "未知")), World.zone_of(info.get("pos", Vector3.ZERO))], false)


## The visitor is typing the code for the whole at_locker window (about 25 s),
## so any moment inside that window works.
func _observe_visitor() -> void:
	var info: Dictionary = World.npc.get("visitor", {})
	match info.get("state", ""):
		"at_locker":
			Clues.add("locker_code")
			_say("訪客", "他在置物櫃的鍵盤上輸入密碼：4-7-1。", true)
		"flee":
			Clues.add("visitor_timing")
			_say("訪客", "他驚慌地衝向出口。", true)
		_:
			_say("訪客", "訪客：%s。" % state_label(info.get("state", "未知")), false)
