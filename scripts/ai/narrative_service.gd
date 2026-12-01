extends RefCounted
## Interface for every narrative provider (offline rules now, an LLM later).
## A provider sees only the context packet from ContextBuilder and must answer with:
##   {"text": String, "cited_facts": Array[String], "intents": Array[Dictionary]}
## where an intent is {"type": "operate"|"investigate"|"evidence"|"hint"|"talk"|"locate", "target": String}.
## ask() may be a coroutine (await-able); the game never assumes a specific vendor.


func ask(_context: Dictionary) -> Dictionary:
	return {"text": "", "cited_facts": [], "intents": []}


## Short status text for the chat header.
func describe() -> String:
	return "離線規則"
