extends SceneTree
## Headless test runner.
##
## Usage: node tools/godot.mjs --headless --path client --script res://tests/run_tests.gd
## Discovers res://tests/unit/test_*.gd, instantiates each, runs every method whose name
## starts with "test_", prints a summary and exits with code 1 if anything failed.

const UNIT_DIR: String = "res://tests/unit"
const TEST_PREFIX: String = "test_"


func _initialize() -> void:
	var passed: int = 0
	var failed: int = 0
	for path: String in _discover(UNIT_DIR):
		var script: Script = load(path) as Script
		if script == null or not script.can_instantiate():
			print("FAIL  %s: script does not load" % path)
			failed += 1
			continue
		for method_name: String in _test_methods(script):
			var case_obj: Variant = script.new()
			if not (case_obj is TestCase):
				print("FAIL  %s: does not extend TestCase" % path)
				failed += 1
				break
			var test_case: TestCase = case_obj
			test_case.call(method_name)
			if test_case.failures.is_empty():
				passed += 1
			else:
				failed += 1
				print("FAIL  %s::%s" % [path.get_file(), method_name])
				for message: String in test_case.failures:
					print("      %s" % message)
	print("Client tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _discover(dir_path: String) -> Array[String]:
	var found: Array[String] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return found
	for file_name: String in dir.get_files():
		if file_name.begins_with("test_") and file_name.ends_with(".gd"):
			found.append("%s/%s" % [dir_path, file_name])
	found.sort()
	return found


func _test_methods(script: Script) -> Array[String]:
	var names: Array[String] = []
	for info: Dictionary in script.get_script_method_list():
		var method_name: String = info["name"]
		if method_name.begins_with(TEST_PREFIX):
			names.append(method_name)
	names.sort()
	return names
