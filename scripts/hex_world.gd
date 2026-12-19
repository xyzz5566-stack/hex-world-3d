extends Node3D
## 六角 3D 地形原型
## - 用 MultiMesh 畫一整片六角柱（一個 draw call）
## - KayKit 森林素材若已放入 assets/models/kaykit_forest_nature/gltf，會自動當裝飾物種上去
## - 點格子 = 換地形；拖曳 = 旋轉視角

const MAP_RADIUS := 6          # 六角地圖半徑（環數）
const HEX_SIZE := 1.0          # 六角外接圓半徑
const HEX_HEIGHT := 0.45       # 柱高
const MODELS_DIR := "res://assets/models/kaykit_forest_nature/gltf"

enum Terrain { GRASS, FOREST, SAND, WATER, ROCK }

const TERRAIN_COLORS := {
	Terrain.GRASS: Color(0.36, 0.62, 0.30),
	Terrain.FOREST: Color(0.20, 0.45, 0.24),
	Terrain.SAND: Color(0.85, 0.76, 0.48),
	Terrain.WATER: Color(0.24, 0.50, 0.72),
	Terrain.ROCK: Color(0.48, 0.48, 0.50),
}

var _terrain := {}                     # Vector2i -> Terrain
var _multimesh: MultiMesh
var _decor_root: Node3D
var _model_scenes: Array[PackedScene] = []

var _yaw := 0.0
var _pitch := -0.62
var _cam_dist := 16.0
var _dragging := false

@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	_decor_root = Node3D.new()
	_decor_root.name = "Decorations"
	add_child(_decor_root)

	_generate_terrain()
	_build_multimesh()
	_load_kaykit_models()
	_scatter_decorations()
	_update_camera()


# ---------- 地形資料 ----------

func _generate_terrain() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 20261219
	noise.frequency = 0.10
	noise.fractal_octaves = 3

	for q in range(-MAP_RADIUS, MAP_RADIUS + 1):
		for r in range(-MAP_RADIUS, MAP_RADIUS + 1):
			if abs(q + r) > MAP_RADIUS:
				continue
			var n := noise.get_noise_2d(float(q) * 10.0, float(r) * 10.0)
			var t := Terrain.GRASS
			if n > 0.42:
				t = Terrain.FOREST
			elif n > 0.18:
				t = Terrain.GRASS
			elif n > -0.22:
				t = Terrain.SAND
			elif n > -0.45:
				t = Terrain.WATER
			else:
				t = Terrain.ROCK
			_terrain[Vector2i(q, r)] = t


## 軸座標 → 世界座標（flat-top 六角）
func hex_to_world(c: Vector2i) -> Vector3:
	var x := HEX_SIZE * 1.5 * float(c.x)
	var z := HEX_SIZE * sqrt(3.0) * (float(c.y) + float(c.x) * 0.5)
	return Vector3(x, 0.0, z)


func _build_multimesh() -> void:
	var mesh := _make_hex_prism_mesh(HEX_SIZE * 0.96, HEX_HEIGHT)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = _terrain.size()

	var i := 0
	for c: Vector2i in _terrain:
		var xform := Transform3D(Basis(), hex_to_world(c))
		_multimesh.set_instance_transform(i, xform)
		_multimesh.set_instance_color(i, TERRAIN_COLORS[_terrain[c]])
		i += 1

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Terrain"
	mmi.multimesh = _multimesh
	add_child(mmi)


