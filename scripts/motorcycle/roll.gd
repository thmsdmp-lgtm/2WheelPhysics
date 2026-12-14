# script responsible for rolling of motorcycle
# specifically for balance and lean
extends Node3D

# parameters
var stiffness:float = 20.0
var damping:float = 4.0
var target_lean:float = 0.0

# nodes
var moto

# initialize
func _ready() -> void:
	
	# look for vehiclebody3d
	var node = get_parent()
	while node and not node is VehicleBody3D:
		node = node.get_parent()
	moto = node

# process called by motorcycle script
func process(delta):
	if not moto: return
	
	balance()

# balance motorcycle
func balance() -> void:
	var forward := -global_basis.z.normalized()
	var up := global_basis.y.slide(forward).normalized()
	var target_up := Vector3.UP.slide(forward).normalized().rotated(forward, deg_to_rad(target_lean))
	
	var error = up.signed_angle_to(target_up, forward)
	var roll_speed = moto.angular_velocity.dot(forward)
	
	moto.apply_torque(forward * (error * stiffness - roll_speed * damping) * moto.mass)
