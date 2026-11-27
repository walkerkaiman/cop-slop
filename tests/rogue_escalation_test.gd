extends SceneTree
## CONTRACT TEST (Slice 5 — cop escalation): director count math.
## Run: tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##        --script res://tests/rogue_escalation_test.gd
## Expect: "ROGUE_ESC_TEST PASS" + exit 0.

const PD := preload("res://scripts/police_director.gd")

var _fails := 0

func _init() -> void:
	# static pure seam: scale_counts(base, power_index, cap) -> int
	# formula (gate-2/3): ceil(base * (1 + 0.15 * power_index)), clamped to cap
	_chk(PD.scale_counts(2, 0.0, 9) == 2, "power 0 -> base counts untouched")
	_chk(PD.scale_counts(2, 3.0, 9) == 3, "2 -> 3 at power_index 3.0")
	_chk(PD.scale_counts(4, 3.0, 9) == 6, "4 -> ceil(5.8)=6 at power_index 3.0")
	_chk(PD.scale_counts(9, 3.0, 9) == 9, "clamp: never exceeds cap")
	_chk(PD.scale_counts(5, 10.0, 9) == 9, "huge power still clamps to cap")
	print("ROGUE_ESC_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1
