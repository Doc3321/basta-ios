#!/usr/bin/env python3
"""Helpers for scripts/capture-store-screenshots.sh (App Store screenshots of Epona Business).

Standard library only (macOS ships python3 with Xcode's command line tools; no Pillow needed), so
it runs on a fresh Mac and is unit-tested on Linux (tests/test_store_shots.py).

Subcommands (all print plain text or JSON on stdout, errors on stderr, exit 1 on failure):

  spec                                  Apple's accepted sizes per display class, as JSON.
  plan --families 1,2                   Display classes this app needs (required/recommended).
  pick --simctl <json> --classes ...    Device type + newest iOS runtime per class.
  find-device --simctl <json> --name N  UDID of a device with exactly that name (else exit 1).
  png-info FILE                         width height color_type bit_depth
  flatten FILE                          Rewrites an RGBA PNG as RGB (App Store rejects alpha).
  check FILE --class C                  Fails unless FILE's pixels are an accepted size for C.
  manifest --run DIR [--expect C...]    Writes DIR/manifest.json and DIR/manifest.md from
                                        DIR/manifest.jsonl (one line per capture, in order).
  add --run DIR --order N --screen S --locale L --cls C --device D --file F
                                        Appends one capture to DIR/manifest.jsonl (after check).

Sizes come from Apple's "Screenshot specifications" page (checked 2026-11-14):
https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications
"iPhone: At least one screenshot for iPhone with Dynamic Island (medium display)."
"iPad (if your app supports iPadOS): At least one screenshot for iPad 13-inch display."
"Images can't include alpha channels or transparencies."
"""

from __future__ import annotations

import argparse
import json
import re
import struct
import sys
import zlib
from pathlib import Path

SPEC_URL = (
    "https://developer.apple.com/help/app-store-connect/reference/app-information/"
    "screenshot-specifications"
)
SPEC_CHECKED = "2026-11-14"

# Display classes, in capture order. `devices` are simulator device names in order of
# preference with their native portrait pixels (only used to print what to expect; the captured
# file is always checked against `accepted`, which is Apple's list).
CLASSES: dict[str, dict] = {
    "iphone63": {
        "label": 'iPhone 6.3" (Dynamic Island, medium display)',
        "family": 1,
        "required": True,
        "why": "Apple: at least one screenshot for iPhone with Dynamic Island (medium display)",
        "accepted": [(1206, 2622), (1179, 2556)],
        "devices": [
            ("iPhone 17 Pro", (1206, 2622)),
            ("iPhone 17", (1206, 2622)),
            ("iPhone 16 Pro", (1206, 2622)),
            ("iPhone 16", (1179, 2556)),
            ("iPhone 15 Pro", (1179, 2556)),
            ("iPhone 15", (1179, 2556)),
        ],
    },
    "iphone69": {
        "label": 'iPhone 6.9" (Dynamic Island, large display)',
        "family": 1,
        "required": False,
        "why": "Recommended: otherwise App Store Connect scales smaller shots up for Pro Max/Air",
        "accepted": [(1320, 2868), (1290, 2796), (1260, 2736)],
        "devices": [
            ("iPhone 17 Pro Max", (1320, 2868)),
            ("iPhone 16 Pro Max", (1320, 2868)),
            ("iPhone Air", (1260, 2736)),
            ("iPhone 16 Plus", (1290, 2796)),
            ("iPhone 15 Pro Max", (1290, 2796)),
        ],
    },
    "ipad13": {
        "label": 'iPad 13"',
        "family": 2,
        "required": True,
        "why": "Apple: required if the app runs on iPad (TARGETED_DEVICE_FAMILY includes 2)",
        "accepted": [(2064, 2752), (2048, 2732)],
        "devices": [
            ("iPad Pro 13-inch (M5)", (2064, 2752)),
            ("iPad Pro 13-inch (M4)", (2064, 2752)),
            ("iPad Air 13-inch (M3)", (2048, 2732)),
            ("iPad Air 13-inch (M2)", (2048, 2732)),
        ],
    },
}

MIN_IOS = (26, 0)  # project.yml deploymentTarget


def fail(msg: str) -> None:
    print(msg, file=sys.stderr)
    sys.exit(1)


# ---------------------------------------------------------------- planning and device choice


def plan(families: set[int], include_recommended: bool = True) -> list[str]:
    out = []
    for key, c in CLASSES.items():
        if c["family"] in families and (c["required"] or include_recommended):
            out.append(key)
    return out


def parse_families(raw: str) -> set[int]:
    vals = {int(x) for x in re.findall(r"\d+", raw)}
    if not vals:
        raise ValueError(f"no device family in {raw!r}")
    return vals


def _version(v: str) -> tuple[int, ...]:
    return tuple(int(x) for x in re.findall(r"\d+", v))


def newest_runtime(simctl: dict) -> dict | None:
    """The newest available iOS runtime at or above the deployment target."""
    best = None
    for rt in simctl.get("runtimes", []):
        if rt.get("platform", "iOS") != "iOS" and "iOS" not in rt.get("name", ""):
            continue
        if not rt.get("isAvailable", True):
            continue
        ver = _version(rt.get("version", "0"))
        if ver < MIN_IOS:
            continue
        if best is None or ver > _version(best["version"]):
            best = rt
    return best


