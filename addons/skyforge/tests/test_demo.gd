extends Node
## The demo's keys pick the weather by their place on the keyboard, step the
## quality and the clock's pace, move the time, pause the clock and cycle the
## text; the camera stays between the ground and its ceiling.

const _Demo := preload("res://addons/skyforge/demo/demo.gd")

var ended := false
var _failures: Array = []


func run_test() -> Array:
	var demo: Node = load("res://addons/skyforge/demo/demo.tscn").instantiate()
	add_child(demo)
	await get_tree().process_frame
	var sky: Node = demo.get_node(^"Skyforge")
	_press(demo, KEY_7)
	_expect(sky.weather.current == &"rain", "key 7 picked %s, not rain" % sky.weather.current)
	_press(demo, KEY_EQUAL)
	_expect(sky.weather.current == &"heavy_snow", "key = picked %s, not heavy_snow" % sky.weather.current)
	var quality: int = sky.quality
	_press(demo, KEY_Q, true)
	_expect(sky.quality == (quality + 1) % 4, "Q stepped the quality from %d to %d" % [quality, sky.quality])
	_expect(is_equal_approx(sky.time_scale, 240.0), "the demo's clock starts at x%s, not x240" % sky.time_scale)
	_press(demo, KEY_BRACKETRIGHT)
	_expect(is_equal_approx(sky.time_scale, 960.0), "] made the clock x%s, not x960" % sky.time_scale)
	for i in 8:
		_press(demo, KEY_BRACKETLEFT)
	_expect(is_equal_approx(sky.time_scale, 1.0), "[ stopped at x%s, not at real time" % sky.time_scale)
	sky.time_scale = 300.0
	_press(demo, KEY_BRACKETLEFT)
	_expect(is_equal_approx(sky.time_scale, 240.0), "[ from x300 went to x%s, not x240" % sky.time_scale)
	_press(demo, KEY_SPACE, true)
	_expect(not sky.drive_time, "Space did not pause the clock")
	var hours: float = sky.hours
	_press(demo, KEY_T, true)
	_expect(is_equal_approx(sky.hours, hours + 1.0), "T moved the time from %.2f to %.2f" % [hours, sky.hours])
	_press(demo, KEY_T, true, true)
	_expect(is_equal_approx(sky.hours, hours), "Shift+T moved the time to %.2f, not back to %.2f" % [sky.hours, hours])
	var label: Label = demo.get_node(^"UI/Label")
	await get_tree().process_frame
	_expect(label.visible and label.text.contains("7 rain") and label.text.contains("clock paused"),
			"the text does not show the weather keys and the paused clock: %s" % label.text)
	_press(demo, KEY_H, true)
	await get_tree().process_frame
	_expect(label.visible and not label.text.contains("7 rain"), "H did not leave the state alone: %s" % label.text)
	_press(demo, KEY_H, true)
	await get_tree().process_frame
	_expect(not label.visible, "H twice did not hide the text")
	var camera: Camera3D = demo.get_node(^"Camera3D")
	camera.global_position = Vector3(5.0, -20.0, 5.0)
	await get_tree().process_frame
	_expect(is_equal_approx(camera.global_position.y, _Demo.EYE), "the camera went below the ground, to %.2f" % camera.global_position.y)
	camera.global_position.y = 5000.0
	await get_tree().process_frame
	_expect(is_equal_approx(camera.global_position.y, _Demo.CEILING), "the camera climbed to %.1f" % camera.global_position.y)
	demo.queue_free()
	await get_tree().process_frame
	ended = true
	return _failures


## Sends the demo a key press: by its place on the keyboard, or by its letter.
func _press(demo: Node, code: Key, by_letter := false, shift := false) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.shift_pressed = shift
	if by_letter:
		key.keycode = code
	else:
		key.physical_keycode = code
	demo._unhandled_input(key)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
