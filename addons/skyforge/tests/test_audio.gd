extends Node
## The weather sound on its own. A loop fades out in the same time at 20 and at
## 144 frames a second, more update() calls in a frame add nothing, and it
## starts when it turns on and stops once it has faded out. Each strike, once a
## new clip is made on the worker thread, plays thunder nobody has heard yet,
## with a sound of its own, and two players never play the same clip at once.

const _Audio := preload("res://addons/skyforge/audio/weather_audio.gd")
const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")

var _failures: Array = []


func run_test() -> Array:
	var audio := _Audio.new()
	add_child(audio)
	var synthesized_now := func() -> bool: return audio.ready_to_play
	var synthesized: bool = await _wait_until(synthesized_now, 60.0)
	_expect(synthesized, "the weather sounds were not synthesized in 60 s")
	if synthesized:
		_test_fades(audio)
		await _test_thunder(audio)
	# Freeing the node waits for a thunder clip still being made.
	audio.queue_free()
	await get_tree().process_frame
	return _failures


# The fades, with the frames run by hand and no real frame in between.
func _test_fades(audio: _Audio) -> void:
	var rain := audio.get_node(^"Rain") as AudioStreamPlayer
	var at_20 := _fade_out_seconds(audio, rain, 20.0, 1)
	var at_144 := _fade_out_seconds(audio, rain, 144.0, 1)
	var three_calls := _fade_out_seconds(audio, rain, 144.0, 3)
	_expect(absf(at_20 - at_144) < 0.06, "the rain fades out in %.2f s at 20 fps and in %.2f s at 144 fps" % [at_20, at_144])
	_expect(absf(three_calls - at_144) < 0.01, "the rain fades out in %.2f s with three update() calls a frame and in %.2f s with one" % [three_calls, at_144])
	_expect(at_144 > 0.7 and at_144 < 1.0, "the rain fades out in %.2f s, not about 0.85 s" % at_144)


## Seconds the rain loop takes from full to silent (-79 dB, where it stops) at
## fps frames a second, with update() called calls times a frame.
func _fade_out_seconds(audio: _Audio, rain: AudioStreamPlayer, fps: float, calls: int) -> float:
	var wet := _Preset.new()
	wet.rain = 1.0
	var dry := _Preset.new()
	dry.rain = 0.0
	for i in int(fps * 5.0):
		_frame(audio, wet, fps, calls)
	_expect(rain.playing, "the rain loop did not start at %.0f fps" % fps)
	var frames := 0
	while rain.volume_db > -79.0 and frames < int(fps * 10.0):
		_frame(audio, dry, fps, calls)
		frames += 1
	_expect(not rain.playing, "the rain loop did not stop at %.0f fps" % fps)
	return frames / fps


## One frame: update() calls times, as Skyforge and its setters call it, then
## the node's own frame.
func _frame(audio: _Audio, state: _Preset, fps: float, calls: int) -> void:
	for i in calls:
		audio.update(state, 0.0, 0.0, false)
	audio._process(1.0 / fps)


# Three near strikes, each once a new near clip is ready; then at once a fourth
# on the second player, stopped first, while the first most likely still plays
# the clip heard longest ago; then a far one.
func _test_thunder(audio: _Audio) -> void:
	var players: Array[AudioStreamPlayer3D] = []
	for i in 3:
		players.append(audio.get_node("Thunder%d" % i) as AudioStreamPlayer3D)
	var heard: Array[AudioStreamWAV] = []
	var new_near := func() -> bool: return not heard.has(audio.stream(&"thunder_near"))
	for strike in 3:
		var made: bool = await _wait_until(new_near, 30.0)
		if not made:
			_failures.append("no new near thunder was made in 30 s for near strike %d" % (strike + 1))
			return
		var clip := audio.stream(&"thunder_near")
		for earlier in heard:
			_expect(clip.data != earlier.data, "near strike %d sounds the same as an earlier one" % (strike + 1))
		await _strike(audio, true)
		_expect(_playing(players).has(clip), "near strike %d did not play the new near thunder" % (strike + 1))
		heard.append(clip)
	# The second player falls quiet first. The first most likely still plays the
	# clip heard longest ago, so the fourth strike, on the second player, has to
	# pass over that clip. With all three playing, the strike would cut off the
	# first and take back its own clip, which any pick would do.
	players[1].stop()
	await _strike(audio, true)
	_expect(_all_different(_playing(players)), "two thunder players play the same clip after four near strikes")
	var far := audio.stream(&"thunder_far")
	await _strike(audio, false)
	_expect(far != null and far.get_length() > 10.0 and _playing(players).has(far), "a far strike did not play a far clip")
	_expect(_all_different(_playing(players)), "two thunder players play the same clip after a far strike")


## A strike whose sound arrives at once (no distance), then two frames, so the
## node has played it.
func _strike(audio: _Audio, near: bool) -> void:
	audio.thunder(Vector3(300, 0, 0), 0.0, near)
	await get_tree().process_frame
	await get_tree().process_frame


## The clips the thunder players are playing now.
func _playing(players: Array[AudioStreamPlayer3D]) -> Array[AudioStream]:
	var clips: Array[AudioStream] = []
	for player in players:
		if player.playing:
			clips.append(player.stream)
	return clips


func _all_different(clips: Array[AudioStream]) -> bool:
	for clip in clips:
		if clips.count(clip) > 1:
			return false
	return true


## Waits frame by frame until done() is true, for at most seconds of real time.
func _wait_until(done: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
