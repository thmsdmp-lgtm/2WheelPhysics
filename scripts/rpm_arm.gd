extends Control

var moto
var drivetrain

func _ready() -> void:
	# find vehicle
	var node = get_parent()
	while node and not node is VehicleBody3D:
		node = node.get_parent()
	moto = node
	
	if moto is VehicleBody3D:
		drivetrain = moto.get_node("components").get_node("drivetrain")

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if not moto is VehicleBody3D: return
	if not drivetrain: return
	
	rotation_degrees = lerpf(rotation_degrees,180 * drivetrain.rpm_ratio,30 * delta)
