extends Node3D
## The core the creeps go for: a glowing pillar with health.

var hp := 100
var _mat: StandardMaterial3D

func setup(_m: Node, params: Dictionary) -> void:
	hp = int(params.get("hp", 100))
	add_to_group("td_core")
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.9
	cyl.height = 2.6
	mesh.mesh = cyl
	mesh.position.y = 1.3
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.2, 0.7, 1.0)
	_mat.emission_enabled = true
	_mat.emission = Color(0.1, 0.5, 1.0)
	mesh.material_override = _mat
	add_child(mesh)

func hurt(n: int) -> void:
	hp = maxi(0, hp - n)
	if _mat: _mat.emission = Color(1.0, 0.2, 0.1).lerp(Color(0.1, 0.5, 1.0), clampf(hp / 100.0, 0.0, 1.0))
