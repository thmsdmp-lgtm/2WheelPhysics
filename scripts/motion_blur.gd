extends ColorRect

@export_group("Motion Blur")
@export_range(0.0, 1.0) var shutter_fraction: float = 2
@export var max_blur_pixels: float = 100.0
@export var reference_depth: float = 15.0

@export_group("Vignette")
@export_range(0.0, 1.0) var vignette_radius: float = 0.1
@export_range(0.01, 1.0) var vignette_softness: float = .2
@export_range(0.0, 1.0) var vignette_strength: float = 1.0

@export_group("Camera")
@export var camera: Camera3D

var previous_transform: Transform3D
var initialized := false

var motion_shader := """
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

uniform vec2 direction_uv = vec2(0.0);
uniform float zoom_amount = 0.0;

uniform float vignette_radius = 0.4;
uniform float vignette_softness = 0.4;
uniform float vignette_strength = 1.0;

void fragment() {
    vec2 centered_uv = UV - vec2(0.5);

    // Correct for aspect ratio.
    centered_uv.x *= SCREEN_PIXEL_SIZE.x / SCREEN_PIXEL_SIZE.y;

    float distance_from_center = length(centered_uv);

    // Radial vignette mask.
    float vignette = smoothstep(
        vignette_radius,
        vignette_radius + vignette_softness,
        distance_from_center
    );

    vignette *= vignette_strength;

    vec2 radial_direction = UV - vec2(0.5);

    vec2 blur_direction = direction_uv
        + radial_direction * zoom_amount;

    // Apply vignette to blur intensity.
    blur_direction *= vignette;

    vec4 result = vec4(0.0);

    const int SAMPLES = 12;

    for (int i = 0; i < SAMPLES; i++) {
        float t = float(i) / float(SAMPLES - 1) - 0.5;

        vec2 sample_uv = SCREEN_UV + blur_direction * t;

        result += texture(screen_texture, sample_uv);
    }

    COLOR = result / float(SAMPLES);
}
"""

var mat: ShaderMaterial


func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var shader = Shader.new()
	shader.code = motion_shader

	mat = ShaderMaterial.new()
	mat.shader = shader

	material = mat

	if camera == null:
		camera = get_viewport().get_camera_3d()


func _process(delta: float):

	if camera == null:
		return

	var current_transform = camera.global_transform

	if not initialized:
		previous_transform = current_transform
		initialized = true
		return

	var viewport_size = get_viewport_rect().size

	# Previous camera position projected into current camera space.
	var previous_world_point = (
		previous_transform.origin
		+ previous_transform.basis * Vector3(0, 0, -reference_depth)
	)

	var local_point = (
		current_transform.affine_inverse() * previous_world_point
	)

	var screen_delta := Vector2.ZERO

	# Calculate perspective projection.
	if local_point.z < -0.001:
		var focal_length = viewport_size.y / (
			2.0 * tan(deg_to_rad(camera.fov) / 2.0)
		)

		screen_delta.x = local_point.x / -local_point.z * focal_length
		screen_delta.y = -local_point.y / -local_point.z * focal_length

	# Limit directional blur.
	screen_delta *= shutter_fraction

	if screen_delta.length() > max_blur_pixels:
		screen_delta = screen_delta.normalized() * max_blur_pixels

	# Convert pixels into UV coordinates.
	var direction_uv = screen_delta / viewport_size

	# Calculate camera translation in local coordinates.
	var local_velocity = (
		current_transform.basis.inverse()
		* (current_transform.origin - previous_transform.origin)
	)

	# Forward/backward movement produces radial zoom blur.
	var zoom_amount = (
		-local_velocity.z / reference_depth
	) * shutter_fraction

	zoom_amount = clamp(zoom_amount, -0.5, 0.5)
	
	mat.set_shader_parameter("vignette_radius", vignette_radius)
	mat.set_shader_parameter("vignette_softness", vignette_softness)
	mat.set_shader_parameter("vignette_strength", vignette_strength)
	mat.set_shader_parameter("direction_uv", direction_uv)
	mat.set_shader_parameter("zoom_amount", zoom_amount)

	previous_transform = current_transform
