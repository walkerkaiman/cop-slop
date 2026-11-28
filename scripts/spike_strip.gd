extends Area3D
## Spike strip (decision 6): scripted phase event, not AI. One-shot:
## feeds a big hit into the single condition scalar (blowout) + fires the
## commentary event, then it's gone. Expire unstripped strips after a while.

const ModelLibScript := preload("res://scripts/model_lib.gd")

var player: Node
var sink: Node        # node with apply_damage(amount, source)
var tuning: Resource
var armed := true
var _life := 0.0


func _ready() -> void:
	# Art pass: the previously-invisible strip gets its procedural glb at ground
	# level, centred on the Area (the manifest note says x spans the road).
	ModelLibScript.attach(self, "spike_strip")
	body_entered.connect(_on_body)


func _physics_process(dt: float) -> void:
	_life += dt
	if _life > float(tuning.strip_lifetime):
		queue_free()


func _on_body(body: Node3D) -> void:
	if not armed or body != player:
		return
	armed = false
	print("[event] spike_hit")
	if sink != null and sink.has_method("apply_damage"):
		sink.apply_damage(float(tuning.spike_damage), "spikes")
	queue_free()
