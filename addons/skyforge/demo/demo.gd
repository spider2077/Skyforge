extends Node3D
## Skyforge demo: a ground plane, a few blocks and a free-look camera under a
## fast clock. WASD or the arrow keys move (Shift runs) and the mouse looks;
## after Esc, a click takes the mouse back. 1-0, - and = pick a weather (the
## last three are light, moderate and heavy snow), T and Shift+T move the time
## an hour, [ and ] slow and speed the clock, Space pauses it, L strikes
## lightning, I toggles indoors, Q steps the quality, H shows less text, then
## none, and F11 toggles full screen. The text also shows the frame rate and
## the GPU time of a frame.
##
## Every key goes by its place on the keyboard, named here as on a US layout,
## so the demo plays the same on any layout, and the text names each key as
## the layout in use labels it: on a French keyboard, Z Q S D move.
##
## Started with the user argument --agent-run (after "--" on the command line),
## as an AI agent or a script runs it beside someone at work, the demo stays
## out of the way: it never captures the mouse (mouse motion still turns the
## view), plays at a quarter of the volume and opens windowed on a second
## screen, if there is one. Launch it minimized, as Godot activates the window
## it opens:
##   godot --path <project> res://addons/skyforge/demo/demo.tscn -- --agent-run

const BACKGROUND_ARG := "--agent-run"
const BACKGROUND_VOLUME := 0.25
## Walking and running speeds (metres a second), the eye's height above the
## ground and how high the camera may climb.
const WALK := 12.0
const RUN := 80.0
const EYE := 1.7
const CEILING := 120.0
## The clock's paces, game seconds a real second: real time, ten times, an hour
## a minute, an hour in 15 seconds (the start), in 4 seconds and in 1.
const PACES: Array[float] = [1.0, 10.0, 60.0, 240.0, 960.0, 3600.0]

const NAMES: Array[StringName] = [&"clear", &"fair", &"windy", &"cloudy", &"dust_storm",
		&"overcast", &"rain", &"thunderstorm", &"fog", &"light_snow", &"snow", &"heavy_snow"]
## The keys that pick them, by their place on the keyboard.
const WEATHER_KEYS: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8,
		KEY_9, KEY_0, KEY_MINUS, KEY_EQUAL]

const _Skyforge := preload("res://addons/skyforge/skyforge.gd")

@onready var sky: _Skyforge = $Skyforge
@onready var label: Label = $UI/Label
@onready var camera: Camera3D = $Camera3D

## The text: 0 the state and the keys, 1 the state only, 2 none.
var overlay := 0
var _yaw := 0.0
var _pitch := 0.1
var _gpu_ms := 0.0
var _background := OS.get_cmdline_user_args().has(BACKGROUND_ARG)
## Names a key for the text, given by its place on a US keyboard: by default
## the label it bears in the layout in use.
var _key_label: Callable = _layout_label


func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	label.add_theme_constant_override(&"outline_size", 5)
	if not _background:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	AudioServer.set_bus_volume_db(0, linear_to_db(BACKGROUND_VOLUME))
	if DisplayServer.get_name() == "headless":
		return
	var primary := DisplayServer.get_primary_screen()
	for screen in DisplayServer.get_screen_count():
		if screen != primary:
			var area := DisplayServer.screen_get_usable_rect(screen)
			var window := get_window()
			window.mode = Window.MODE_WINDOWED
			window.size = window.size.min(area.size)
			window.position = area.position + (area.size - window.size) / 2
			return


