extends CharacterBody3D
## Gracz VR: chodzenie lewym joystickiem w kierunku patrzenia (tylko XZ, stała prędkość)
## oraz skok przyciskiem A (prawy kontroler) lub X (lewy kontroler).

@export var speed: float = 2.0          # m/s, stała - bez przyspieszania
@export var jump_velocity: float = 4.0  # ok. 0.8 m wysokości skoku
@export var deadzone: float = 0.2
@export var respawn_height: float = -10.0

const CAPSULE_HEIGHT := 1.5

@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var body_collision: CollisionShape3D = $Collision

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var jump_requested := false
var spawn_transform: Transform3D


func _ready() -> void:
	spawn_transform = global_transform
	left_controller.button_pressed.connect(_on_controller_button_pressed)
	right_controller.button_pressed.connect(_on_controller_button_pressed)


func _on_controller_button_pressed(button_name: String) -> void:
	if button_name == "ax_button":
		jump_requested = true


func _physics_process(delta: float) -> void:
	# Kolizja gracza zawsze pod głową (gracz może chodzić fizycznie po pokoju).
	body_collision.position = Vector3(camera.position.x, CAPSULE_HEIGHT * 0.5, camera.position.z)

	# Grawitacja i skok
	if is_on_floor():
		if jump_requested:
			velocity.y = jump_velocity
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
