extends TestCase
## Project-wide integrity checks: every script loads, every scene instantiates, settings are set.

const MAIN_SCENE: String = "res://scenes/boot/boot.tscn"


func test_every_script_loads() -> void:
	var paths: Array[String] = []
	_collect("res://scripts", ".gd", paths)
	_collect("res://tests", ".gd", paths)
	assert_true(paths.size() > 0, "found scripts")
	for path: String in paths:
		var script: Script = load(path) as Script
		if script == null:
			fail("script failed to load: %s" % path)
		elif not script.can_instantiate():
			fail("script has errors or cannot be instantiated: %s" % path)


func test_every_scene_instantiates() -> void:
	var paths: Array[String] = []
	_collect("res://scenes", ".tscn", paths)
	assert_true(paths.size() > 0, "found scenes")
	for path: String in paths:
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			fail("scene failed to load: %s" % path)
			continue
		var instance: Node = packed.instantiate()
		if instance == null:
			fail("scene failed to instantiate: %s" % path)
			continue
		instance.free()


func test_main_scene_is_configured() -> void:
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	assert_eq(main_scene, MAIN_SCENE, "main scene")
	assert_true(ResourceLoader.exists(main_scene), "main scene exists")


func test_application_name_and_version() -> void:
	assert_eq(str(ProjectSettings.get_setting("application/config/name", "")), "ENTREPRENEUR", "name")
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	assert_eq(version, "0.0.1", "version")
	var parts: PackedStringArray = version.split(".")
	assert_eq(parts.size(), 3, "version has three parts")
	for part: String in parts:
		assert_true(part.is_valid_int(), "version part is numeric: %s" % part)


func test_boot_version_line_uses_project_version() -> void:
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	assert_eq(BootScreen.version_line(), "Version %s" % version, "version line")


func _collect(dir_path: String, extension: String, out: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		_collect("%s/%s" % [dir_path, sub], extension, out)
	for file_name: String in dir.get_files():
		if file_name.ends_with(extension):
			out.append("%s/%s" % [dir_path, file_name])
