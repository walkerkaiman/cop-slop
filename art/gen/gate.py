#!/usr/bin/env python3
"""Stage 8 gate: PASS/FAIL per asset BEFORE any human/vision lineup judge.

Pure stdlib (same inspection as Mesh Studio's studio/quality.py, the reference
for this stage — vendored here so batch runs need no cross-repo imports): a GLB
is a 12-byte header + an 8-byte-chunked JSON document, so parsing the JSON
chunk answers the questions that matter without a geometry library.

  gate.py OUT_DIR [--spec gen/assets.json] [--only id,id] [--file NAME] [--maps a,b]

Per asset the final artifact is painted.glb when the entry expects texture
(`texture` in `_defaults`, per-entry override), else lod.glb. `--file` forces
one artifact name for every id (A/B runs gate `retopo.glb`), `--maps` then
lists the maps it must carry. Face budget = the entry's `faces`
(`_defaults.faces` fallback). Exit 0 only if every checked asset PASSes.
"""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

GLB_MAGIC = b"glTF"
GLB_HEADER = 12
CHUNK_HEADER = 8
JSON_CHUNK_TYPE = 0x4E4F534A          # "JSON"
GLTF_VERSION = 2

MAP_PROPERTIES = {
    "normal": "normalTexture",
    "ao": "occlusionTexture",
    "basecolor": "baseColorTexture",
    "emissive": "emissiveTexture",
    "metallic-roughness": "metallicRoughnessTexture",
}


