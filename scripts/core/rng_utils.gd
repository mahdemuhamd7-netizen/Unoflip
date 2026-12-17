class_name RngUtils
extends RefCounted
## Deterministic helpers. The rules engine never uses the global RNG so that a
## match can be replayed from its seed (server validation, tests, replays).


## Fisher-Yates shuffle in place using the given generator.
static func shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
