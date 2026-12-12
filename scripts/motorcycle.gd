
extends VehicleBody3D

@export var max_speed: float = 150
@export var max_engine_force: float = 1000.0
@export var max_brake_force: float = 200.0
@export var sounds: Node3D

@export_group("WHEELS")
@export var f_wheel: VehicleWheel3D
@export var r_wheel: VehicleWheel3D

@export_group("TRANSMISSION")
@export var gear_ratios: Array[float] = [5, 4, 3.5, 3.3, 3.2, 3.1]
@export var final_drive: float = 5
@export var idle_rpm: float = 1000.0
@export var max_rpm: float = 9000.0
@export var shift_up_rpm: float = 7000.0
@export var shift_down_rpm: float = 2000.0
@export var shift_delay: float = 0.5

var current_gear: int = 0
var engine_rpm: float = 1000.0
var shift_timer: float = 0.0
var rpm_print_timer: float = 0.0

@export_group("TURNING")
@export var steer_rig: Node3D
@export var max_turn: float = 70.0
@export var min_turn: float = 8.0
@export var turn_full_speed: float = 20.0
@export var steer_response: float = 5.0
@export var steer_return_low_speed: float = 0.4
@export var steer_return_high_speed: float = 5.0
@export var input_steer_speed: float = 15.0
@export var steer_blend_range: float = 10.0

@export_group("LEAN")
@export var max_lean: float = 45.0
@export var lean_full_speed: float = 20.0
@export var lean_response: float = 10.0
@export var lean_direction: float = -1.0
@export var wheelie_lean_amount: float = 0.5

@export_group("BALANCE")
@export var balance_stiffness: float = 40.0
@export var balance_damping: float = 5.0
@export var max_balance_torque: float = 4000.0

@export_group("HIGH SPEED DAMPING")
@export var damping_full_speed: float = 20.0
@export var lean_damp_mult: float = 5.0
@export var yaw_damp: float = 5.0

@export_group("WHEELIE")
@export var wheelie_angle: float = 30.0
@export var wheelie_stiffness: float = 200.0
@export var wheelie_damping: float = 6.0
@export var max_wheelie_torque: float = 7000.0
@export var landing_damping: float = 1.0

@export_group("AUDIO")
@export var crossfade_time: float = 1.0
@export_range(0.0, 1.0) var low_until: float = 0.5
@export_range(0.0, 1.0) var mid_until: float = 0.8

var speed_kmh: float = 0.0
var steer_input: float = 0.0
var current_lean: float = 0.0

var steer_rig_init_basis: Basis
var audio: Dictionary = {}
var current_audio: AudioStreamPlayer3D
var fade_levels: Dictionary = {}


func _ready() -> void:

	# Find audio streamers
	if sounds:
		for streamer in sounds.get_children():
			if streamer is AudioStreamPlayer3D:
				audio.set(streamer.name, streamer)

	# Setup steering rig
	if steer_rig:
		steer_rig_init_basis = steer_rig.basis.orthonormalized()


# ============================================================
# MAIN PHYSICS
# ============================================================

func _physics_process(delta: float) -> void:

	if not f_wheel or not r_wheel:
		return

	var all_grounded := f_wheel.is_in_contact() and r_wheel.is_in_contact()
	var wheelie_held := Input.is_action_pressed("t")

	var speed := linear_velocity.length()
	speed_kmh = speed * 3.6

	var forward_speed := linear_velocity.dot(_forward())

	# TRANSMISSION
	_update_transmission(delta, forward_speed)

	# ENGINE
	_update_engine(delta)

	# BRAKES
	f_wheel.brake = max_brake_force if Input.is_action_pressed("s") else 0.0

	# WHEELIE
	_wheelie(wheelie_held)

	# HANDLING
	_handle_steering(delta)
	_handle_leaning(delta, forward_speed)
	_handle_steering_angle(speed)

	# DAMPING
	_handle_damping(speed, all_grounded)

	# AUDIO
	_update_sound(delta)

	# BALANCE
	if all_grounded and not wheelie_held:
		_balance()


