extends Node
## Runs Skyforge's own tests (res://addons/skyforge/tests/test_*.gd), prints
## PASS or FAIL for each and quits with 0 when all pass. A test extends Node and
## has run_test() -> Array of failure messages; one that also has
## `var ended := false` and sets it at the end of run_test() fails when a
## script error stops run_test() before it.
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
		# A run_test() that a script error stopped returns an empty list, as
		# a clean run does: a test that has an ended flag sets it at its end.
		var result: Variant = await test.run_test()
		var failures: Array = result if result is Array else ["run_test() returned no list"]
		if test.get(&"ended") == false:
			failures.append("run_test() stopped before its end (a script error)")
		test.queue_free()
		if failures.is_empty():
			print("PASS  ", file)
		else:
			failed += 1
			print("FAIL  ", file, ": ", " | ".join(failures))
	print("%d passed, %d failed" % [count - failed, failed])
	get_tree().quit(0 if failed == 0 and count > 0 else 1)
