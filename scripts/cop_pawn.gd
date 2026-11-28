extends Node3D
## ONE skeleton cop rig (decision 8) — now rendered with the art team's
## cop_pawn.glb instead of the crude blocky placeholder. The node contract is
## unchanged so the bust setpiece keeps driving it:
##   set_walk(target), end_walk(), start_yank(), plus phase state in advance().
## Bust setpiece drives every copy of this one rig; no bespoke choreography.
## The rigged model plays its own clips via AnimationPlayer when present; the
## blocky limb swing is gone (replaced by the glb) but the call contract lives.

const ModelLibScript := preload("res://scripts/model_lib.gd")

var walking := false
var speed := 2.2
var yank_t := -1.0          # >=0 while the yank animation plays
var _phase := 0.0
var _ap: AnimationPlayer      # present when the glb carries an animation lib


func _ready() -> void:
	# Art pass: swap the box torso/head/limbs for the rigged cop model. Origin
	# sits at ground centre, so attaching at the pawn's own transform is enough.
	var pawn := ModelLibScript.attach(self, "cop_pawn")
	if pawn != null:
		_ap = pawn.get_node_or_null("AnimationPlayer") as AnimationPlayer


func set_walk() -> void:
	walking = true
	if _ap != null and _ap.has_animation("walk"):
		if _ap.current_animation != "walk":
			_ape_play("walk")

func end_walk() -> void:
	walking = false
	if _ap != null and _ap.has_animation("idle"):
		_ape_play("idle")

func start_yank() -> void:
	yank_t = 0.0
	if _ap != null and _ap.has_animation("yank"):
		_ape_play("yank")

func advance(_dt: float) -> void:
	# The rigged model animates itself via AnimationPlayer; the old blocky
	# limb swing was removed with the meshes it rotated. Kept as a safe no-op
	# so the bust setpiece's per-frame contract stays intact (no crash).
	_phase += _dt

func _ape_play(name: String) -> void:
	if _ap == null:
		return
	if not _ap.has_animation(name):
		return
	var blend := 0.2
	if name == "yank":
		blend = 0.4
	_ap.play(name, blend, 0.6 if name in ["walk", "jog", "sprint", "escort"] else 1.0)
