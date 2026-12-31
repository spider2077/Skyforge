class_name SkyforgeAudio
extends Node
## The sound of the weather, made in code with no sound files, the way
## abyssal-garden does it: a few seconds of noise are synthesized at start (on
## a worker thread), then shaped live by filters, volume and playback speed
## that follow the wind, the gusts, the rain and the lightning.
##
## Layers:
## - wind: brown noise through a band-pass whose centre and level follow the gusts;
## - howl: a narrow resonance that sweeps with strong gusts;
## - rain: pink noise with a patter of drops; on a roof indoors;
## - hail: sharp ticks;
## - thunder: a crack and a long rumble, delayed by the distance (343 m/s). Each
##   strike takes a clip nobody has heard yet and the worker thread makes a new
##   one from a new seed in its place, so a sound repeats only when strikes come
##   faster than the clips are made.
## Indoors the whole bus is muffled by a low-pass.

const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")
const BUS := &"Skyforge"
const WIND_BUS := &"Skyforge Wind"
const RATE := 22050
const SPEED_OF_SOUND := 343.0
## How fast a layer's level moves to the one the weather asks for, in dB a
## second: its fades in and out and its swells in the gusts, at any frame rate.
const FADE_DB_PER_SECOND := 90.0
## Thunder clips kept of each kind, near and far: one for each of the three
## thunder players, so once they are made a strike never has to take a clip
## another one is playing.
const THUNDER_CLIPS := 3

var parent_bus: StringName = &"Master"
var volume_db := 0.0
## True once the sounds are synthesized and playing.
var ready_to_play := false

var _wind: AudioStreamPlayer
var _howl: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _drops: AudioStreamPlayer
var _hail: AudioStreamPlayer
## The level each loop fades to (dB) and whether it plays, set by update().
var _target_db: Dictionary[AudioStreamPlayer, float] = {}
var _on: Dictionary[AudioStreamPlayer, bool] = {}
var _thunder_players: Array[AudioStreamPlayer3D] = []
## Thunder clips nobody has heard yet, and heard ones, the longest ago first. A
## heard clip is kept only until a fresh one takes its place, for a strike that
## comes before then.
var _near_fresh: Array[AudioStreamWAV] = []
var _near_heard: Array[AudioStreamWAV] = []
var _far_fresh: Array[AudioStreamWAV] = []
var _far_heard: Array[AudioStreamWAV] = []
## Thunder clips still to make, in order: true is near.
var _to_make: Array[bool] = []
## The clip the worker task is making and whether it is near. The task writes
## _made; the main thread reads it only once the task has completed.
var _made: AudioStreamWAV
var _making_near := false
var _pending: Array[Dictionary] = []
var _task := -1
var _streams: Dictionary = {}
## Seeds for the thunder and the places the loops start at. Main thread only.
var _rng := RandomNumberGenerator.new()
var _indoors := false
var _time := 0.0


func _ready() -> void:
	_rng.randomize()
	_ensure_buses()
	_wind = _player("Wind", WIND_BUS)
	_howl = _player("Howl", BUS)
	_rain = _player("Rain", BUS)
	_drops = _player("Drops", BUS)
	_hail = _player("Hail", BUS)
	for i in 3:
		var player := AudioStreamPlayer3D.new()
		player.name = "Thunder%d" % i
		player.bus = BUS
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		player.max_db = 6.0
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(player)
		_thunder_players.append(player)
	# The loops keep their fixed seed; the first thunder gets new seeds each time.
	_task = WorkerThreadPool.add_task(_synthesize.bind(_rng.randi(), _rng.randi()), false, "Skyforge sounds")


func _exit_tree() -> void:
	# The worker task writes to this node, so it has to end before the node is
	# freed. What it made is kept, for when the node comes back into the tree.
	if _task >= 0:
		_end_task()