## 程序化六角柱網格（不需任何外部素材）
func _make_hex_prism_mesh(radius: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var top := []
	var bottom := []
	for i in 6:
		var a := deg_to_rad(60.0 * float(i))
		var p := Vector3(cos(a) * radius, 0.0, sin(a) * radius)
		top.append(p + Vector3.UP * height)
		bottom.append(p)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95

	# 頂面（扇形三角化）
	for i in 6:
		var a: Vector3 = top[i]
		var b: Vector3 = top[(i + 1) % 6]
		_tri(st, Vector3(0, height, 0), b, a)

	# 側面
	for i in 6:
		var j := (i + 1) % 6
		_tri(st, bottom[i], bottom[j], top[j])
		_tri(st, bottom[i], top[j], top[i])

	# 底面
	for i in 6:
		var j := (i + 1) % 6
		_tri(st, Vector3(0, 0, 0), bottom[i], bottom[j])

	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	for v in [a, b, c]:
		st.set_normal(n)
		st.set_color(Color.WHITE)
		st.add_vertex(v)


# ---------- KayKit 素材 ----------

func _load_kaykit_models() -> void:
	var dir := DirAccess.open(MODELS_DIR)
	if dir == null:
		push_warning("找不到 %s，先跳過裝飾物（放入素材後重開即生效）" % MODELS_DIR)
		return

	for f in dir.get_files():
		var lower := f.to_lower()
		if not (lower.ends_with(".gltf") or lower.ends_with(".glb")):
			continue
		var path := MODELS_DIR + "/" + f
		var res := load(path)
		if res is PackedScene:
			_model_scenes.append(res)
		else:
			push_warning("載入失敗（多半是 Textures 沒放在 gltf 旁邊）：" + path)

	print("KayKit：載入 %d 個模型" % _model_scenes.size())


func _scatter_decorations() -> void:
	if _model_scenes.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = 7788

	for c: Vector2i in _terrain:
		var t: int = _terrain[c]
		# 只有森林、石地會長東西
		if t != Terrain.FOREST and t != Terrain.ROCK:
			continue
		if rng.randf() > 0.45:
			continue

		var scene: PackedScene = _model_scenes[rng.randi() % _model_scenes.size()]
		var node := scene.instantiate() as Node3D
		if node == null:
			continue

		var jitter := Vector3(rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.3, 0.3))
		node.position = hex_to_world(c) + Vector3.UP * HEX_HEIGHT + jitter
		node.rotation.y = rng.randf_range(0.0, TAU)
		var s := rng.randf_range(0.8, 1.25)
		node.scale = Vector3.ONE * s
		_decor_root.add_child(node)


# ---------- 互動 ----------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = false
			else:
				if not _dragging:
					_pick_hex(event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist = maxf(6.0, _cam_dist - 1.0)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist = minf(34.0, _cam_dist + 1.0)
			_update_camera()

	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_dragging = true
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch - event.relative.y * 0.005, -1.45, -0.08)
		_update_camera()

	elif event is InputEventScreenDrag:
		_dragging = true
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch - event.relative.y * 0.005, -1.45, -0.08)
		_update_camera()


func _pick_hex(screen_pos: Vector2) -> void:
	var from := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	var plane := Plane(Vector3.UP, 0.0)
	var hit = plane.intersects_ray(from, dir)
	if hit == null:
		return

	var world: Vector3 = hit
	# 世界座標 → 軸座標（flat-top）
	var q := world.x / (HEX_SIZE * 1.5)
	var r := world.z / (HEX_SIZE * sqrt(3.0)) - q * 0.5
	var c := _round_axial(q, r)

	if not _terrain.has(c):
		return

	var t: int = _terrain[c]
	_terrain[c] = (t + 1) % TERRAIN_COLORS.size()
	_rebuild_colors()


func _round_axial(qf: float, rf: float) -> Vector2i:
	var sf := -qf - rf
	var q := int(round(qf))
	var r := int(round(rf))
	var s := int(round(sf))
	var dq := absf(float(q) - qf)
	var dr := absf(float(r) - rf)
	var ds := absf(float(s) - sf)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(q, r)


func _rebuild_colors() -> void:
	var i := 0
	for c: Vector2i in _terrain:
		_multimesh.set_instance_color(i, TERRAIN_COLORS[_terrain[c]])
		i += 1


func _update_camera() -> void:
	var offset := Vector3(0, 0, _cam_dist)
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_camera.global_position = basis * offset + Vector3(0, 1.0, 0)
	_camera.look_at(Vector3(0, 0, 0), Vector3.UP)
