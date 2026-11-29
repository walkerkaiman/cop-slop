# vendor/rvce — RVCE Car Physics (Flos model, MIT)

Vendored subset of the Godot Asset Store addon "RVCE: Car Physics" by
Blossom Corner (Flos model + core input agent stack). We build the car
scene from these scripts in code (main.gd _spawn_car); the addon's own
.tscn scenes are not used.

Local modifications (all marked `# cop-slop patch` in-file):
- PlayerAgent: ui_accept replay-save removed; `handbrake` merged into
  BRAKE strength.
- wheel.gd: set_radius scales the wheel.glb base mesh (r=0.42) instead
  of the addon's unit cylinder; set_smoke_ratio null-safe.
- car_flos / ballistic_calculator: DebugDraw3D calls stripped (the
  addon's debug-draw dependency is not vendored); ballistic raycast /
  shapecast masks retargeted to our world layer (1).
