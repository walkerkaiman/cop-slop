# cop-slop patch: no-op stub for the DebugDraw3D addon that RVCE's debug
# visualization calls reference. The addon itself (native libs) is NOT
# vendored; if a real DebugDraw3D is ever added to the project, delete this
# file first or the class_name will collide.
class_name DebugDraw3D

static func draw_arrow_ray(_from, _dir, _length, _color = Color.WHITE, _duration = 0.1) -> void:
	pass

static func draw_box(_origin, _rotation, _size, _color = Color.WHITE, _centered = false, _duration = 0.0) -> void:
	pass

static func draw_sphere(_position, _radius, _color = Color.WHITE, _duration = 0.0) -> void:
	pass
