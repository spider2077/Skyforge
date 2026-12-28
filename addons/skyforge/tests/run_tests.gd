extends Node
## Runs Skyforge's own tests (res://addons/skyforge/tests/test_*.gd), prints
## PASS or FAIL for each and quits with 0 when all pass. A test extends Node and
## has run_test() -> Array of failure messages.
## godot --headless --path <project> res://addons/skyforge/tests/run_tests.tscn


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var failed := 0
	var count := 0
	for file in DirAccess.get_files_at("res://addons/skyforge/tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		count += 1
		var script := load("res://addons/skyforge/tests/" + file) as GDScript
		if script == null or not script.can_instantiate():
			failed += 1
			print("FAIL  ", file, ": the script does not load")
			continue
		var test: Node = script.new()
		add_child(test)
		var failures: Array = await test.run_test()
		test.queue_free()
		if failures.is_empty():
			print("PASS  ", file)
		else:
			failed += 1
			print("FAIL  ", file, ": ", " | ".join(failures))
	print("%d passed, %d failed" % [count - failed, failed])
	get_tree().quit(0 if failed == 0 and count > 0 else 1)
