extends "res://tests/test_sim_base.gd"
## Cost of GalaxySim.advance(1/60) with the full galaxy. The same stretch is replayed several times from one save and
## the fastest run of every tick counts: the simulation is deterministic, so whatever differs is other load on the machine.

const TICKS := 60 * 100
const REPLAYS := 9


func run() -> void:
	var sim := GalaxySim.new_game({seed = 5})
	for i in 360:
		sim.advance(5.0)
	var save := sim.to_dict()
	var best := PackedInt64Array()
	best.resize(TICKS)
	best.fill(1 << 40)
	var copy: GalaxySim
	for replay in REPLAYS:
		# Freeing a whole galaxy leaves the allocator about 3 ms of merging, paid by the next larger allocation.
		# That is the price of replacing a galaxy, not of a tick, so it is paid here before the clock starts.
		copy = null
		copy = GalaxySim.from_dict(save)
		PackedByteArray().resize(4096)
		for i in TICKS:
			var start := Time.get_ticks_usec()
			copy.advance(1.0 / 60.0)
			best[i] = mini(best[i], Time.get_ticks_usec() - start)
	for i in TICKS:
		if best[i] > 1500:
			print("  slow tick %d: %.2f ms" % [i, best[i] / 1000.0])
	var total := 0
	for t in best:
		total += t
	var sorted := best.duplicate()
	sorted.sort()
	print("  %d ships, %d ticks: average %.3f ms, median %.3f, 99 %% %.3f, 99.9 %% %.3f, max %.3f ms" % [sim.ships.size(), TICKS,
		total / 1000.0 / TICKS, sorted[TICKS / 2] / 1000.0, sorted[TICKS * 99 / 100] / 1000.0, sorted[TICKS * 999 / 1000] / 1000.0, sorted[-1] / 1000.0])
	check(sim.ships.size() >= 400, "with at least 400 ships")
	check(total / TICKS < 500, "advance(1/60) averages below 0.5 ms")
	check(sorted[-1] < 2000, "and no tick takes more than 2 ms")