def _supported_names(runtime: dict) -> set[str] | None:
    sup = runtime.get("supportedDeviceTypes")
    if sup is None:
        return None
    return {d.get("name") for d in sup}


def pick(simctl: dict, classes: list[str]) -> dict:
    """For each class: the first preferred device type the newest runtime supports."""
    runtime = newest_runtime(simctl)
    if runtime is None:
        raise LookupError("no-runtime")
    types = {t["name"]: t for t in simctl.get("devicetypes", [])}
    supported = _supported_names(runtime)
    out: dict = {"runtime": {"name": runtime["name"], "identifier": runtime["identifier"]}}
    for key in classes:
        chosen = None
        for name, dims in CLASSES[key]["devices"]:
            if name in types and (supported is None or name in supported):
                chosen = {
                    "class": key,
                    "label": CLASSES[key]["label"],
                    "device": name,
                    "devicetype": types[name]["identifier"],
                    "expected": f"{dims[0]}x{dims[1]}",
                    "accepted": [f"{w}x{h}" for w, h in CLASSES[key]["accepted"]],
                    "required": CLASSES[key]["required"],
                }
                break
        out[key] = chosen
    return out


def find_device(simctl: dict, name: str) -> str | None:
    for runtime, devs in simctl.get("devices", {}).items():
        if "iOS" not in runtime:
            continue
        for d in devs:
            if d.get("name") == name and d.get("isAvailable", True):
                return d["udid"]
    return None


# ---------------------------------------------------------------- PNG (stdlib only)

PNG_SIG = b"\x89PNG\r\n\x1a\n"


def _chunks(data: bytes):
    if data[:8] != PNG_SIG:
        raise ValueError("not a PNG")
    pos = 8
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        ctype = data[pos + 4 : pos + 8]
        body = data[pos + 8 : pos + 8 + length]
        yield ctype, body
        pos += 12 + length


def png_info(path: Path) -> dict:
    data = path.read_bytes()
    for ctype, body in _chunks(data):
        if ctype == b"IHDR":
            w, h, depth, color, _c, _f, interlace = struct.unpack(">IIBBBBB", body)
            return {"width": w, "height": h, "bit_depth": depth, "color_type": color,
                    "interlace": interlace, "alpha": color in (4, 6)}
    raise ValueError("PNG without IHDR")


def _unfilter(raw: bytes, width: int, height: int, bpp: int) -> bytearray:
    stride = width * bpp
    out = bytearray(stride * height)
    prev = bytearray(stride)
    pos = 0
    for y in range(height):
        ftype = raw[pos]
        line = bytearray(raw[pos + 1 : pos + 1 + stride])
        pos += 1 + stride
        if ftype == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ftype == 2:
            line = bytearray((a + b) & 0xFF for a, b in zip(line, prev, strict=True))
        elif ftype == 3:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 0xFF
        elif ftype != 0:
            raise ValueError(f"bad PNG filter {ftype}")
        out[y * stride : (y + 1) * stride] = line
        prev = line
    return out


def _chunk(ctype: bytes, body: bytes) -> bytes:
    return struct.pack(">I", len(body)) + ctype + body + struct.pack(">I", zlib.crc32(ctype + body))


def flatten(path: Path) -> dict:
    """RGBA (8-bit, non-interlaced) -> RGB over black, same pixels. Returns what it did.

    Simulator captures are opaque, so the alpha channel is all 255 and nothing visible changes;
    `translucent` counts pixels that weren't, so the caller can warn.
    """
    info = png_info(path)
    if not info["alpha"]:
        return {"changed": False, "translucent": 0}
    if info["bit_depth"] != 8 or info["color_type"] != 6 or info["interlace"]:
        raise ValueError("only 8-bit non-interlaced RGBA PNGs are flattened")
    data = path.read_bytes()
    idat = b"".join(body for ctype, body in _chunks(data) if ctype == b"IDAT")
    w, h = info["width"], info["height"]
    px = _unfilter(zlib.decompress(idat), w, h, 4)
    alpha = px[3::4]
    translucent = len(alpha) - alpha.count(255)
    rgb = bytearray(w * h * 3)
    if translucent == 0:
        rgb[0::3], rgb[1::3], rgb[2::3] = px[0::4], px[1::4], px[2::4]
    else:  # composite over black (what the display shows behind it)
        for i in range(w * h):
            a = px[i * 4 + 3]
            for k in range(3):
                rgb[i * 3 + k] = px[i * 4 + k] * a // 255
    stride = w * 3
    rows = b"".join(b"\x00" + bytes(rgb[y * stride : (y + 1) * stride]) for y in range(h))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    out = PNG_SIG + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(rows, 9)) + _chunk(b"IEND", b"")
    tmp = path.with_suffix(".tmp.png")
    tmp.write_bytes(out)
    tmp.replace(path)
    return {"changed": True, "translucent": translucent}


