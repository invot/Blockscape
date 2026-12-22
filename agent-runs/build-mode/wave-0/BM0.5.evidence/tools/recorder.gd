extends PreviewPipeline
## Keeps the last snapshot handed to the generator so a stall can be replayed.

var last: Dictionary = {}
var busy := 0

func submit(snapshot: Dictionary) -> int:
	last = snapshot.duplicate(true)
	return super.submit(snapshot)

func evaluate_now(snapshot: Dictionary) -> Dictionary:
	last = snapshot.duplicate(true)
	return super.evaluate_now(snapshot)