func _process(delta: float) -> void:
	_time += delta
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_end_task()
	if not ready_to_play and _task < 0:
		_start()
	_fade(delta)
	for i in range(_pending.size() - 1, -1, -1):
		_pending[i].wait -= delta
		if _pending[i].wait <= 0.0:
			_play_thunder(_pending[i])
			_pending.remove_at(i)
	# New thunder clips, one at a time: the rest of the pool at start, then one
	# for each fresh clip a strike has used.
	if ready_to_play and _task < 0 and not _to_make.is_empty():
		_making_near = _to_make.pop_front()
		_task = WorkerThreadPool.add_task(_make_thunder.bind(_making_near, _rng.randi()), false, "Skyforge thunder")


## Sets every layer for the weather now. Skyforge calls it each frame, and
## again from set_weather_now() and set_indoors(): the levels are targets that
## _process() fades to at FADE_DB_PER_SECOND, so extra calls add no steps.
func update(state: _Preset, wind: float, gust: float, indoors: bool) -> void:
	if indoors != _indoors:
		_indoors = indoors
		_muffle(indoors)
	if not ready_to_play:
		return
	# Wind: louder and brighter in gusts, like air past the ears.
	var wind_level := clampf(wind * 1.1, 0.0, 1.0)
	_level(_wind, lerpf(-40.0, -4.0, sqrt(wind_level)) + gust * 4.0, wind_level > 0.02)
	var band := AudioServer.get_bus_effect(AudioServer.get_bus_index(WIND_BUS), 0) as AudioEffectBandPassFilter
	if band != null:
		band.cutoff_hz = lerpf(180.0, 900.0, wind_level) + gust * 700.0
		band.resonance = lerpf(0.6, 0.85, gust)
	_wind.pitch_scale = lerpf(0.8, 1.2, wind_level) + gust * 0.15
	# Howl: only strong wind howls, rising and falling with each gust.
	var howl := clampf((wind - 0.5) * 2.0, 0.0, 1.0) * (0.3 + 0.7 * gust)
	_level(_howl, lerpf(-40.0, -9.0, howl), howl > 0.02)
	_howl.pitch_scale = 0.8 + gust * 0.5 + 0.05 * sin(_time * 0.7)
	# Rain, its drops and hail. Indoors the rain drums on the roof instead.
	var rain := clampf(state.rain, 0.0, 1.0)
	_level(_rain, lerpf(-38.0, -3.0, sqrt(rain)) + (-4.0 if indoors else 0.0), rain > 0.02)
	_rain.pitch_scale = lerpf(0.85, 1.1, rain)
	_level(_drops, lerpf(-34.0, -8.0, sqrt(rain)) + (5.0 if indoors else 0.0), rain > 0.02)
	_drops.pitch_scale = 0.7 if indoors else 1.0
	var hail := clampf(state.hail, 0.0, 1.0)
	_level(_hail, lerpf(-30.0, -2.0, sqrt(hail)) + (4.0 if indoors else 0.0), hail > 0.02)


## Plays thunder for a strike, after the time the sound takes to arrive.
func thunder(at: Vector3, distance: float, ground: bool) -> void:
	_pending.append({"at": at, "distance": distance, "ground": ground, "wait": distance / SPEED_OF_SOUND})


## The synthesized sound for a layer (wind, howl, rain, drops, hail,
## thunder_near, thunder_far), or null before the synthesis is done. Thunder is
## renewed as strikes use it: thunder_near and thunder_far give the clip a near
## or far strike would play now.
func stream(id: StringName) -> AudioStreamWAV:
	# Before ready_to_play the worker thread may still be writing _streams.
	if not ready_to_play:
		return null
	if id == &"thunder_near" or id == &"thunder_far":
		return _next_thunder(id == &"thunder_near", _thunder_player())
	return _streams.get(id)


func _play_thunder(strike: Dictionary) -> void:
	if not ready_to_play:
		return
	var player := _thunder_player()
	var distance: float = strike.distance
	var near: bool = distance < 1800.0 and strike.ground
	var clip := _take_thunder(near, player)
	if clip == null:
		return
	player.stream = clip
	var listener := _listener()
	var toward: Vector3 = strike.at - listener
	toward.y = 0.0
	player.global_position = listener + (toward.normalized() if toward.length() > 1.0 else Vector3.FORWARD) * 20.0 + Vector3(0, 8, 0)
	player.volume_db = clampf(4.0 - 20.0 * log(maxf(distance, 200.0) / 400.0) / log(10.0), -30.0, 4.0) + volume_db
	player.pitch_scale = randf_range(0.85, 1.1) * lerpf(1.0, 0.8, clampf(distance / 8000.0, 0.0, 1.0))
	player.play()


