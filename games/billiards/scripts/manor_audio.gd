class_name ManorAudio
extends Node3D
## Every sound at the table, driven by the physics.
##
## The files come from tools/make_sounds.py, which explains how each is built.
## Two things it relies on this script for:
##
##   * A harder hit picks a different LAYER (soft / mid / hard). A fast click is
##     brighter because the balls touch for less time; it is not the same click
##     played at a higher pitch. Pitch only wanders a few percent here, so that
##     repeats are not heard as repeats.
##   * The room is already in the files. Web exports may not run bus effects, so
##     the bus reverb below is only a trace of extra space.

const IMPACT_POOL_SIZE := 24            ## a break is a dozen contacts inside a few frames
const BUS_NAME := "Manor Table"
const DIR := "res://audio/"
const AMBIENCE_DB := -17.0

var impact_players: Array[AudioStreamPlayer3D] = []
var impact_cursor := 0
var roll_player: AudioStreamPlayer3D
var replay_player: AudioStreamPlayer
var ambience_player: AudioStreamPlayer
var ui_player: AudioStreamPlayer
var bus_index := -1
var master_level := 0.85
var replay_mix_active := false

var _streams := {}                       ## family -> Array[AudioStream]
var _last := {}                          ## family -> the variant played last


func configure(level: float) -> void:
	master_level = clampf(level, 0.0, 1.0)
	_ensure_audio_bus()
	for layer in ["soft", "mid", "hard"]:
		_load_family("click_" + layer, 4)
		_load_family("cue_" + layer, 2)
	for layer in ["soft", "hard"]:
		_load_family("cushion_" + layer, 3)
	_load_family("pocket", 3)
	for single in ["rack", "ball_set"]:
		_streams[single] = [_one(single)]
	for index in IMPACT_POOL_SIZE:
		var player := AudioStreamPlayer3D.new()
		player.name = "Impact%02d" % index
		player.bus = BUS_NAME
		player.max_distance = 30.0
		player.unit_size = 4.0
		player.panning_strength = 0.7
		add_child(player)
		impact_players.append(player)
	roll_player = AudioStreamPlayer3D.new()
	roll_player.name = "ClothRoll"
	roll_player.bus = BUS_NAME
	roll_player.stream = _looped("roll_loop")
	roll_player.max_distance = 24.0
	roll_player.unit_size = 4.0
	roll_player.volume_db = -60.0
	add_child(roll_player)
	replay_player = _flat_player("ReplaySwell", _one("replay"), -12.0)
	ambience_player = _flat_player("RoomTone", _looped("ambience_loop"), AMBIENCE_DB)
	ui_player = _flat_player("Interface", _one("ui_tap"), -8.0)
	set_master_level(master_level)
	if _audible():
		roll_player.play()
		ambience_player.play()


func set_master_level(level: float) -> void:
	master_level = clampf(level, 0.0, 1.0)
	if bus_index >= 0:
		AudioServer.set_bus_mute(bus_index, master_level <= 0.001)
		AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(master_level, 0.001)))


# ---------------------------------------------------------------- contacts ---
func play_impact(hit_position: Vector3, intensity: float, cushion: bool) -> void:
	if intensity < 0.08:
		return
	var family := ""
	if cushion:
		family = "cushion_hard" if intensity > 2.2 else "cushion_soft"
	else:
		family = "click_hard" if intensity > 3.2 else ("click_mid" if intensity > 0.9 else "click_soft")
	_play_at(family, hit_position, impact_volume_db(intensity, cushion), impact_pitch(intensity, cushion))


## The tip meeting the cue ball. `power` is the stroke's, 0..1.
func play_cue_strike(hit_position: Vector3, power: float) -> void:
	var family := "cue_hard" if power > 0.62 else ("cue_mid" if power > 0.25 else "cue_soft")
	_play_at(family, hit_position, lerpf(-15.0, 0.0, pow(clampf(power, 0.0, 1.0), 0.6)), 1.0)


## `speed` is the ball's as it reached the pocket.
func play_pocket(hit_position: Vector3, speed: float) -> void:
	_play_at("pocket", hit_position, clampf(linear_to_db(0.45 + speed * 0.14), -7.0, 1.5), randf_range(0.96, 1.05))


func play_rack(at: Vector3) -> void:
	_play_at("rack", at, -7.0, 1.0)


func play_ball_set(at: Vector3) -> void:
	_play_at("ball_set", at, -7.0, 1.0)


func play_ui() -> void:
	if _audible():
		ui_player.play()


