extends Node
## Single owner of loop time. Every time change (real-time flow and action
## costs) goes through advance(); loop end and reset are centralised here.
##
## Rules (also in docs/02-design-rules.md):
##  - PLAYING: time flows 1:1.  MODAL (reading a record/terminal): 25% speed.
##  - PAUSED / JOURNAL / MENU / LOOP_END: time frozen.
##  - Actions cost time via spend(kind); costs are listed in COSTS.
##  - At LOOP_SECONDS the incident happens and the loop resets.

signal advanced(dt: float)
signal loop_ended
signal loop_reset(loop_number: int)

const LOOP_SECONDS := 180.0
## The theme: every day ends at 23:17 and then starts over. The loop is the last three
## minutes of the day, so the clock starts at 23:14:00 and the incident is at 23:17:00.
const CLOCK_START_SECONDS := 23 * 3600 + 14 * 60  # 23:14:00
const INCIDENT_CLOCK := "23:17"
const MODAL_SCALE := 0.25
const MAX_STEP := 0.25
const COSTS := {
	"device": 3.0,
	"door": 3.0,
	"investigate": 5.0,
	"read": 4.0,
	"npc": 2.0,
	"talk": 3.0,
	"grab": 3.0,
	"defuse": 8.0,
	"spray": 2.0,
	"restrain": 3.0,
	"broadcast": 3.0,
}

var elapsed := 0.0


func remaining() -> float:
	return maxf(LOOP_SECONDS - elapsed, 0.0)


func _process(delta: float) -> void:
	match GameState.phase:
		GameState.Phase.PLAYING:
			advance(delta)
		GameState.Phase.MODAL, GameState.Phase.CHAT:
			advance(delta * MODAL_SCALE)


## Moves loop time forward in small steps so NPCs stay faithful even for
## large action costs. Stops (and resets) if the loop runs out.
func advance(dt: float) -> void:
	var left := dt
	while left > 0.0:
		var step := minf(left, MAX_STEP)
		left -= step
		elapsed += step
		advanced.emit(step)
		if elapsed >= LOOP_SECONDS:
			_resolve_incident()
			loop_ended.emit()
			reset_loop()
			return


## Player-initiated "wait it out": lets the rest of the loop run (NPCs keep moving) and
## resolves the 0:00 incident exactly as if the clock had run down.
func skip_to_end() -> void:
	advance(remaining())


func spend(kind: String) -> void:
	advance(COSTS[kind])


func cost_of(kind: String) -> float:
	return COSTS.get(kind, 0.0)


## The 0:00 incident. The core decides it from world state only; whoever is in the
## station witnesses a fire (and so gets the first-hand time evidence) unless it was prevented.
func _resolve_incident() -> void:
	if Threat.blast_at_end():
		GameState.last_outcome = "fire"
		GameState.last_detail = "early_blast" if Threat.bomb_blown_early else "blast"
		Clues.add("incident_time")
	else:
		GameState.last_outcome = "saved"
		GameState.last_detail = "injured" if Threat.injured else ""


## The only place a loop is reset.
func reset_loop() -> void:
	elapsed = 0.0
	GameState.loop_count += 1
	World.reset_loop()
	if GameState.phase in [GameState.Phase.PLAYING, GameState.Phase.MODAL, GameState.Phase.CHAT]:
		GameState.phase = GameState.Phase.LOOP_END
	loop_reset.emit(GameState.loop_count)