# ============================================================
# ENGINE
# ============================================================

func _update_engine(_delta: float) -> void:

	if gear_ratios.is_empty():
		engine_force = 0.0
		return

	var gear_ratio := gear_ratios[current_gear]

	engine_force = max_engine_force * (gear_ratio / gear_ratios[0]) if Input.is_action_pressed("w") else 0.0


# ============================================================
# TRANSMISSION
# ============================================================

func _update_transmission(delta: float, forward_speed: float) -> void:

	if gear_ratios.is_empty():
		return

	var wheel_circumference := 2.0 * PI * r_wheel.wheel_radius

	var wheel_rpm := 0.0

	if wheel_circumference > 0.0:
		wheel_rpm = absf(forward_speed) / wheel_circumference * 60.0

	engine_rpm = wheel_rpm * gear_ratios[current_gear] * final_drive
	engine_rpm = clampf(engine_rpm, idle_rpm, max_rpm)

	# Shift cooldown
	shift_timer = maxf(shift_timer - delta, 0.0)

	if shift_timer <= 0.0:

		# Upshift
		if engine_rpm >= shift_up_rpm:
			if current_gear < gear_ratios.size() - 1:
				current_gear += 1
				shift_timer = shift_delay

		# Downshift
		elif engine_rpm <= shift_down_rpm:
			if current_gear > 0:
				current_gear -= 1
				shift_timer = shift_delay

	# Recalculate RPM after shifting
	engine_rpm = wheel_rpm * gear_ratios[current_gear] * final_drive
	engine_rpm = clampf(engine_rpm, idle_rpm, max_rpm)


# ============================================================
# STEERING INPUT
# ============================================================

func _handle_steering(delta: float) -> void:

	var input_axis := Input.get_axis("d", "a")
	var steer_target := input_axis

	var turn_t := clampf(
		speed_kmh / 3.6 / turn_full_speed,
		0.0,
		1.0
	)

	var steer_rate := steer_response

	if is_zero_approx(input_axis):
		steer_rate = lerpf(
			steer_return_low_speed,
			steer_return_high_speed,
			turn_t
		)

	steer_input = move_toward(
		steer_input,
		steer_target,
		steer_rate * delta
	)


# ============================================================
# LEANING
# ============================================================

func _handle_leaning(delta: float, forward_speed: float) -> void:

	var lean_t := clampf(
		absf(forward_speed) / lean_full_speed,
		0.0,
		1.0
	)

	var target_lean := (
		-steer_input
		* lean_t
		* deg_to_rad(max_lean)
		* signf(forward_speed)
		* lean_direction
	)

	if r_wheel.is_in_contact():
		current_lean = lerpf(
			current_lean,
			target_lean,
			1.0 - exp(-lean_response * delta)
		)

	current_lean = clampf(
		current_lean,
		-deg_to_rad(max_lean),
		deg_to_rad(max_lean)
	)


# ============================================================
# STEERING ANGLE
# ============================================================

func _handle_steering_angle(speed: float) -> void:

	var turn_t := clampf(
		speed / turn_full_speed,
		0.0,
		1.0
	)

	var lean_ratio := current_lean / deg_to_rad(max_lean)

	var turn_angle := lerpf(max_turn, min_turn, turn_t)

	# Blend input steering into lean steering based on speed
	var steer_blend := clampf(
		(speed_kmh - input_steer_speed) / maxf(steer_blend_range, 0.001),
		0.0,
		1.0
	)

	var steering_amount := lerpf(
		steer_input,
		lean_ratio,
		steer_blend
	)

	steering = deg_to_rad(turn_angle * steering_amount)

	if steer_rig:
		steer_rig.basis = steer_rig_init_basis * Basis(
			Quaternion(Vector3.UP, steering)
		)


# ============================================================
# HIGH SPEED DAMPING
# ============================================================

func _handle_damping(speed: float, all_grounded: bool) -> void:

	var damp_t := clampf(
		speed / damping_full_speed,
		0.0,
		1.0
	)

	if all_grounded:
		apply_torque(
			Vector3.UP
			* -angular_velocity.y
			* mass
			* yaw_damp
			* damp_t
		)