func update_roll(balls: Array[RigidBody3D], active: bool) -> void:
	if roll_player == null:
		return
	if not active or replay_mix_active:
		roll_player.volume_db = move_toward(roll_player.volume_db, -60.0, 3.0)
		return
	var speed_sum := 0.0
	var weighted_position := Vector3.ZERO
	for ball in balls:
		if not is_instance_valid(ball) or bool(ball.get("pocketed")):
			continue
		var speed := ball.linear_velocity.length()
		if speed < 0.025:
			continue
		speed_sum += speed
		weighted_position += ball.global_position * speed
	if speed_sum <= 0.025:
		roll_player.volume_db = move_toward(roll_player.volume_db, -60.0, 2.2)
		return
	roll_player.global_position = weighted_position / speed_sum
	var target_db := linear_to_db(roll_level(speed_sum))
	roll_player.volume_db = move_toward(roll_player.volume_db, target_db, 2.6)
	roll_player.pitch_scale = clampf(0.86 + speed_sum * 0.022, 0.86, 1.16)


func begin_replay_mix() -> void:
	replay_mix_active = true
	roll_player.volume_db = -60.0
	if bus_index >= 0:
		AudioServer.set_bus_effect_enabled(bus_index, 1, true)
	if _audible():
		replay_player.play()


func end_replay_mix() -> void:
	replay_mix_active = false
	if replay_player != null:
		replay_player.stop()
	if bus_index >= 0:
		AudioServer.set_bus_effect_enabled(bus_index, 1, false)


# ------------------------------------------------------------------ levels ---
func impact_volume_db(intensity: float, cushion: bool) -> float:
	var reference := 7.0 if cushion else 5.5
	var level := linear_to_db(pow(clampf(intensity / reference, 0.004, 1.0), 0.9))
	return clampf(level + (-5.0 if cushion else 0.0), -34.0, 0.0)


## Nearly constant on purpose: the layers carry the brightness.
func impact_pitch(intensity: float, cushion: bool) -> float:
	var base := 0.95 if cushion else 0.985
	return base + clampf(intensity / 8.0, 0.0, 1.0) * 0.035


func roll_level(combined_speed: float) -> float:
	return clampf(pow(clampf(combined_speed / 12.0, 0.0, 1.0), 0.72) * 0.26, 0.001, 0.26)


# --------------------------------------------------------------- internals ---
func _audible() -> bool:
	return DisplayServer.get_name() != "headless"


func _play_at(family: String, at: Vector3, volume_db: float, pitch: float) -> void:
	if not _audible() or replay_mix_active or impact_players.is_empty():
		return
	var stream := _variant(family)
	if stream == null:
		return
	var player := impact_players[impact_cursor]
	impact_cursor = (impact_cursor + 1) % impact_players.size()
	player.stream = stream
	player.global_position = at
	player.volume_db = volume_db
	player.pitch_scale = pitch * randf_range(0.985, 1.015)
	player.play()


## A variant of the family, never the same one twice running.
func _variant(family: String) -> AudioStream:
	var list: Array = _streams.get(family, [])
	if list.is_empty():
		return null
	var pick := randi() % list.size()
	if list.size() > 1 and pick == int(_last.get(family, -1)):
		pick = (pick + 1) % list.size()
	_last[family] = pick
	return list[pick]


func _load_family(family: String, count: int) -> void:
	var list: Array = []
	for index in count:
		var stream := _one("%s_%d" % [family, index + 1])
		if stream != null:
			list.append(stream)
	_streams[family] = list


func _one(file: String) -> AudioStream:
	var path := DIR + file + ".wav"
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	push_warning("Missing sound: " + path)
	return null


func _looped(file: String) -> AudioStream:
	var stream := _one(file) as AudioStreamWAV
	if stream != null:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(round(stream.get_length() * stream.mix_rate))
	return stream


func _flat_player(node_name: String, stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.stream = stream
	player.bus = BUS_NAME
	player.volume_db = volume_db
	add_child(player)
	return player


func _ensure_audio_bus() -> void:
	bus_index = AudioServer.get_bus_index(BUS_NAME)
	if bus_index < 0:
		AudioServer.add_bus()
		bus_index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_index, BUS_NAME)
	if AudioServer.get_bus_effect_count(bus_index) < 1:
		var reverb := AudioEffectReverb.new()
		reverb.room_size = 0.55
		reverb.damping = 0.6
		reverb.wet = 0.06
		reverb.dry = 1.0
		AudioServer.add_bus_effect(bus_index, reverb, 0)
	if AudioServer.get_bus_effect_count(bus_index) < 2:
		var low_pass := AudioEffectLowPassFilter.new()
		low_pass.cutoff_hz = 900.0
		low_pass.resonance = 0.22
		AudioServer.add_bus_effect(bus_index, low_pass, 1)
	AudioServer.set_bus_effect_enabled(bus_index, 1, false)
