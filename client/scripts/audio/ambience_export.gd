extends SceneTree
## Dev tool: writes the procedural ambience loops as WAV files so their loudness can be measured
## with ffmpeg (see assets/audio/LEVELS.md).
## Usage: node tools/godot.mjs --headless --path client --script res://scripts/audio/ambience_export.gd -- <out_dir>


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var dir: String = args[0] if args.size() > 0 else "user://"
	AmbienceSynth.office_loop().save_to_wav(dir.path_join("office.wav"))
	AmbienceSynth.street_loop().save_to_wav(dir.path_join("street.wav"))
	print("Ambience written to ", dir)
	quit(0)
