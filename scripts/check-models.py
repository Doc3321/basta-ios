#!/usr/bin/env python3
"""Checks EponaKit's hand-written Codable models against the API contract.

Every Swift type annotated `/// spec: <Schema>` is compared with
`packages/api-client/openapi.json`:

- each CodingKeys raw value is a property of the schema;
- a non-optional Swift property is required and non-nullable in the schema;
- request models (`...In`) carry every required property;
- Swift types match the schema types (Int/Double/Bool/String/UUID/Date/LocalDate, arrays,
  `$ref` to another spec-annotated type, enums as String or a String-backed Swift enum);
- every spec type is listed in `SpecConformanceTests.swift`, so the Swift test covers it too.

It also (re)writes the decode fixtures used by that test (`--fixtures`), a "full" and a
"minimal" (required properties only, nulls where allowed) JSON instance per schema.

Run from anywhere: `python3 apps/ios/scripts/check-models.py [--fixtures]`. Pure standard library,
so it runs on Linux CI and on a Mac without Xcode.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = ROOT / "packages/api-client/openapi.json"
KIT = ROOT / "apps/ios/EponaKit"
MODELS = KIT / "Sources/EponaKit/Models"
TEST = KIT / "Tests/EponaKitTests/SpecConformanceTests.swift"
FIXTURES = KIT / "Tests/EponaKitTests/Fixtures"

SPEC_RE = re.compile(r"^/// spec: (\S+)\s*\n\s*public struct (\w+)", re.M)
PROP_RE = re.compile(r"^\s*public (?:let|var) (\w+): ([^=\n{]+?)\s*(?:=.*)?$", re.M)
CASE_RE = re.compile(r"^\s*case (.+)$", re.M)
ENUM_RE = re.compile(r"public enum (\w+): String\b")

# The contract another builder is adding to the API in parallel (now: the team invite link and
# the product patch).
# Until `pnpm gen:api` brings them into openapi.json these schemas and keys are skipped (no
# fixtures). Once a schema or key is in the spec it is checked like any other, so delete its
# entry here then, and from `pendingSchemas` / `pendingKeys` in SpecConformanceTests.swift.
PENDING_SCHEMAS: set[str] = set()
PENDING_KEYS: dict[str, set[str]] = {}


def load_swift() -> tuple[dict[str, dict], set[str]]:
    types: dict[str, dict] = {}
    enums: set[str] = set()
    for f in sorted(MODELS.glob("*.swift")):
        text = f.read_text(encoding="utf-8")
        enums.update(ENUM_RE.findall(text))
        for m in SPEC_RE.finditer(text):
            schema, name = m.group(1), m.group(2)
            # The struct body: up to the matching closing brace at column 0.
            start = m.end()
            end = text.find("\n}\n", start)
            body = text[start:end]
            keys_at = body.find("enum CodingKeys")
            if keys_at < 0:
                raise SystemExit(f"{name}: no CodingKeys")
            head, keys_block = body[:keys_at], body[keys_at:]
            # Stored properties only: drop computed ones (`{ ... }`) and methods.
            props: dict[str, str] = {}
            for line in head.splitlines():
                pm = PROP_RE.match(line)
                if pm and "{" not in line:
                    props[pm.group(1)] = pm.group(2).strip()
            keys: dict[str, str] = {}
            for cm in CASE_RE.finditer(keys_block):
                for part in cm.group(1).split(","):
                    part = part.strip()
                    if not part:
                        continue
                    if "=" in part:
                        swift, raw = (s.strip() for s in part.split("=", 1))
                        keys[swift] = raw.strip('"')
                    else:
                        keys[part] = part
            # Inline CodingKeys (`enum CodingKeys: ... { case a, b }`).
            inline = re.search(r"enum CodingKeys[^{]*\{([^}]*)\}", keys_block)
            if inline and "case" in inline.group(1) and not keys:
                for part in inline.group(1).replace("case", "").split(","):
                    part = part.strip()
                    if part:
                        keys[part] = part
            types[name] = {"schema": schema, "props": props, "keys": keys, "file": f.name}
    return types, enums


def resolve(spec: dict, node: dict) -> dict:
    if "$ref" in node:
        return spec["components"]["schemas"][node["$ref"].split("/")[-1]]
    return node


def nullable(node: dict) -> bool:
    return any(a.get("type") == "null" for a in node.get("anyOf", []))


def non_null(node: dict) -> dict:
    if "anyOf" in node:
        rest = [a for a in node["anyOf"] if a.get("type") != "null"]
        return rest[0] if len(rest) == 1 else {"anyOf": rest}
    return node


def type_ok(swift: str, node: dict, by_schema: dict[str, str], enums: set[str]) -> bool:
    swift = swift.strip()
    if swift.endswith("?"):
        swift = swift[:-1]
    node = non_null(node)
    if "$ref" in node:
        target = node["$ref"].split("/")[-1]
        return by_schema.get(target) == swift or swift in enums
    if "const" in node and isinstance(node["const"], bool):
        return swift == "Bool"
    if "enum" in node or "const" in node:
        return swift == "String" or swift in enums
    t = node.get("type")
    fmt = node.get("format")
    if t == "array":
        m = re.fullmatch(r"\[(.+)\]", swift)
        return bool(m) and type_ok(m.group(1), node.get("items", {}), by_schema, enums)
    if t == "object":
        ap = node.get("additionalProperties")
        if isinstance(ap, dict) and ap.get("type") == "string":
            return swift == "[String: String]"
        if isinstance(ap, dict) and ap.get("type") == "integer":
            return swift == "[String: Int]"
        return swift in ("[String: JSONValue]", "JSONValue")
    if t == "string":
        if fmt == "uuid":
            return swift == "UUID"
        if fmt == "date-time":
            return swift == "Date"
        if fmt == "date":
            return swift == "LocalDate"
        return swift == "String"
    if t == "integer":
        return swift == "Int"
    if t == "number":
        return swift == "Double"
    if t == "boolean":
        return swift == "Bool"
    if t is None and not node:
        return swift in ("JSONValue", "[String: JSONValue]")
    return False


def sample(spec: dict, node: dict, minimal: bool, depth: int = 0) -> object:
    if "$ref" in node:
        return instance(spec, node["$ref"].split("/")[-1], minimal, depth + 1)
    if "anyOf" in node:
        if minimal and nullable(node):
            return None
        return sample(spec, non_null(node), minimal, depth)
    if "enum" in node:
        return node["enum"][0]
    if "const" in node:
        return node["const"]
    t, fmt = node.get("type"), node.get("format")
    if t == "array":
        return [] if minimal else [sample(spec, node.get("items", {}), minimal, depth)]
    if t == "object":
        ap = node.get("additionalProperties")
        if isinstance(ap, dict) and ap.get("type") == "string":
            return {} if minimal else {"key": "value"}
        if isinstance(ap, dict) and ap.get("type") == "integer":
            return {} if minimal else {"cash": 1}
        return {} if minimal else {"key": 1}
    if t == "string":
        return {
            "uuid": "6f1d1c1e-0000-4000-8000-000000000001",
            "date-time": "2026-10-04T06:30:00.123456Z",
            "date": "2026-10-04",
            "email": "owner@example.com",
        }.get(fmt, "text")
    if t == "integer":
        return 1
    if t == "number":
        return 1.5
    if t == "boolean":
        return True
    return None


def instance(spec: dict, schema: str, minimal: bool, depth: int = 0) -> dict:
    node = spec["components"]["schemas"][schema]
    req = set(node.get("required", []))
    out = {}
    for k, v in node.get("properties", {}).items():
        # Recursive schemas (a branch close lists its station closes): stop at depth 3.
        if (minimal or depth > 3) and k not in req:
            continue
        out[k] = sample(spec, v, minimal, depth)
    return out


def main() -> int:
    spec = json.loads(SPEC.read_text(encoding="utf-8"))
    schemas = spec["components"]["schemas"]
    types, enums = load_swift()
    by_schema = {t["schema"]: name for name, t in types.items()}
    errors: list[str] = []
    test_text = TEST.read_text(encoding="utf-8") if TEST.exists() else ""
    pending: list[str] = []

    for name, t in sorted(types.items()):
        schema = t["schema"]
        where = f"{t['file']}: {name} (spec {schema})"
        if schema not in schemas:
            if schema in PENDING_SCHEMAS:
                pending.append(schema)
            else:
                errors.append(f"{where}: schema not in openapi.json")
            continue
        node = schemas[schema]
        props = node.get("properties", {})
        required = set(node.get("required", []))
        if set(t["keys"]) != set(t["props"]):
            errors.append(f"{where}: CodingKeys {sorted(t['keys'])} != stored properties {sorted(t['props'])}")
        for swift_name, raw in t["keys"].items():
            if raw not in props:
                if raw in PENDING_KEYS.get(schema, set()):
                    if not t["props"].get(swift_name, "").endswith("?"):
                        errors.append(f"{where}: pending key '{raw}' must be optional")
                    pending.append(f"{schema}.{raw}")
                else:
                    errors.append(f"{where}: key '{raw}' is not in the schema")
                continue
            swift_type = t["props"].get(swift_name, "")
            optional = swift_type.endswith("?")
            if not optional and (raw not in required or nullable(props[raw])):
                errors.append(f"{where}: '{raw}' may be absent or null in the spec; make it optional")
            if not type_ok(swift_type, props[raw], by_schema, enums):
                errors.append(f"{where}: '{raw}' is {swift_type}, spec says {json.dumps(non_null(props[raw]))[:120]}")
        if name.endswith("In") or schema.endswith("In"):
            missing = required - set(t["keys"].values())
            if missing:
                errors.append(f"{where}: request model lacks required {sorted(missing)}")
        if f'"{schema}"' not in test_text:
            errors.append(f"{where}: not listed in SpecConformanceTests.swift")

    if "--fixtures" in sys.argv:
        FIXTURES.mkdir(parents=True, exist_ok=True)
        for old in FIXTURES.glob("*.json"):
            old.unlink()
        for name, t in types.items():
            if t["schema"] not in schemas:
                continue  # pending: no fixture until the schema is in the spec
            for kind, minimal in (("full", False), ("minimal", True)):
                data = instance(spec, t["schema"], minimal)
                path = FIXTURES / f"{t['schema']}.{kind}.json"
                path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        written = sum(1 for t in types.values() if t["schema"] in schemas)
        print(f"wrote {2 * written} fixtures to {FIXTURES.relative_to(ROOT)}")

    if errors:
        print("Model/spec mismatches:")
        for e in errors:
            print("  -", e)
        return 1
    print(f"check-models: {len(types) - len(set(pending) & PENDING_SCHEMAS)} models match openapi.json")
    if pending:
        print(f"  pending (not in openapi.json yet, skipped): {', '.join(sorted(set(pending)))}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
