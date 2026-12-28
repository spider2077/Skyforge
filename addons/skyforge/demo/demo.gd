extends Node3D
## Skyforge demo: a ground plane, a few blocks and a free-look camera under a
## fast clock. Keys: 1-0, - and = pick a weather (the last three are light,
## moderate and heavy snow), T and Shift+T move the time, Space pauses the
## clock, L strikes lightning, I toggles indoors, Q steps the quality.
## Arrow keys move, the mouse looks.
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

const NAMES: Array[StringName] = [&"clear", &"fair", &"windy", &"cloudy", &"dust_storm",
		&"overcast", &"rain", &"thunderstorm", &"fog", &"light_snow", &"snow", &"heavy_snow"]

const _Skyforge := preload("res://addons/skyforge/skyforge.gd")

@onready var sky: _Skyforge = $Skyforge
@onready var label: Label = $UI/Label
@onready var camera: Camera3D = $Camera3D

var _yaw := 0.0
var _pitch := 0.1
var _background := OS.get_cmdline_user_args().has(BACKGROUND_ARG)


func _ready() -> void:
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
	var move := Vector3(Input.get_axis(&"ui_left", &"ui_right"), 0, Input.get_axis(&"ui_up", &"ui_down"))
	camera.global_position += camera.global_basis * move * delta * 12.0
	camera.rotation = Vector3(_pitch, _yaw, 0)
	var clock := fposmod(sky.hours, 24.0)
	label.text = "%02d:%02d  %s  wind %.2f  wet %.2f  snow %.2f  %.0f C  %s%s\n1-0 - = weather · T time · Space pause · L lightning · I indoors · Q quality" % [
		int(clock), int(fmod(clock, 1.0) * 60.0), sky.weather.current, sky.wind_strength,
		sky.weather.wetness, sky.weather.snow_cover, sky.weather.temperature_c,
		["LOW", "MEDIUM", "HIGH", "ULTRA"][sky.quality], "  (indoors)" if sky.is_indoors() else ""]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _background):
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.4, 1.4)
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode >= KEY_0 and key.keycode <= KEY_9:
		var index := (key.keycode - KEY_1 + 10) % 10
		sky.set_weather(NAMES[index], 0.1)
	match key.keycode:
		KEY_MINUS:
			sky.set_weather(NAMES[10], 0.1)
		KEY_EQUAL:
			sky.set_weather(NAMES[11], 0.1)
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
		KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
