extends Node
## Global game phase and loop counter.
## Per-loop world data lives in World, permanent knowledge in Clues.

signal phase_changed(phase: int)

enum Phase { MENU, PLAYING, PAUSED, JOURNAL, MODAL, LOOP_END, ENDING, CHAT }

var phase: int = Phase.MENU:
	set(value):
		if value == phase:
			return
		phase = value
		phase_changed.emit(phase)

var loop_count := 1
## How the last loop ended: "fire" (the bomb went off) or "saved" (it was defused).
var last_outcome := ""
## More precisely: "blast" | "early_blast" (bomb live), "injured" (bomb out, someone stabbed), "".
var last_detail := ""
## "accountability" (the report was filed first), "rescued" (bomb out, killer held), or
## "complete" (rescued and the report evidence is already complete).
var ending_kind := ""


## Wipes everything (permanent progress included) and starts loop 1.
func new_game() -> void:
	Clues.reset_all()
	Investigator.reset_all()
	loop_count = 0
	last_outcome = ""
	last_detail = ""
	ending_kind = ""
	TimeLoop.reset_loop()
	phase = Phase.PLAYING
