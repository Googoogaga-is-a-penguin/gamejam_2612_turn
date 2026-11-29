extends Resource
class_name TurnCookedBundle
## Binary resource container for offline-cooked assets (audio banks, arena
## metadata, character/enemy node bindings, and precomputed BladeProxy data).

@export var version := 1
@export var kind := ""
@export var data: Dictionary = {}
