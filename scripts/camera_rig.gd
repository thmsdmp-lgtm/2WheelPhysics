extends Node3D

@export var motorcycle: VehicleBody3D
@export var camera: Camera3D
@export var lean_follow_speed: float = 2.0   # lower = lazier lean, higher = tighter
@export_range(0.0, 1.0) var lean_amount: float = 0.7  # 1 = full lean, 0 = camera stays level

@export_group("Shake")
@export var shake_start_speed: float = 20.0   # km/h, no shake below this
@export var shake_full_speed: float = 100.0   # km/h, maximum shake from here up
@export var shake_max_offset: float = 0.1    # strength at full speed
@export var shake_min_rate: float = .5       # vibration speed at low speed
@export var shake_max_rate: float = 2.0      # vibration speed at full speed
@export var shake_smoothing: float = 100.0      # how quickly strength follows speed

# variables
var right_held:bool
var shake_noise := FastNoiseLite.new()
var shake_time: float = 0.0
var shake_intensity: float = 0.0

func _ready() -> void:
	shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	shake_noise.frequency = 1.0
	shake_noise.seed = randi()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			right_held = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
			right_held = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	if not motorcycle:
		return
	
	calculate_rotation(delta)
	calculate_position(delta)
	calculate_shake(delta)

func calculate_rotation(delta):
	var target := motorcycle.global_rotation
	var target_yaw := target.y + PI  # turn the rig around to face the bike's forward
	
	# yaw and pitch follow quickly (negated because the rig is turned 180°)
	rotation.x = lerp_angle(rotation.x, -target.x, .5)
	if not right_held:
		rotation.y = lerp_angle(rotation.y, target_yaw, .1)
	else:
		var mouse_velo = Input.get_last_mouse_velocity()
		rotation.y -= deg_to_rad(0.001 * mouse_velo.x)
	
	# roll (lean) is smoothed
	var target_roll := -target.z * lean_amount
	rotation.z = lerp_angle(rotation.z, target_roll, 1.0 - exp(-lean_follow_speed * delta))
func calculate_position(_delta):
	global_position = motorcycle.global_position

func calculate_shake(delta):
	if not camera:
		return
	
	var speed := absf(motorcycle.linear_velocity.length() * 3.6)
	var target := clampf(inverse_lerp(shake_start_speed, shake_full_speed, speed), 0.0, 1.0)
	shake_intensity = lerpf(shake_intensity, target, 1.0 - exp(-shake_smoothing * delta))
	
	shake_time += delta * lerpf(shake_min_rate, shake_max_rate, shake_intensity)
	
	# squared so it stays subtle at medium speed and ramps up near the top
	var strength := shake_max_offset * shake_intensity * shake_intensity
	camera.h_offset = shake_noise.get_noise_2d(shake_time, 0.0) * strength
	camera.v_offset = shake_noise.get_noise_2d(shake_time, 100.0) * strength
