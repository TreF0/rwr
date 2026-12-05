extends CharacterBody3D
## Gracz VR:
## - chodzenie lewym joystickiem w kierunku patrzenia (tylko XZ, stała prędkość),
## - skok przyciskiem A (prawy kontroler) lub X (lewy kontroler),
## - teleport spustem prawego kontrolera: trzymasz = celujesz, puszczasz = teleport.

@export var speed: float = 2.0          # m/s, stała - bez przyspieszania
@export var jump_velocity: float = 4.0  # ok. 0.8 m wysokości skoku
@export var deadzone: float = 0.2
@export var respawn_height: float = -10.0

@export_group("Teleport")
@export var teleport_max_distance: float = 15.0
@export var teleport_max_slope_deg: float = 30.0   # na jak stromą powierzchnię można się przenieść
@export var trigger_threshold: float = 0.5

const CAPSULE_HEIGHT := 1.5
const COLOR_VALID := Color(0.2, 0.9, 1.0)
const COLOR_INVALID := Color(1.0, 0.25, 0.25)

@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var body_collision: CollisionShape3D = $Collision

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var jump_requested := false
var spawn_transform: Transform3D

var _ax_was_pressed := false
var _aiming := false
var _teleport_valid := false
var _teleport_target := Vector3.ZERO
var _ray_mesh: MeshInstance3D
var _ray_material: StandardMaterial3D
var _marker: MeshInstance3D


func _ready() -> void:
	spawn_transform = global_transform
	_create_teleport_visuals()


func _physics_process(delta: float) -> void:
	# Kolizja gracza zawsze pod głową (gracz może chodzić fizycznie po pokoju).
	body_collision.position = Vector3(camera.position.x, CAPSULE_HEIGHT * 0.5, camera.position.z)

	_update_jump_input()
	_update_teleport()

	# Grawitacja i skok
	if is_on_floor():
		if jump_requested:
			velocity.y = jump_velocity
			print("Skok")
	else:
		velocity.y -= gravity * delta
	jump_requested = false

	# Ruch płynny: kierunek z głowy, spłaszczony do XZ, więc patrzenie w górę/dół
	# nie zmienia wysokości. Kierunek jest normalizowany - prędkość zawsze stała.
	var input := left_controller.get_vector2("thumbstick")
	var move_dir := Vector3.ZERO
	if input.length() > deadzone:
		var cam_basis := camera.global_transform.basis
		var forward := Vector3(-cam_basis.z.x, 0.0, -cam_basis.z.z)
		if forward.length() < 0.1:
			# patrzymy prawie pionowo w dół/górę - bierzemy oś "w górę" kamery
			forward = Vector3(cam_basis.y.x, 0.0, cam_basis.y.z) * signf(-cam_basis.z.y)
		forward = forward.normalized()
		var right := Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
		move_dir = (forward * input.y + right * input.x).normalized()

	velocity.x = move_dir.x * speed
	velocity.z = move_dir.z * speed
	move_and_slide()

	# Spadnięcie z platformy -> powrót na start
	if global_position.y < respawn_height:
		global_transform = spawn_transform
		velocity = Vector3.ZERO


# --- Skok ---------------------------------------------------------------------

func _update_jump_input() -> void:
	# Stan przycisku czytany co klatkę; skok tylko w momencie wciśnięcia.
	var pressed := right_controller.is_button_pressed("ax_button") \
		or left_controller.is_button_pressed("ax_button")
	if pressed and not _ax_was_pressed:
		jump_requested = true
	_ax_was_pressed = pressed


# --- Teleport -----------------------------------------------------------------

func _update_teleport() -> void:
	var trigger_down := right_controller.get_float("trigger") > trigger_threshold \
		or right_controller.is_button_pressed("trigger_click")

	if trigger_down:
		_aiming = true
		_aim_teleport()
	elif _aiming:
		# spust puszczony -> teleport (jeśli cel jest poprawny)
		_aiming = false
		if _teleport_valid:
			teleport_head_to(_teleport_target)
		_teleport_valid = false

	_ray_mesh.visible = _aiming
	_marker.visible = _aiming and _teleport_valid


func _aim_teleport() -> void:
	# Promień wychodzi z kontrolera wzdłuż jego lokalnej osi -Z (tam, gdzie celujemy).
	var from := right_controller.global_position
	var dir := -right_controller.global_transform.basis.z.normalized()
	var to := from + dir * teleport_max_distance

	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	var length := teleport_max_distance
	_teleport_valid = false
	if not hit.is_empty():
		length = from.distance_to(hit.position)
		var max_slope_cos := cos(deg_to_rad(teleport_max_slope_deg))
		if hit.normal.dot(Vector3.UP) >= max_slope_cos:
			_teleport_valid = true
			_teleport_target = hit.position
			_marker.global_position = hit.position + Vector3.UP * 0.01

	# Promień: cienki prostopadłościan rozciągnięty od kontrolera do trafienia.
	_ray_mesh.scale = Vector3(1.0, 1.0, length)
	_ray_mesh.position = Vector3(0.0, 0.0, -length * 0.5)
	_ray_material.albedo_color = COLOR_VALID if _teleport_valid else COLOR_INVALID


## Przenosi gracza tak, żeby środek głowy (kamera) stanął dokładnie nad punktem `target`.
## Uwzględnia offset głowy względem środka XROrigin (gracz mógł odejść w pokoju).
func teleport_head_to(target: Vector3) -> void:
	var head_offset := camera.global_position - global_position
	head_offset.y = 0.0
	global_position = Vector3(target.x, target.y, target.z) - head_offset
	velocity = Vector3.ZERO
	print("Teleport -> ", target)


func _create_teleport_visuals() -> void:
	_ray_material = StandardMaterial3D.new()
	_ray_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ray_material.albedo_color = COLOR_VALID

	var ray_box := BoxMesh.new()
	ray_box.size = Vector3(0.006, 0.006, 1.0)
	ray_box.material = _ray_material
	_ray_mesh = MeshInstance3D.new()
	_ray_mesh.mesh = ray_box
	_ray_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ray_mesh.visible = false
	right_controller.add_child(_ray_mesh)

	var marker_material := StandardMaterial3D.new()
	marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_material.albedo_color = COLOR_VALID
	var ring := TorusMesh.new()
	ring.inner_radius = 0.22
	ring.outer_radius = 0.3
	ring.rings = 32
	ring.material = marker_material
	_marker = MeshInstance3D.new()
	_marker.mesh = ring
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.top_level = true   # znacznik w przestrzeni świata, nie porusza się z graczem
	_marker.visible = false
	add_child(_marker)
