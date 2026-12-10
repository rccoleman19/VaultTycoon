extends RefCounted
# Each test game saves to its own file under user://test_saves/, set before _ready so the launch
# briefing never offers (or overwrites) the player's default save, even in a suite run alone against
# a real data dir. check.sh's per-suite cleanup of the default save stays as a backstop.

const DIR := "user://test_saves"

static var _serial := 0


static func apply(game: Node) -> void:
	_serial += 1
	DirAccess.make_dir_recursive_absolute(DIR)
	var base := "%s/%d_%d" % [DIR, OS.get_process_id(), _serial]
	game.set("save_path", base + "_save.json")
	game.set("checkpoint_path", base + "_checkpoint.json")


static func remove(game: Node) -> void:
	for property: String in ["save_path", "checkpoint_path"]:
		var path := str(game.get(property))
		if not path.begins_with(DIR + "/"):
			continue
		for suffix: String in ["", ".tmp", ".bak"]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(path + suffix)
