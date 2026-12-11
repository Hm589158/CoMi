extends ModComponent
## On every shadow: who it serves and how long it has left. It fades (leaves the match) at 0, or when
## its master falls.

var master: Node3D
var left := 45.0

func _attached() -> void:
	set_process(true)

func _process(delta: float) -> void:
	left -= delta
	var gone: bool = left <= 0.0 or master == null or not is_instance_valid(master) or not master.alive
	if gone and host.alive:
		ctx.api.entity.despawn(host)