def _read_document(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < GLB_HEADER + CHUNK_HEADER:
        raise ValueError("file is too short to hold a glTF header and JSON chunk")
    magic, version, total = struct.unpack_from("<4sII", data, 0)
    if magic != GLB_MAGIC:
        raise ValueError("file does not start with the glTF magic bytes")
    if version != GLTF_VERSION:
        raise ValueError(f"glTF version {version} is not supported")
    if total > len(data):
        raise ValueError("glTF header overstates the file size")
    chunk_length, chunk_type = struct.unpack_from("<II", data, GLB_HEADER)
    if chunk_type != JSON_CHUNK_TYPE:
        raise ValueError("the first GLB chunk is not the JSON description")
    if GLB_HEADER + CHUNK_HEADER + chunk_length > len(data):
        raise ValueError("the JSON chunk runs past the end of the file")
    payload = data[GLB_HEADER + CHUNK_HEADER:GLB_HEADER + CHUNK_HEADER + chunk_length]
    document = json.loads(payload.decode("utf-8").rstrip(" \t\r\n\0"))
    if not isinstance(document, dict):
        raise ValueError("the GLB JSON chunk is not an object")
    return document


def _primitives(document: dict) -> list:
    meshes = document.get("meshes")
    if not isinstance(meshes, list):
        return []
    out = []
    for mesh in meshes:
        if isinstance(mesh, dict) and isinstance(mesh.get("primitives"), list):
            out.extend(p for p in mesh["primitives"] if isinstance(p, dict))
    return out


def _accessor_count(document: dict, index) -> int | None:
    accessors = document.get("accessors")
    if not isinstance(index, int) or isinstance(index, bool):
        return None
    if not isinstance(accessors, list) or not 0 <= index < len(accessors):
        return None
    accessor = accessors[index]
    count = accessor.get("count") if isinstance(accessor, dict) else None
    return count if isinstance(count, int) and not isinstance(count, bool) else None


def _poly_count(document: dict) -> int | None:
    total, seen = 0, False
    for primitive in _primitives(document):
        attributes = primitive.get("attributes")
        if not isinstance(attributes, dict) or "POSITION" not in attributes:
            continue
        seen = True
        count = _accessor_count(document, primitive.get("indices"))
        if count is None:
            count = _accessor_count(document, attributes.get("POSITION"))
        if count is not None:
            total += count // 3
    return total if seen else None


def _has_mesh(document: dict) -> bool:
    return any("POSITION" in (p.get("attributes") or {}) for p in _primitives(document))


def _material_properties(document: dict) -> set:
    found = set()
    materials = document.get("materials")
    if not isinstance(materials, list):
        return found
    for material in materials:
        if isinstance(material, dict):
            found.update(p for p in MAP_PROPERTIES.values() if p in material)
            pbr = material.get("pbrMetallicRoughness")
            if isinstance(pbr, dict):
                found.update(p for p in ("baseColorTexture", "metallicRoughnessTexture")
                             if p in pbr)
    return found


def check_glb(path, max_faces: int | None = None, require_maps=()) -> dict:
    """Inspect a GLB and return {"passed", "checks", "faces"}. Never raises."""
    checks: list[dict] = []
    target = Path(path)
    document = None
    try:
        document = _read_document(target)
        checks.append({"name": "parses", "ok": True,
                       "detail": f"{target.name} is a readable glTF v2 binary"})
    except (OSError, ValueError, struct.error, json.JSONDecodeError,
            UnicodeDecodeError, TypeError) as exc:
        reason = type(exc).__name__ if isinstance(exc, OSError) else str(exc)
        checks.append({"name": "parses", "ok": False,
                       "detail": f"{target.name} is not a readable GLB file: {reason}"[:400]})

    faces = None
    if document is not None:
        has_mesh = _has_mesh(document)
        checks.append({"name": "has_mesh", "ok": has_mesh,
                       "detail": (f"{len(_primitives(document))} mesh primitive(s) with positions"
                                  if has_mesh else "no mesh primitive with a POSITION attribute")})
        faces = _poly_count(document)
        if faces is None:
            checks.append({"name": "poly_count", "ok": False, "detail": "no faces to count"})
        elif max_faces is not None and faces > max_faces:
            checks.append({"name": "poly_count", "ok": False,
                           "detail": f"{faces} faces exceeds the {max_faces} face budget"})
        else:
            detail = f"{faces} faces"
            if max_faces is not None:
                detail += f" within the {max_faces} face budget"
            checks.append({"name": "poly_count", "ok": True, "detail": detail})

        wanted = [str(name).lower() for name in require_maps]
        if wanted:
            present = _material_properties(document)
            for name in wanted:
                property_name = MAP_PROPERTIES.get(name)
                if property_name is None:
                    checks.append({"name": f"map:{name}", "ok": False,
                                   "detail": f"unknown map kind {name!r}"})
                    continue
                ok = property_name in present
                checks.append({"name": f"map:{name}", "ok": ok,
                               "detail": (f"{property_name} is wired into a material" if ok
                                          else f"no material carries {property_name}")})

    return {"passed": bool(document is not None) and all(c["ok"] for c in checks),
            "checks": checks,
            "faces": faces}


def main(argv: list[str]) -> int:
    args = list(argv)
    if not args:
        print((__doc__ or "").strip())
        return 2
    out_dir = Path(args[0])
    spec_path = Path(__file__).resolve().parent / "assets.json"
    only: list[str] = []
    forced_file: str | None = None
    maps: list[str] = []
    i = 1
    while i < len(args):
        a = args[i]
        if a == "--spec":
            i += 1
            spec_path = Path(args[i])
        elif a == "--only":
            i += 1
            only = [s for s in args[i].split(",") if s]
        elif a == "--file":
            i += 1
            forced_file = args[i]
        elif a == "--maps":
            i += 1
            maps = [s for s in args[i].split(",") if s]
        else:
            only.append(a)
        i += 1

    spec_doc = json.loads(spec_path.read_text())
    defaults = spec_doc.get("_defaults", {})
    entries = {a["id"]: a for a in spec_doc.get("generated", [])}
    ids = only or list(entries)

    failures = 0
    for asset in ids:
        entry = entries.get(asset, {})
        d = out_dir / asset
        if forced_file:
            final = d / forced_file
            require = tuple(maps)
        else:
            textured = entry.get("texture", defaults.get("texture", False))
            final = d / ("painted.glb" if textured else "lod.glb")
            require = ("basecolor",) if textured else ()
        budget = entry.get("faces", defaults.get("faces"))
        report = check_glb(final, max_faces=budget, require_maps=require)
        if not final.exists() and (d / "lod.glb").exists():
            # texture expected but the painted pass never landed: inspect the
            # untextured LOD so the report shows WHAT is missing, not just ENOENT
            report = check_glb(d / "lod.glb", max_faces=budget, require_maps=require)
            report["checks"].append(
                {"name": "artifact", "ok": False,
                 "detail": f"{final.name} missing; inspected lod.glb instead"})
            report["passed"] = False
        if report["passed"]:
            print(f"PASS {asset} {final.name} faces={report['faces']}")
        else:
            failures += 1
            bad = "; ".join(f"{c['name']}: {c['detail']}" for c in report["checks"] if not c["ok"])
            print(f"FAIL {asset} {final.name} -> {bad}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