def check(path: Path, cls: str) -> dict:
    info = png_info(path)
    size = (info["width"], info["height"])
    accepted = CLASSES[cls]["accepted"]
    if size not in accepted:
        raise ValueError(
            f"{path.name}: {size[0]}x{size[1]} is not an accepted {CLASSES[cls]['label']} size "
            f"({', '.join(f'{w}x{h}' for w, h in accepted)})"
        )
    if info["alpha"]:
        raise ValueError(f"{path.name}: has an alpha channel (App Store Connect rejects it)")
    return info


# ---------------------------------------------------------------- manifest


def add(run: Path, entry: dict) -> None:
    info = check(Path(entry["file"]), entry["class"])
    entry = {**entry, "width": info["width"], "height": info["height"]}
    entry["file"] = str(Path(entry["file"]).resolve().relative_to(run.resolve()))
    with (run / "manifest.jsonl").open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")


def write_manifest(run: Path, expect: list[str] | None = None) -> dict:
    lines = (run / "manifest.jsonl").read_text(encoding="utf-8").splitlines()
    shots = [json.loads(x) for x in lines if x.strip()]
    shots.sort(key=lambda s: (list(CLASSES).index(s["class"]), s["locale"], s["order"]))
    doc = {"spec": SPEC_URL, "spec_checked": SPEC_CHECKED, "screenshots": shots}
    (run / "manifest.json").write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    md = [
        "# App Store screenshots",
        "",
        f"Sizes checked against Apple's specification ({SPEC_CHECKED}): {SPEC_URL}",
        "",
        "| # | Screen | Locale | Display class | Device | Pixels | File |",
        "| - | ------ | ------ | ------------- | ------ | ------ | ---- |",
    ]
    for s in shots:
        md.append(
            f"| {s['order']} | {s['screen']} | {s['locale']} | {CLASSES[s['class']]['label']} | "
            f"{s['device']} | {s['width']}x{s['height']} | [{s['file']}]({s['file']}) |"
        )
    have = {s["class"] for s in shots}
    missing = [k for k in (expect or []) if k not in have]
    (run / "manifest.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    return {"count": len(shots), "missing": missing}


# ---------------------------------------------------------------- CLI


def main(argv: list[str] | None = None) -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("spec")
    sp = sub.add_parser("plan")
    sp.add_argument("--families", required=True)
    sp.add_argument("--required-only", action="store_true")
    sp = sub.add_parser("pick")
    sp.add_argument("--simctl", required=True, type=Path)
    sp.add_argument("--classes", required=True)
    sp = sub.add_parser("find-device")
    sp.add_argument("--simctl", required=True, type=Path)
    sp.add_argument("--name", required=True)
    for name in ("png-info", "flatten"):
        sp = sub.add_parser(name)
        sp.add_argument("file", type=Path)
    sp = sub.add_parser("check")
    sp.add_argument("file", type=Path)
    sp.add_argument("--class", dest="cls", required=True, choices=list(CLASSES))
    sp = sub.add_parser("add")
    sp.add_argument("--run", required=True, type=Path)
    sp.add_argument("--order", required=True, type=int)
    sp.add_argument("--screen", required=True)
    sp.add_argument("--locale", required=True)
    sp.add_argument("--cls", required=True, choices=list(CLASSES))
    sp.add_argument("--device", required=True)
    sp.add_argument("--file", required=True)
    sp = sub.add_parser("manifest")
    sp.add_argument("--run", required=True, type=Path)
    sp.add_argument("--expect", default="", help="display classes that must be present")
    a = p.parse_args(argv)

    try:
        if a.cmd == "spec":
            print(json.dumps({k: {**c, "devices": [d for d, _ in c["devices"]]} for k, c in CLASSES.items()}, indent=2))
        elif a.cmd == "plan":
            print(" ".join(plan(parse_families(a.families), not a.required_only)))
        elif a.cmd == "pick":
            print(json.dumps(pick(json.loads(a.simctl.read_text()), a.classes.split()), indent=2))
        elif a.cmd == "find-device":
            udid = find_device(json.loads(a.simctl.read_text()), a.name)
            if not udid:
                sys.exit(1)
            print(udid)
        elif a.cmd == "png-info":
            i = png_info(a.file)
            print(i["width"], i["height"], i["color_type"], i["bit_depth"])
        elif a.cmd == "flatten":
            r = flatten(a.file)
            if r["translucent"]:
                print(f"warning: {r['translucent']} translucent pixels composited over black", file=sys.stderr)
            print("flattened" if r["changed"] else "opaque")
        elif a.cmd == "check":
            i = check(a.file, a.cls)
            print(f"{i['width']}x{i['height']} ok")
        elif a.cmd == "add":
            add(a.run, {"order": a.order, "screen": a.screen, "locale": a.locale,
                        "class": a.cls, "device": a.device, "file": a.file})
        elif a.cmd == "manifest":
            r = write_manifest(a.run, a.expect.split())
            print(f"{r['count']} screenshots")
            if r["missing"]:
                fail("missing required display classes: " + ", ".join(r["missing"]))
    except (ValueError, LookupError, OSError, KeyError) as e:
        fail(f"error: {e}")


if __name__ == "__main__":
    main()