func _listener() -> Vector3:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera.global_position if camera != null else Vector3.ZERO


func _player(player_name: String, bus: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	player.bus = bus
	player.volume_db = -80.0
	add_child(player)
	return player


## Sets the level a loop fades to (dB) and whether it plays; _fade() takes it there.
func _level(player: AudioStreamPlayer, db: float, on: bool) -> void:
	_target_db[player] = db + volume_db if on else -80.0
	_on[player] = on


## Moves each loop's level towards its target at FADE_DB_PER_SECOND, starts a
## loop at a random place when it turns on and stops it once it has faded out.
func _fade(delta: float) -> void:
	var step := FADE_DB_PER_SECOND * delta
	for player: AudioStreamPlayer in _target_db:
		var on: bool = _on[player]
		player.volume_db = move_toward(player.volume_db, _target_db[player], step)
		if on and not player.playing and player.stream != null:
			player.play(_rng.randf() * player.stream.get_length())
		elif not on and player.playing and player.volume_db <= -79.0:
			player.stop()


func _start() -> void:
	_wind.stream = _streams.get(&"wind")
	_howl.stream = _streams.get(&"howl")
	_rain.stream = _streams.get(&"rain")
	_drops.stream = _streams.get(&"drops")
	_hail.stream = _streams.get(&"hail")
	# The first thunder of each kind; the rest is made in the background.
	_add_thunder(_streams.get(&"thunder_near"), true)
	_add_thunder(_streams.get(&"thunder_far"), false)
	_streams.erase(&"thunder_near")
	_streams.erase(&"thunder_far")
	for i in THUNDER_CLIPS - 1:
		_to_make.append(true)
		_to_make.append(false)
	ready_to_play = true


## Waits for the worker task, done already unless the node is leaving the tree,
## and puts the thunder clip it made, if any, with the others. The sounds made
## at start stay in _streams for _start().
func _end_task() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _made != null:
		_add_thunder(_made, _making_near)
		_made = null


## Puts a new thunder clip with the fresh ones of its kind. Past THUNDER_CLIPS
## of the kind, the clip heard last goes; the ones heard longest ago stay, for
## strikes that come faster than new clips are made.
func _add_thunder(clip: AudioStreamWAV, near: bool) -> void:
	if clip == null:
		return
	var fresh: Array[AudioStreamWAV] = _near_fresh if near else _far_fresh
	var heard: Array[AudioStreamWAV] = _near_heard if near else _far_heard
	fresh.append(clip)
	if fresh.size() + heard.size() > THUNDER_CLIPS and not heard.is_empty():
		heard.pop_back()


## The thunder player a strike takes: a free one, or else the first, which is
## cut off.
func _thunder_player() -> AudioStreamPlayer3D:
	for player in _thunder_players:
		if not player.playing:
			return player
	return _thunder_players[0]


## The clip a strike of this kind would take now on player: a fresh one, or
## else the one heard longest ago, passing over clips another player is still
## playing while it can.
func _next_thunder(near: bool, player: AudioStreamPlayer3D) -> AudioStreamWAV:
	var fresh: Array[AudioStreamWAV] = _near_fresh if near else _far_fresh
	if not fresh.is_empty():
		return fresh[0]
	var heard: Array[AudioStreamWAV] = _near_heard if near else _far_heard
	if heard.is_empty():
		return null
	for clip: AudioStreamWAV in heard:
		if not _sounding(clip, player):
			return clip
	return heard[0]


## Takes the clip for a strike of this kind on player. A fresh clip joins the
## heard ones and a new one is made to replace it; a heard one moves to the end.
func _take_thunder(near: bool, player: AudioStreamPlayer3D) -> AudioStreamWAV:
	var clip := _next_thunder(near, player)
	if clip == null:
		return null
	var fresh: Array[AudioStreamWAV] = _near_fresh if near else _far_fresh
	var heard: Array[AudioStreamWAV] = _near_heard if near else _far_heard
	if fresh.has(clip):
		fresh.erase(clip)
		_to_make.append(near)
	else:
		heard.erase(clip)
	heard.append(clip)
	return clip


## True if a thunder player other than skip is playing clip.
func _sounding(clip: AudioStreamWAV, skip: AudioStreamPlayer3D) -> bool:
	for player in _thunder_players:
		if player != skip and player.playing and player.stream == clip:
			return true
	return false


## Makes the Skyforge buses if they are missing: Skyforge (low-pass for indoors,
## off at first) to the parent bus, and Skyforge Wind (band-pass) to Skyforge.
func _ensure_buses() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
		var muffle := AudioEffectLowPassFilter.new()
		muffle.cutoff_hz = 700.0
		AudioServer.add_bus_effect(index, muffle)
		AudioServer.set_bus_effect_enabled(index, 0, false)
	AudioServer.set_bus_send(AudioServer.get_bus_index(BUS), parent_bus)
	if AudioServer.get_bus_index(WIND_BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, WIND_BUS)
		var band := AudioEffectBandPassFilter.new()
		band.cutoff_hz = 400.0
		AudioServer.add_bus_effect(index, band)
	AudioServer.set_bus_send(AudioServer.get_bus_index(WIND_BUS), BUS)


func _muffle(indoors: bool) -> void:
	var index := AudioServer.get_bus_index(BUS)
	AudioServer.set_bus_effect_enabled(index, 0, indoors)
	AudioServer.set_bus_volume_db(index, -6.0 if indoors else 0.0)


# --- synthesis (worker thread: touches no node) --------------------------------

func _synthesize(near_seed: int, far_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7331
	_streams[&"wind"] = _loop(_brown(rng, 9.0, 0.02), 0.5)
	_streams[&"howl"] = _loop(_resonance(rng, 8.0, [310.0, 465.0, 620.0], 0.0025), 0.5)
	_streams[&"rain"] = _loop(_pink(rng, 7.0), 0.5)
	_streams[&"drops"] = _loop(_drops_noise(rng, 6.0, 140.0, 0.0009, 0.35), 0.4)
	_streams[&"hail"] = _loop(_drops_noise(rng, 5.0, 45.0, 0.0002, 0.9), 0.3)
	_streams[&"thunder_near"] = _thunder_clip(true, near_seed)
	_streams[&"thunder_far"] = _thunder_clip(false, far_seed)


## One new thunder clip, on the worker thread. It writes only _made, which the
## main thread reads once the task has completed.
func _make_thunder(near: bool, seed_value: int) -> void:
	_made = _thunder_clip(near, seed_value)


## A thunder clip from its own seed: near (9 s, with a crack) or far (11 s).
static func _thunder_clip(near: bool, seed_value: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return _one_shot(_thunder(rng, 9.0 if near else 11.0, near))


## Brown noise: a random walk, deep and soft (wind). step sets how fast it moves.
static func _brown(rng: RandomNumberGenerator, seconds: float, step: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var b := 0.0
	var slow := 0.0
	for i in n:
		b = (b + step * (rng.randf() * 2.0 - 1.0)) / (1.0 + step)
		slow += (rng.randf() * 2.0 - 1.0 - slow) * 0.00002
		out[i] = b * (3.5 + slow * 40.0)
	return _normalize(out, 0.7)


## Pink noise (Paul Kellet's filter): the hiss of steady rain.
static func _pink(rng: RandomNumberGenerator, seconds: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var hp := 0.0
	var last := 0.0
	for i in n:
		var white := rng.randf() * 2.0 - 1.0
		b0 = 0.99765 * b0 + white * 0.0990460
		b1 = 0.96300 * b1 + white * 0.2965164
		b2 = 0.57000 * b2 + white * 1.0526913
		var pink := b0 + b1 + b2 + white * 0.1848
		# A gentle high-pass: rain has little rumble.
		hp = 0.97 * (hp + pink - last)
		last = pink
		out[i] = hp
	return _normalize(out, 0.6)


## Noise filtered by a few resonances: the howl of wind round corners.
static func _resonance(rng: RandomNumberGenerator, seconds: float, freqs: Array, bandwidth: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var states := []
	for f: float in freqs:
		var r := 1.0 - bandwidth * TAU
		states.append({"a1": 2.0 * r * cos(TAU * f / RATE), "a2": -r * r, "y1": 0.0, "y2": 0.0})
	var drift := 0.0
	for i in n:
		var x := rng.randf() * 2.0 - 1.0
		drift += (rng.randf() * 2.0 - 1.0 - drift) * 0.0003
		var y := 0.0
		for s: Dictionary in states:
			var v: float = x * 0.02 + s.a1 * s.y1 + s.a2 * s.y2
			s.y2 = s.y1
			s.y1 = v
			y += v
		out[i] = y * (0.6 + drift * 2.0)
	return _normalize(out, 0.6)


## Sparse drops or ticks: per_second drops, each a short burst of decay seconds.
static func _drops_noise(rng: RandomNumberGenerator, seconds: float, per_second: float, decay: float, sharp: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var count := int(seconds * per_second)
	for k in count:
		var start := rng.randi_range(0, n - 1)
		var amp := pow(rng.randf(), 2.0) * (0.4 + 0.6 * sharp)
		var tone := rng.randf_range(1800.0, 5200.0)
		var length := int(decay * RATE * rng.randf_range(4.0, 9.0))
		for j in length:
			var i := (start + j) % n
			var t := float(j) / RATE
			var env := exp(-t / decay)
			out[i] += amp * env * (sin(TAU * tone * t) * (1.0 - sharp) + (rng.randf() * 2.0 - 1.0) * sharp)
	return _normalize(out, 0.7)


## Thunder: a crack (near only), then a rumble of overlapping rolls that dies
## away over seconds. Low-passed noise with a slow, lumpy envelope.
static func _thunder(rng: RandomNumberGenerator, seconds: float, near: bool) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rolls := []
	for k in rng.randi_range(4, 8):
		rolls.append({"at": rng.randf_range(0.0, seconds * 0.55) + (0.15 if near else 0.6), "size": rng.randf_range(0.3, 1.0), "len": rng.randf_range(0.6, 2.4)})
	var lp1 := 0.0
	var lp2 := 0.0
	var crack_lp := 0.0
	var cutoff := 0.035 if near else 0.012
	for i in n:
		var t := float(i) / RATE
		var env := 0.0
		for r: Dictionary in rolls:
			var dt: float = t - r.at
			if dt > -0.08:
				env += r.size * (smoothstep(-0.08, 0.05, dt) * exp(-maxf(dt, 0.0) / r.len))
		env *= 1.0 - smoothstep(seconds * 0.8, seconds, t)
		var white := rng.randf() * 2.0 - 1.0
		lp1 += (white - lp1) * cutoff
		lp2 += (lp1 - lp2) * cutoff
		var rumble := lp2 * env * 9.0
		var crack := 0.0
		if near and t < 0.6:
			crack_lp += (white - crack_lp) * 0.45
			crack = crack_lp * exp(-t / 0.09) * (1.0 + 0.6 * sin(t * 90.0)) * 1.3
		out[i] = rumble + crack
	return _normalize(out, 0.95)


static func _normalize(samples: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var top := 0.0001
	for v in samples:
		top = maxf(top, absf(v))
	var k := peak / top
	for i in samples.size():
		samples[i] *= k
	return samples


## A seamless loop: the last fade_seconds are cross-faded into the start.
static func _loop(samples: PackedFloat32Array, fade_seconds: float) -> AudioStreamWAV:
	var fade := mini(int(fade_seconds * RATE), samples.size() / 3)
	var n := samples.size() - fade
	for i in fade:
		var k := float(i) / fade
		samples[i] = samples[i] * k + samples[n + i] * (1.0 - k)
	samples.resize(n)
	var wav := _wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


static func _one_shot(samples: PackedFloat32Array) -> AudioStreamWAV:
	return _wav(samples)


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
