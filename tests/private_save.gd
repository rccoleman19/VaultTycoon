extends RefCounted
# Each test game saves to its own files, set before _ready so the launch briefing never offers (or
# overwrites) the player's default save, even in a suite run alone against a real data dir.
# Files live in this run's own folder, user://test_saves/<run>/ (PID, start time and a random tag),
# and are removed by ownership only: the exact main/.tmp/.bak files this run handed out, when that
# game leaves the tree, whichever way the suite disposes of it. Nothing else under test_saves is
# ever touched. check.sh's per-suite cleanup of the default save stays as a backstop.

const DIR := "user://test_saves"
const SUFFIXES: Array[String] = ["", ".tmp", ".bak"]

static var _run := ""
static var _serial := 0
# Games of this run still holding files; the run folder goes only when the last one does.
static var _live := 0


static func run_dir() -> String:
	if _run.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		_run = "%d_%d_%08x" % [OS.get_process_id(), int(Time.get_unix_time_from_system() * 1000.0), rng.randi()]
	return "%s/%s" % [DIR, _run]


static func apply(game: Node) -> void:
	_serial += 1
	var folder := run_dir()
	DirAccess.make_dir_recursive_absolute(folder)
	var base := "%s/%d" % [folder, _serial]
	var owned: Array[String] = [base + "_save.json", base + "_checkpoint.json"]
	game.set("save_path", owned[0])
	game.set("checkpoint_path", owned[1])
	game.set_meta("private_save_owned", owned)
	_live += 1
	game.tree_exiting.connect(remove.bind(game), CONNECT_ONE_SHOT)


# Removes exactly the files apply() handed this game (even if a test later pointed the game at
# another path), then this run's folder once no live game of the run still owns files in it.
static func remove(game: Node) -> void:
	if not game.has_meta("private_save_owned"):
		return
	for path: String in game.get_meta("private_save_owned"):
		for suffix: String in SUFFIXES:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(path + suffix)
	game.remove_meta("private_save_owned")
	_live -= 1
	if _live == 0:
		DirAccess.remove_absolute(run_dir())
		# remove_absolute only succeeds on an empty folder, so another run's folder keeps the root.
		DirAccess.remove_absolute(DIR)