func _process(delta: float) -> void:
	camera.rotation = Vector3(_pitch, _yaw, 0)
	var move := Vector3(Input.get_axis(&"ui_left", &"ui_right") + _held(KEY_A, KEY_D), 0,
			Input.get_axis(&"ui_up", &"ui_down") + _held(KEY_W, KEY_S)).limit_length(1.0)
	var speed := RUN if Input.is_key_pressed(KEY_SHIFT) else WALK
	var at := camera.global_position + camera.global_basis * move * delta * speed
	at.y = clampf(at.y, EYE, CEILING)
	camera.global_position = at
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_gpu_ms = lerpf(_gpu_ms, gpu, minf(delta * 4.0, 1.0))
	label.visible = overlay < 2
	if label.visible:
		label.text = _state() if overlay == 1 else _state() + "\n" + _help()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _background):
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.4, 1.4)
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not _background:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	# By its place; by its letter only from a keyboard that gives no place, as
	# some on-screen ones do.
	var place := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	var weather := WEATHER_KEYS.find(place)
	if weather >= 0:
		sky.set_weather(NAMES[weather], 0.1)
		return
	match place:
		KEY_BRACKETLEFT:
			_step_pace(-1)
		KEY_BRACKETRIGHT:
			_step_pace(1)
		KEY_Q:
			sky.quality = ((sky.quality + 1) % 4) as _Skyforge.Quality
		KEY_T:
			sky.hours += -1.0 if key.shift_pressed else 1.0
		KEY_SPACE:
			sky.drive_time = not sky.drive_time
		KEY_L:
			sky.lightning.strike()
		KEY_I:
			sky.set_indoors(not sky.is_indoors())
		KEY_H:
			overlay = (overlay + 1) % 3
		KEY_F11:
			var window := get_window()
			var full := window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
			window.mode = Window.MODE_WINDOWED if full else Window.MODE_FULLSCREEN
		KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The time, the weather, the quality, the clock's pace and the frame's cost.
func _state() -> String:
	var clock := fposmod(sky.hours, 24.0)
	var pace := "clock paused"
	if sky.drive_time:
		pace = "clock ×%s" % (str(roundi(sky.time_scale)) if sky.time_scale >= 1.0 else String.num(sky.time_scale, 2))
	return "%02d:%02d  %s  wind %.2f  wet %.2f  snow %.2f  %.0f C  %s%s  ·  %s  ·  %d fps, GPU %.1f ms" % [
			int(clock), int(fmod(clock, 1.0) * 60.0), sky.weather.current, sky.wind_strength,
			sky.weather.wetness, sky.weather.snow_cover, sky.weather.temperature_c,
			["LOW", "MEDIUM", "HIGH", "ULTRA"][sky.quality], "  (indoors)" if sky.is_indoors() else "",
			pace, Engine.get_frames_per_second(), _gpu_ms]


## The keys, named as the layout in use labels them.
func _help() -> String:
	var weathers := PackedStringArray()
	for i in NAMES.size():
		weathers.append("%s %s" % [_key(WEATHER_KEYS[i] as Key), String(NAMES[i]).replace("_", " ")])
	return "\n".join(PackedStringArray([
			"%s%s%s%s or the arrows move, Shift runs, the mouse looks; after Esc, a click takes the mouse back"
					% [_key(KEY_W), _key(KEY_A), _key(KEY_S), _key(KEY_D)],
			"Weather:  " + "   ".join(weathers.slice(0, 6)),
			"              " + "   ".join(weathers.slice(6)),
			"%s / Shift+%s an hour on / back   ·   %s / %s a slower / faster clock   ·   Space pauses the clock"
					% [_key(KEY_T), _key(KEY_T), _key(KEY_BRACKETLEFT), _key(KEY_BRACKETRIGHT)],
			"%s lightning   ·   %s indoors   ·   %s quality   ·   %s less text   ·   F11 full screen"
					% [_key(KEY_L), _key(KEY_I), _key(KEY_Q), _key(KEY_H)]]))


## A key's name in the text, given by its place on a US keyboard: its label in
## the layout in use, or its US name where that label is not a character.
func _key(place: Key) -> String:
	var label: int = _key_label.call(place)
	return String.chr(label if label > KEY_SPACE and label < KEY_SPECIAL else place)


## The label that the key at `place` on a US keyboard bears in the layout in
## use; the US one where there are no layouts, as when headless.
func _layout_label(place: Key) -> Key:
	if DisplayServer.keyboard_get_layout_count() > 0:
		return DisplayServer.keyboard_get_label_from_physical(place)
	return place


## 1 while `plus` is held, -1 while `minus` is, by their place on the keyboard.
func _held(minus: Key, plus: Key) -> float:
	return float(Input.is_physical_key_pressed(plus)) - float(Input.is_physical_key_pressed(minus))


## Steps the clock's pace along PACES; from a pace between two, to the nearer
## one in that direction.
func _step_pace(step: int) -> void:
	var index := PACES.bsearch(sky.time_scale)
	if step < 0 or (index < PACES.size() and is_equal_approx(PACES[index], sky.time_scale)):
		index += step
	sky.time_scale = PACES[clampi(index, 0, PACES.size() - 1)]
