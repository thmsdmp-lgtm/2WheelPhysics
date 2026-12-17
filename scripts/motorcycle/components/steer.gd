# script for handling steering
extends Node3D

# -- SETTINGS / TUNE -- #
@export_category("SETTINGS / TUNE")

@export_group("INPUT")
## flip number to negative is input is flipped
@export var steer_direction:float = 1
## name of steer left action
@export var steer_left_action_name:String
## name of steer right action
@export var steer_right_action_name:String

@export_group("STEER")
## maximum steer angle
@export var max_steer_angle:float = 45
## minimum steer angle
@export var min_steer_angle:float = 5
## how strongly steering is pulled to the target, higher = faster
@export var steer_stiffness:float = 20
## how strongly steering motion is resisted, higher = less bounce
@export var steer_damping:float = 10
## speed (km/h) at which the steer angle is capped at min angle
@export var speed_min_angle:float = 100

# -- REQUIRED NODES -- #
var moto:VehicleBody3D
var fw:VehicleWheel3D

# -- RUNTIME VARIABLES -- #
var target_steer:float = 0.0
var current_steer:float = 0.0
var steer_velocity:float = 0.0

# initialize
func _ready() -> void:
	
	# look for vehiclebody3d
	var node = get_parent()
	while node and not node is VehicleBody3D:
		node = node.get_parent()
	moto = node
	if not moto is VehicleBody3D: return
	
	# look for front wheel
	var w = moto.get_node_or_null("fw")
	if w: fw = w

# physics process
func _physics_process(delta):
	if not moto:
		push_error("cannot find vehicle")
		return
	if not fw:
		push_error("cannot find front wheel, rename it to 'fw'")
	
	# input
	var input_dir := 0.0
	if Input.is_action_pressed(steer_right_action_name):
		input_dir = steer_direction * -1.0
	elif Input.is_action_pressed(steer_left_action_name):
		input_dir = steer_direction * 1.0
	
	target_steer = input_dir * deg_to_rad(get_speed_steer_angle())
	
	# steer
	apply_spring(delta)
	steer()

# move current steer towards target using spring and damper
func apply_spring(delta:float) -> void:
	var accel := (target_steer - current_steer) * steer_stiffness - steer_velocity * steer_damping
	steer_velocity += accel * delta
	current_steer += steer_velocity * delta

# get steer angle for current speed
func get_speed_steer_angle() -> float:
	var speed_kmh := moto.linear_velocity.length() * 3.6
	var t := clampf(speed_kmh / maxf(speed_min_angle, 0.001), 0.0, 1.0)
	return lerpf(max_steer_angle, min_steer_angle, t)

# steer
func steer():
	moto.steering = current_steer