# ============================================================
# AUDIO
# ============================================================

func _update_sound(delta: float) -> void:

	if audio.is_empty():
		return

	var rpm_ratio := engine_rpm / shift_up_rpm
	var target_audio: String

	if speed_kmh < 10.0:
		target_audio = "idle"
	elif rpm_ratio < low_until:
		target_audio = "low"
	elif rpm_ratio < mid_until:
		target_audio = "mid"
	else:
		target_audio = "high"

	var next_audio: AudioStreamPlayer3D = audio.get(target_audio)

	if next_audio:
		current_audio = next_audio

	var pitch_ratio := clampf(engine_rpm / shift_up_rpm, 0.0, 1.0)
	var target_pitch := lerpf(0.5, 1.0, pitch_ratio)

	for player: AudioStreamPlayer3D in audio.values():

		var is_current := player == current_audio
		var level: float = fade_levels.get(player, 0.0)

		if is_current and not player.playing:
			player.volume_db = -80.0
			player.pitch_scale = target_pitch
			player.play()

		level = move_toward(
			level,
			1.0 if is_current else 0.0,
			delta / maxf(crossfade_time, 0.001)
		)

		fade_levels[player] = level

		if level > 0.0:
			var gain := sin(level * PI * 0.5)

			player.volume_db = linear_to_db(maxf(gain, 0.0001))
			player.pitch_scale = lerpf(player.pitch_scale, target_pitch, 0.1)

		elif player.playing:
			player.stop()


# ============================================================
# WHEELIE
# ============================================================

func _wheelie(held: bool) -> void:

	var fwd := _forward()
	var axis := fwd.cross(global_basis.y).normalized()

	var pitch := asin(clampf(fwd.y, -1.0, 1.0))
	var pitch_rate := angular_velocity.dot(axis)

	var accel := 0.0

	if held and r_wheel.is_in_contact():

		accel = (
			(deg_to_rad(wheelie_angle) - pitch) * wheelie_stiffness
			- pitch_rate * wheelie_damping
		)

	elif pitch > deg_to_rad(3.0) and r_wheel.is_in_contact() and not f_wheel.is_in_contact():

		accel = -minf(pitch_rate, 0.0) * landing_damping

	if accel == 0.0:
		return

	var state := PhysicsServer3D.body_get_direct_state(get_rid())

	var inv_i := axis.dot(state.inverse_inertia_tensor * axis)
	var pitch_inertia := 1.0 / maxf(inv_i, 0.0001)

	var t := clampf(
		accel * pitch_inertia,
		-max_wheelie_torque,
		max_wheelie_torque
	)

	apply_torque(axis * t)


# ============================================================
# BALANCE
# ============================================================

func _balance() -> void:

	var fwd := global_basis.z
	var up := global_basis.y

	var flat_up := Vector3.UP - fwd * Vector3.UP.dot(fwd)

	if flat_up.length_squared() < 0.0001:
		return

	flat_up = flat_up.normalized()

	var target_up := flat_up.rotated(fwd, current_lean)

	var roll_error := up.signed_angle_to(target_up, fwd)
	var roll_rate := angular_velocity.dot(fwd)

	var damp_t := clampf(
		linear_velocity.length() / damping_full_speed,
		0.0,
		1.0
	)

	var damping := balance_damping * lerpf(
		1.0,
		lean_damp_mult,
		damp_t
	)

	var t := (
		roll_error * balance_stiffness
		- roll_rate * damping
	) * mass

	t = clampf(
		t,
		-max_balance_torque,
		max_balance_torque
	)

	apply_torque(fwd * t)


# ============================================================
# UTILITIES
# ============================================================

func _forward() -> Vector3:

	var local_fwd := f_wheel.position - r_wheel.position
	local_fwd.y = 0.0

	if local_fwd.length_squared() < 0.0001:
		return -global_basis.z

	return global_basis.orthonormalized() * local_fwd.normalized()
