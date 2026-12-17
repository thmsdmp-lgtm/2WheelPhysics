# script responsible for rolling of motorcycle
# specifically for balance and lean
extends Node3D

# -- SETTINGS / TUNE -- #
@export_category("SETTINGS / TUNE")

@export_group("INPUT")
## flip number to negative is input is flipped
@export var steer_direction:float = 1
## name of lean left action
@export var lean_left_action_name:String
## name of lean right action
@export var lean_right_action_name:String

@export_group("LEAN")
## max lean angle, in DEGREES
@export var max_lean:float = 30
## lean angle at standstill, in DEGREES
@export var min_lean:float = 10

## at what speed the lean angle max out, in KMH
@export var speed_max_lean:float = 20.0 

## balance and lean stiffness
@export var stiffness:float = 20.0

## balance and lean damping
@export var damping:float = 10.0

# -- REQUIRED NODES -- #
var moto:VehicleBody3D
var rw:VehicleWheel3D
var fw:VehicleWheel3D

# -- RUNTIME VARIABLES -- #
var target_lean:float = 0.0

# initialize
func _ready() -> void:
	
	# look for vehiclebody3d
	var node = get_parent()
	while node and not node is VehicleBody3D:
		node = node.get_parent()
	moto = node
	if not moto is VehicleBody3D: return
	
	# get wheels
	var w = moto.get_node_or_null("fw")
	if w: fw = w
	
	var w2 = moto.get_node_or_null("rw")
	if w2: rw = w2

# process
func _physics_process(delta):
	if not moto:
		push_error("cannot find vehicle")
		return
	if not fw or not rw:
		push_error("cannot find rear or front wheels, rename wheels to 'fw' and 'rw'")
		return
	
	lean()
	balance()

# lean
func lean():
	if Input.is_action_pressed(lean_left_action_name):
		target_lean = steer_direction * get_speed_lean_angle()
	elif Input.is_action_pressed(lean_right_action_name):
		target_lean = steer_direction * -get_speed_lean_angle()
	else:
		target_lean = 0.0

# max lean for current speed
func get_speed_lean_angle() -> float:
	var speed_kmh := moto.linear_velocity.length() * 3.6
	var t := clampf(speed_kmh / maxf(speed_max_lean, 0.001), 0.0, 1.0)
	return lerpf(min_lean, max_lean, t)

# balance motorcycle
func balance() -> void:
	
	# check if slipping
	if (rw.get_skidinfo() <= 0.5
	or fw.get_skidinfo() <= 0.5): return
	
	var forward := -global_basis.z.normalized()
	var up := global_basis.y.slide(forward).normalized()
	var target_up := Vector3.UP.slide(forward).normalized().rotated(forward, deg_to_rad(target_lean))
	
	var error = up.signed_angle_to(target_up, forward)
	var roll_speed = moto.angular_velocity.dot(forward)
	
	moto.apply_torque(forward * (error * stiffness - roll_speed * damping) * moto.mass)
