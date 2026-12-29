class_name PriceLog
extends Node
## Remembers the galaxy's average price of every ware while the game runs, for the price graphs. The
## simulation keeps no such history, so the graphs start when this session does.

const INTERVAL := 30.0  # simulated seconds between two samples of a ware
const KEEP := 240

static var _history: Dictionary = {}  # ware -> PackedVector2Array(time, price)
static var _sim: GalaxySim

var _next := 0


static func history(ware: StringName) -> PackedVector2Array:
	return _history.get(ware, PackedVector2Array())


## One ware per tick at most: a sample looks at every station.
func _process(_delta: float) -> void:
	if Game.sim == null:
		return
	if _sim != Game.sim:
		_sim = Game.sim
		_history.clear()
	var ids := GameData.WARES.keys()
	_next = (_next + 1) % ids.size()
	var ware: StringName = ids[_next]
	var points: PackedVector2Array = _history.get(ware, PackedVector2Array())
	if points.is_empty() or _sim.time - points[-1].x >= INTERVAL:
		points.append(Vector2(_sim.time, SimAdapter.average_price(_sim, ware)))
		if points.size() > KEEP:
			points = points.slice(points.size() - KEEP)
		_history[ware] = points


func _exit_tree() -> void:
	_sim = null
	_history.clear()
