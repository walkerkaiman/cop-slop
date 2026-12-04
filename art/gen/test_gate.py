"""Tests for the stage-8 quality gate (stdlib glTF checks).

Run: python3 -m pytest art/gen/test_gate.py  (from the cop-slop repo root)
"""
import json
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import gate  # noqa: E402


def make_glb(path: Path, document: dict) -> None:
    """Write a minimal but structurally valid GLB around a JSON document."""
    payload = json.dumps(document).encode("utf-8")
    payload += b" " * (-len(payload) % 4)
    body = struct.pack("<II", len(payload), 0x4E4F534A) + payload
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body)


TRI_MESH_DOC = {
    "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
    "accessors": [{"count": 3}, {"count": 3}],
}
TEXTURED_DOC = {
    "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1,
                                "material": 0}]}],
    "accessors": [{"count": 3}, {"count": 3}],
    "materials": [{"normalTexture": {"index": 0},
                   "occlusionTexture": {"index": 1},
                   "pbrMetallicRoughness": {"baseColorTexture": {"index": 2}}}],
}


def test_parses_ok_and_counts_faces(tmp_path):
    f = tmp_path / "a.glb"
    make_glb(f, TRI_MESH_DOC)
    r = gate.check_glb(f, max_faces=10)
    assert r["passed"] is True
    assert r["faces"] == 1


def test_budget_fail(tmp_path):
    f = tmp_path / "a.glb"
    doc = {"meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
           "accessors": [{"count": 6}, {"count": 6}]}   # 2 faces
    make_glb(f, doc)
    r = gate.check_glb(f, max_faces=1)
    assert r["passed"] is False
    assert any(c["name"] == "poly_count" and not c["ok"] for c in r["checks"])


def test_missing_file_fails_parses(tmp_path):
    r = gate.check_glb(tmp_path / "nope.glb", max_faces=10)
    assert r["passed"] is False
    assert r["checks"][0]["name"] == "parses"
    assert r["checks"][0]["ok"] is False


def test_garbage_fails_parses(tmp_path):
    f = tmp_path / "junk.glb"
    f.write_bytes(b"not a glb at all")
    r = gate.check_glb(f)
    assert r["passed"] is False
    assert not any(c["name"] != "parses" and c["ok"] for c in r["checks"])


def test_required_maps(tmp_path):
    f = tmp_path / "t.glb"
    make_glb(f, TEXTURED_DOC)
    r = gate.check_glb(f, max_faces=10, require_maps=("normal", "ao", "basecolor"))
    assert r["passed"] is True
    r2 = gate.check_glb(f, max_faces=10, require_maps=("emissive",))
    assert r2["passed"] is False
    assert any(c["name"] == "map:emissive" and not c["ok"] for c in r2["checks"])


def test_cli_pass_fail_exit_code(tmp_path, capsys):
    out_dir = tmp_path / "out"
    hero = out_dir / "hero"
    hero.mkdir(parents=True)
    make_glb(hero / "painted.glb", TEXTURED_DOC)
    spec = tmp_path / "assets.json"
    spec.write_text(json.dumps({
        "_defaults": {"faces": 4000, "texture": True},
        "generated": [
            {"id": "hero", "prompt": "x"},
            {"id": "absent", "prompt": "x"},
        ],
    }))
    rc = gate.main([str(out_dir), "--spec", str(spec)])
    out = capsys.readouterr().out
    assert "PASS hero" in out
    assert "FAIL absent" in out
    assert rc != 0


def test_cli_untextured_final_fails_when_texture_expected(tmp_path, capsys):
    out_dir = tmp_path / "out"
    hero = out_dir / "hero"
    hero.mkdir(parents=True)
    make_glb(hero / "lod.glb", TRI_MESH_DOC)  # no painted.glb
    spec = tmp_path / "assets.json"
    spec.write_text(json.dumps({
        "_defaults": {"faces": 4000, "texture": True},
        "generated": [{"id": "hero", "prompt": "x"}],
    }))
    rc = gate.main([str(out_dir), "--spec", str(spec)])
    out = capsys.readouterr().out
    assert "FAIL hero" in out
    assert "map:" in out
    assert rc != 0
