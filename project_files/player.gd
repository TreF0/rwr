extends CharacterBody3D
## Gracz VR:
## - chodzenie lewym joystickiem w kierunku patrzenia (tylko XZ, stała prędkość),
## - skok przyciskiem A (prawy kontroler) lub X (lewy kontroler),
## - teleport: celownik "+" na środku widoku, klik spustu = teleport tam, gdzie patrzysz.

@export var speed: float = 2.0          # m/s, stała - bez przyspieszania
@export var jump_velocity: float = 4.0  # ok. 0.8 m wysokości skoku
@export var deadzone: float = 0.2
@export var respawn_height: float = -10.0

@export_group("Teleport")
@export var teleport_max_distance: float = 15.0
@export var teleport_max_slope_deg: float = 30.0   # na jak stromą powierzchnię można się przenieść
@export var trigger_threshold: float = 0.5

const CAPSULE_HEIGHT := 1.5
const CROSSHAIR_DISTANCE := 1.5   # m przed oczami
const CROSSHAIR_SIZE := 0.08      # długość ramienia plusa (m)
const COLOR_VALID := Color(1, 1, 1)
const COLOR_INVALID := Color(1.0, 0.3, 0.3)

@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var body_collision: CollisionShape3D = $Collision

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var jump_requested := false
var spawn_transform: Transform3D

var _ax_was_pressed := false
var _trigger_was_pressed := false
var _teleport_valid := false
var _teleport_target := Vector3.ZERO
var _crosshair_material: StandardMaterial3D


func _ready() -> void:
	spawn_transform = global_transform
	_create_crosshair()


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
	_aim_teleport()

	# Klik spustu (na którymkolwiek kontrolerze) -> teleport w punkt celownika.
	var pressed := _trigger_pressed(right_controller) or _trigger_pressed(left_controller)
	if pressed and not _trigger_was_pressed and _teleport_valid:
		teleport_head_to(_teleport_target)
	_trigger_was_pressed = pressed


func _trigger_pressed(controller: XRController3D) -> bool:
	return controller.get_float("trigger") > trigger_threshold or controller.is_button_pressed("trigger_click")


func _aim_teleport() -> void:
	# Promień ze środka głowy w kierunku patrzenia (tam, gdzie jest celownik).
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * teleport_max_distance)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	_teleport_valid = false
	if not hit.is_empty() and hit.normal.dot(Vector3.UP) >= cos(deg_to_rad(teleport_max_slope_deg)):
		_teleport_valid = true
		_teleport_target = hit.position
	_crosshair_material.albedo_color = COLOR_VALID if _teleport_valid else COLOR_INVALID


## Przenosi gracza tak, żeby środek głowy (kamera) stanął dokładnie nad punktem `target`.
## Uwzględnia offset głowy względem środka XROrigin (gracz mógł odejść w pokoju).
func teleport_head_to(target: Vector3) -> void:
	var head_offset := camera.global_position - global_position
	head_offset.y = 0.0
	global_position = Vector3(target.x, target.y, target.z) - head_offset
	velocity = Vector3.ZERO
	print("Teleport -> ", target)


func _create_crosshair() -> void:
	# Plus "+" przyklejony do kamery, zawsze na środku widoku i rysowany na wierzchu.
	_crosshair_material = StandardMaterial3D.new()
	_crosshair_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_crosshair_material.no_depth_test = true
	_crosshair_material.render_priority = 10
	_crosshair_material.albedo_color = COLOR_VALID

	var crosshair := Node3D.new()
	crosshair.name = "Crosshair"
	crosshair.position = Vector3(0, 0, -CROSSHAIR_DISTANCE)
	camera.add_child(crosshair)

	var thickness := CROSSHAIR_SIZE * 0.1
	for size in [Vector3(CROSSHAIR_SIZE, thickness, thickness), Vector3(thickness, CROSSHAIR_SIZE, thickness)]:
		var bar := BoxMesh.new()
		bar.size = size
		bar.material = _crosshair_material
		var mi := MeshInstance3D.new()
		mi.mesh = bar
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crosshair.add_child(mi)
