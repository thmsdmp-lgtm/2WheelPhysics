# script responsible for engine simulation
extends  Node3D

# -- SETTINGS / TUNE -- #
@export_category("SETTINGS / TUNE")

@export_group("INPUT")
## throttle input action name
@export var throttle_action_name:String
## brake input action name
@export var brake_action_name:String

@export_group("POWER")
## max torque the engine can output
@export var max_torque:float = 50.0
## max torque the brakes can output
@export var brake_torque:float = 50.0
@export var torque_curve:Curve 

@export_group("TRANSMISSION")
## first value is NEUTRAL, always set to 0
@export var gear_ratios:Array = [0,3,2,1.5,1.2]
@export var final_drive:float = 10

@export var max_rpm:float = 7000
@export var idle_rpm:float = 1800

## engine braking with closed throttle
@export var rpm_decay:float = 3000
## rpm redline fluctuate multiplier
@export var rpm_fluctuate_mult:float = 300

@export_group("CLUTCH")
## auto clutch is fully engaged at this rpm when pulling away
@export var launch_rpm: float = 3500.0

@export_group("ENGINE")
## how much inertia the engine has
@export var engine_inertia: float = 0.04

# -- REQUIRED NODES -- #

## vehicle body 3d
var moto:VehicleBody3D

## front and rear wheel
var fw:VehicleWheel3D
var rw:VehicleWheel3D

# -- RUNTIME VARIABLES -- #
var throttle:float
var brake:float
var engine_rpm:float
var rpm_ratio:float
var rpm_ratio_raw:float
var rpm_fluctuate:float
var current_gear:int = 0
var engine_torque:float
var wheel_torque:float
var engine_angular_velocity: float
var clutch_value: float = 1.0 # 0 = disengaged, 1 = engaged
var max_clutch_torque: float # set from max_torque in _ready
var clutch_torque: float = 0.0
var clutch_locked: bool = false

# initialize
func _ready() -> void:
	
	# set variables
	max_clutch_torque = max_torque * 1.5 # clutch must hold more than the engine makes
	engine_rpm = idle_rpm
	engine_angular_velocity = idle_rpm * TAU / 60.0
	
	# find vehicle
	var node = get_parent()
	while node and not node is VehicleBody3D:
		node = node.get_parent()
	moto = node
	if not moto is VehicleBody3D: return
	
	# find wheels
	if not fw:
		var w = moto.get_node_or_null("fw")
		if w: fw = w
	if not rw:
		var w = moto.get_node_or_null("rw")
		if w: rw = w

# physics loop
func _physics_process(delta):
	if not moto:
		push_error("cannot find vehicle")
		return
	if not fw or not rw:
		push_error("cannot find rear or front wheels, rename wheels to 'fw' and 'fw'")
	
	# input
	if Input.is_action_just_pressed("r"):
		current_gear = mini(current_gear + 1,gear_ratios.size() - 1)
	elif Input.is_action_just_pressed("f"):
		current_gear = maxi(current_gear - 1,0)
	
	# rpm
	upd_rpm(delta)
	
	# apply calculated forces
	apply_forces()

func check_wheelspin(wheel: VehicleWheel3D):
	if not wheel.is_in_contact():
		return
	
	var wheel_radius = wheel.wheel_radius
	var wheel_angular_velocity = wheel.get_rpm() * TAU / 60.0
	
	var actual_wheel_speed = wheel_angular_velocity * wheel_radius
	var vehicle_speed = moto.linear_velocity.length()
		
	var slip_speed = actual_wheel_speed - vehicle_speed
	
	if slip_speed > 1.0:
		print("Wheelspin: ", slip_speed)

# apply the calculated forces to the wheels
func apply_forces():
	
	# brakes
	fw.brake = brake_torque * brake
	
	if current_gear == 0:
		wheel_torque = 0.0
		rw.engine_force = 0.0
		return
	
	# Torque transferred through transmission
	wheel_torque = clutch_torque * gear_ratios[current_gear] * final_drive
	
	# Convert torque to force
	rw.engine_force = wheel_torque / rw.wheel_radius

# calculate net engine torque (drive minus engine braking)
func upd_torque(throttle: float):
	var drive = max_torque * torque_curve.sample(rpm_ratio_raw) * throttle
	
	# rev limiter
	if engine_angular_velocity >= max_rpm * TAU / 60.0:
		drive = 0.0
	
	var friction = engine_inertia * (rpm_decay * TAU / 60.0) * (1.0 - throttle)
	engine_torque = drive - friction

# calculate rpm
func upd_rpm(delta):
	throttle = Input.get_action_strength(throttle_action_name)
	brake = Input.get_action_strength(brake_action_name)
	var idle_av = idle_rpm * TAU / 60.0
	var max_av = max_rpm * TAU / 60.0
	
	upd_torque(throttle)
	
	# engine speed the rear wheel is asking for
	var target_av = 0.0
	if current_gear > 0:
		target_av = absf(rw.get_rpm()) * gear_ratios[current_gear] * final_drive * TAU / 60.0
	
	# auto clutch: slips below idle so the bike can pull away without stalling
	var engagement = clampf(clutch_value, 0.0, 1.0)
	if target_av < idle_av:
		engagement *= clampf((engine_rpm - idle_rpm) / (launch_rpm - idle_rpm), 0.0, 1.0)
		clutch_locked = false
	
	var capacity = max_clutch_torque * engagement
	
	if current_gear == 0 or capacity <= 0.0:
		# free revving
		clutch_locked = false
		clutch_torque = 0.0
		engine_angular_velocity += (engine_torque / engine_inertia) * delta
	elif clutch_locked and absf(engine_torque) <= capacity:
		# locked: engine and wheel turn together
		engine_angular_velocity = target_av
		clutch_torque = engine_torque
	else:
		# slipping: clutch drags engine and wheel towards each other
		var slip = engine_angular_velocity - target_av
		clutch_torque = capacity * signf(slip)
		engine_angular_velocity += ((engine_torque - clutch_torque) / engine_inertia) * delta
		
		# speeds met during this step, so lock up
		if target_av >= idle_av and (engine_angular_velocity - target_av) * slip <= 0.0:
			engine_angular_velocity = target_av
			clutch_locked = true
	
	# Clamp actual engine speed
	engine_angular_velocity = clampf(engine_angular_velocity, idle_av, max_av)
	engine_rpm = engine_angular_velocity * 60.0 / TAU
	
	# Redline fluctuation
	rpm_fluctuate = 0.0
	
	if engine_rpm >= (max_rpm) - 1.0:
		rpm_fluctuate = sin(Time.get_ticks_msec() * 0.1) * rpm_fluctuate_mult
		engine_rpm += rpm_fluctuate

	# Update RPM ratios
	rpm_ratio = clampf(
		(engine_rpm - idle_rpm) / (max_rpm - idle_rpm),
		0.0,
		1.0
	)
	
	rpm_ratio_raw = clampf(engine_rpm / max_rpm, 0.0, 1.0)
