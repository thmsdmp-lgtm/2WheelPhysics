# script responsible for motorcycle sounds
extends Node3D

# -- SETTINGS / TUNE -- #
@export_category("SETTINGS / TUNE")

@export_group("LOWPASS FILTER")
@export var min_cutout:float = 4000.0
@export var max_cutout:float = 10000.0

@export_group("VOLUME & PITCH")
## the volume curve of the sound. X for the RPM ratio, and Y for VOLUME
@export var idle_volume_curve:Curve
## the pitch curve of the sound. X for the RPM ratio, and Y for PITCH SCALE
@export var idle_pitch_curve:Curve

## the volume curve of the sound. X for the RPM ratio, and Y for VOLUME
@export var mid_volume_curve:Curve
## the pitch curve of the sound. X for the RPM ratio, and Y for PITCH SCALE
@export var mid_pitch_curve:Curve

## the volume curve of the sound. X for the RPM ratio, and Y for VOLUME
@export var high_volume_curve:Curve
## the pitch curve of the sound. X for the RPM ratio, and Y for PITCH SCALE
@export var high_pitch_curve:Curve

## the volume curve of the sound. X for the RPM ratio, and Y for VOLUME
@export var redline_volume_curve:Curve
## the pitch curve of the sound. X for the RPM ratio, and Y for PITCH SCALE
@export var redline_pitch_curve:Curve

@export_group("GEAR SHIFT")
## how long the smoothing lasts after a gear change (seconds)
@export var shift_duration:float = 0.5
## how slowly the sound follows the RPM right after a shift. Lower = slower, smoother glide
@export var shift_smoothing:float = 4.0
## how quickly the sound follows the RPM outside of shifts. High = practically instant
@export var normal_follow_rate:float = 100.0

# -- REQUIRED -- #
var sounds:Dictionary = {}
var drivetrain:Node3D

# -- RUNTIME VARIABLES -- #
var bus_index:int
var lowpass_filt:AudioEffectLowPassFilter
var bus_name:String = "Motorcycle Engine"

var last_gear:int = 0
var shift_t:float = 999.0 # time since the last shift
var smoothed_ratio:float = 0.0

# init
func _ready() -> void:
	
	# handle audio bus and effects
	bus_index = AudioServer.bus_count
	AudioServer.add_bus(bus_index)
	AudioServer.set_bus_name(bus_index, bus_name)
	
	lowpass_filt = AudioEffectLowPassFilter.new()
	lowpass_filt.cutoff_hz = min_cutout
	AudioServer.add_bus_effect(bus_index, lowpass_filt)
	
	# get sounds
	for s in get_children():
		if s is AudioStreamPlayer3D:
			sounds.set(s.name, s)
			s.volume_db = -80.0
			s.bus = bus_name
			s.play()
	
	# get drivetrain component
	while not drivetrain:
		drivetrain = get_parent().get_node_or_null("drivetrain")
		if not drivetrain:
			await get_tree().process_frame
	
	last_gear = drivetrain.current_gear
	smoothed_ratio = drivetrain.rpm_ratio

# loop
func _physics_process(delta):
	if not drivetrain:
		return
	
	var ratio:float = drivetrain.rpm_ratio
	if is_nan(ratio) or is_inf(ratio):
		return
	
	# detect gear change
	var gear:int = drivetrain.current_gear
	if gear != last_gear:
		last_gear = gear
		shift_t = 0.0
	shift_t += delta
	
		# smooth the rpm ratio only while shifting, otherwise use the raw value (same as the original)
	if shift_t < shift_duration:
		var blend:float = smoothstep(0.0, 1.0, shift_t / shift_duration)
		var follow_rate:float = lerpf(shift_smoothing, normal_follow_rate, blend)
		smoothed_ratio = lerpf(smoothed_ratio, ratio, 1.0 - exp(-follow_rate * delta))
	else:
		smoothed_ratio = ratio
	
	# filter
	lowpass_filt.cutoff_hz = lerpf(
		lowpass_filt.cutoff_hz,
		min_cutout + ((max_cutout - min_cutout) * drivetrain.throttle),
		clampf(10.0 * delta, 0.0, 1.0)
	)
	
	# set pitch and volume
	for key in sounds:
		var s := sounds[key] as AudioStreamPlayer3D
		var vol_curve := get(str(key, "_volume_curve")) as Curve
		var pit_curve := get(str(key, "_pitch_curve")) as Curve
	
		if vol_curve:
			s.volume_db = linear_to_db(clampf(vol_curve.sample(smoothed_ratio), 0.1, 1.5))
		if pit_curve:
			s.pitch_scale = 1.0 + clampf(pit_curve.sample(smoothed_ratio), 0.1, 1.5)
