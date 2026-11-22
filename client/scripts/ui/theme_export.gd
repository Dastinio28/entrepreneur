extends SceneTree
## Developer tool: regenerates res://themes/entrepreneur_os.tres from UITheme.build().
## Run: node tools/godot.mjs --headless --path client --script res://scripts/ui/theme_export.gd


func _init() -> void:
	var theme: Theme = UITheme.build()
	var err: int = ResourceSaver.save(theme, UITheme.THEME_PATH)
	if err != OK:
		push_error("Could not save theme: error %d" % err)
		quit(1)
		return
	print("Saved %s" % UITheme.THEME_PATH)
	quit(0)
