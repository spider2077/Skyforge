extends Node
## The demo's keys go by their place on the keyboard, on a French one too: they
## pick the weather, step the quality and the clock's pace, move the time, pause
## the clock and cycle the text, which names them as the layout labels them.
## The camera stays between the ground and its ceiling.

const _Demo := preload("res://addons/skyforge/demo/demo.gd")
## A French (AZERTY) keyboard's labels for the demo's keys that differ from a US
## keyboard's, by their place on a US one.
const AZERTY := {KEY_W: KEY_Z, KEY_A: KEY_Q, KEY_Q: KEY_A, KEY_MINUS: KEY_PARENRIGHT,
		KEY_BRACKETLEFT: KEY_ASCIICIRCUM, KEY_BRACKETRIGHT: KEY_DOLLAR}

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
	_press(demo, KEY_Q)
	_expect(sky.quality == (quality + 1) % 4, "Q stepped the quality from %d to %d" % [quality, sky.quality])
	# A French keyboard labels the key at A's place Q: it moves left and leaves
	# the quality be. Its key at Q's place, labelled A, steps the quality.
	quality = sky.quality
	_press(demo, KEY_A, KEY_Q)
	_expect(sky.quality == quality, "a French Q, at A's place, stepped the quality")
	_press(demo, KEY_Q, KEY_A)
	_expect(sky.quality == (quality + 1) % 4, "a French A, at Q's place, did not step the quality")
	quality = sky.quality
	_press(demo, KEY_NONE, KEY_Q)
	_expect(sky.quality == (quality + 1) % 4, "Q from a keyboard that gives no place did not step the quality")
	_expect(is_equal_approx(sky.time_scale, 240.0), "the demo's clock starts at x%s, not x240" % sky.time_scale)
	_press(demo, KEY_BRACKETRIGHT)
	_expect(is_equal_approx(sky.time_scale, 960.0), "] made the clock x%s, not x960" % sky.time_scale)
	for i in 8:
		_press(demo, KEY_BRACKETLEFT)
	_expect(is_equal_approx(sky.time_scale, 1.0), "[ stopped at x%s, not at real time" % sky.time_scale)
	sky.time_scale = 300.0
	_press(demo, KEY_BRACKETLEFT)
	_expect(is_equal_approx(sky.time_scale, 240.0), "[ from x300 went to x%s, not x240" % sky.time_scale)
	_press(demo, KEY_SPACE)
	_expect(not sky.drive_time, "Space did not pause the clock")
	var hours: float = sky.hours
	_press(demo, KEY_T)
	_expect(is_equal_approx(sky.hours, hours + 1.0), "T moved the time from %.2f to %.2f" % [hours, sky.hours])
	_press(demo, KEY_T, KEY_NONE, true)
	_expect(is_equal_approx(sky.hours, hours), "Shift+T moved the time to %.2f, not back to %.2f" % [sky.hours, hours])
	var label: Label = demo.get_node(^"UI/Label")
	await get_tree().process_frame
	_expect(label.visible and _has_all(label.text, ["clock paused", "WASD or", "7 rain", "- snow", "[ / ]", "Q quality"]),
			"the text does not show the paused clock and the keys as a US keyboard labels them: %s" % label.text)
	demo._key_label = func(place: Key) -> int: return AZERTY.get(place, place)
	await get_tree().process_frame
	_expect(_has_all(label.text, ["ZQSD or", "7 rain", ") snow", "^ / $", "A quality"]),
			"the text does not name the keys as a French keyboard labels them: %s" % label.text)
	_press(demo, KEY_H)
	await get_tree().process_frame
	_expect(label.visible and not label.text.contains("7 rain"), "H did not leave the state alone: %s" % label.text)
	_press(demo, KEY_H)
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


## Sends the demo a press of the key at `place` on a US keyboard, which the
## layout in use calls `letter`: by default the same, as on a US layout. No
## place sends the letter alone, as some on-screen keyboards do.
func _press(demo: Node, place: Key, letter := KEY_NONE, shift := false) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.shift_pressed = shift
	key.physical_keycode = place
	key.keycode = letter if letter != KEY_NONE else place
	demo._unhandled_input(key)


func _has_all(text: String, parts: Array) -> bool:
	for part: String in parts:
		if not text.contains(part):
			return false
	return true


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
