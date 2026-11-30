"""Tests for scripts/store_shots.py (stdlib only):

    python3 -m unittest discover -s apps/ios/scripts/tests
"""

from __future__ import annotations

import json
import random
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import store_shots as ss  # noqa: E402


def _chunk(t: bytes, b: bytes) -> bytes:
    return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)


def make_png(w: int, h: int, pixels: bytes, color: int, filters: list[int] | None = None) -> bytes:
    bpp = 4 if color == 6 else 3
    stride = w * bpp
    prev = bytes(stride)
    rows = b""
    for y in range(h):
        line = pixels[y * stride : (y + 1) * stride]
        f = (filters or [0])[y % len(filters or [0])]
        enc = bytearray(stride)
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            pred = [0, a, b, (a + b) >> 1, _paeth(a, b, c)][f]
            enc[i] = (line[i] - pred) & 0xFF
        rows += bytes([f]) + bytes(enc)
        prev = line
    ihdr = struct.pack(">IIBBBBB", w, h, 8, color, 0, 0, 0)
    return ss.PNG_SIG + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(rows)) + _chunk(b"IEND", b"")


def decode_rgb(path: Path) -> bytes:
    data = path.read_bytes()
    info = ss.png_info(path)
    idat = b"".join(b for t, b in ss._chunks(data) if t == b"IDAT")
    return bytes(ss._unfilter(zlib.decompress(idat), info["width"], info["height"], 3))


SIMCTL = {
    "runtimes": [
        {"name": "iOS 18.5", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-18-5",
         "version": "18.5", "platform": "iOS", "isAvailable": True},
        {"name": "iOS 26.0", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
         "version": "26.0", "platform": "iOS", "isAvailable": True,
         "supportedDeviceTypes": [{"name": "iPhone 17 Pro"}, {"name": "iPhone 17 Pro Max"},
                                  {"name": "iPad Pro 13-inch (M4)"}]},
        {"name": "iOS 26.1", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-1",
         "version": "26.1", "platform": "iOS", "isAvailable": True,
         "supportedDeviceTypes": [{"name": "iPhone 17"}, {"name": "iPhone 17 Pro Max"},
                                  {"name": "iPad Pro 13-inch (M5)"}, {"name": "iPad Pro 13-inch (M4)"}]},
        {"name": "watchOS 26.0", "identifier": "w", "version": "26.0", "platform": "watchOS",
         "isAvailable": True},
    ],
    "devicetypes": [
        {"name": "iPhone 17 Pro", "identifier": "t.iPhone-17-Pro"},
        {"name": "iPhone 17", "identifier": "t.iPhone-17"},
        {"name": "iPhone 17 Pro Max", "identifier": "t.iPhone-17-Pro-Max"},
        {"name": "iPad Pro 13-inch (M5)", "identifier": "t.iPad-Pro-13-M5"},
        {"name": "iPad Pro 13-inch (M4)", "identifier": "t.iPad-Pro-13-M4"},
    ],
    "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-26-1": [
            {"name": "iPhone 17 Pro", "udid": "PERSONAL", "isAvailable": True},
            {"name": "Epona Store iphone63", "udid": "OURS", "isAvailable": True},
        ],
    },
}


class PlanTests(unittest.TestCase):
    def test_iphone_and_ipad_need_63_and_13(self):
        self.assertEqual(ss.plan({1, 2}), ["iphone63", "iphone69", "ipad13"])
        self.assertEqual(ss.plan({1, 2}, include_recommended=False), ["iphone63", "ipad13"])
        self.assertEqual(ss.plan({1}), ["iphone63", "iphone69"])

    def test_families_parse_xcode_forms(self):
        self.assertEqual(ss.parse_families('"1,2"'), {1, 2})
        self.assertEqual(ss.parse_families("(1, 2)"), {1, 2})
        with self.assertRaises(ValueError):
            ss.parse_families("")

    def test_every_preferred_device_is_an_accepted_size(self):
        for key, c in ss.CLASSES.items():
            for name, dims in c["devices"]:
                self.assertIn(dims, c["accepted"], f"{key}: {name}")


class PickTests(unittest.TestCase):
    def test_newest_runtime_and_supported_devices(self):
        r = ss.pick(SIMCTL, ["iphone63", "iphone69", "ipad13"])
        self.assertEqual(r["runtime"]["name"], "iOS 26.1")
        # iPhone 17 Pro isn't supported by 26.1 in this fixture: falls through to iPhone 17.
        self.assertEqual(r["iphone63"]["device"], "iPhone 17")
        self.assertEqual(r["iphone63"]["expected"], "1206x2622")
        self.assertEqual(r["iphone69"]["device"], "iPhone 17 Pro Max")
        self.assertEqual(r["ipad13"]["device"], "iPad Pro 13-inch (M5)")
        self.assertEqual(r["ipad13"]["expected"], "2064x2752")

    def test_no_runtime_at_deployment_target(self):
        old = {**SIMCTL, "runtimes": [SIMCTL["runtimes"][0]]}
        with self.assertRaises(LookupError):
            ss.pick(old, ["iphone63"])

    def test_missing_device_type_is_none(self):
        r = ss.pick({**SIMCTL, "devicetypes": SIMCTL["devicetypes"][:2]}, ["ipad13"])
        self.assertIsNone(r["ipad13"])

    def test_find_device_by_exact_name_only(self):
        self.assertEqual(ss.find_device(SIMCTL, "Epona Store iphone63"), "OURS")
        self.assertIsNone(ss.find_device(SIMCTL, "Epona Store"))


class PngTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def test_flatten_keeps_pixels_with_every_filter(self):
        rnd = random.Random(7)  # noqa: S311 (test pixels)
        w, h = 9, 10
        rgba = bytearray()
        for _ in range(w * h):
            rgba += bytes([rnd.randrange(256), rnd.randrange(256), rnd.randrange(256), 255])
        f = self.tmp / "a.png"
        f.write_bytes(make_png(w, h, bytes(rgba), 6, filters=[0, 1, 2, 3, 4]))
        self.assertTrue(ss.png_info(f)["alpha"])
        r = ss.flatten(f)
        self.assertEqual(r, {"changed": True, "translucent": 0})
        info = ss.png_info(f)
        self.assertEqual((info["width"], info["height"], info["color_type"]), (w, h, 2))
        expect = bytes(b for i, b in enumerate(rgba) if i % 4 != 3)
        self.assertEqual(decode_rgb(f), expect)
        self.assertEqual(ss.flatten(f), {"changed": False, "translucent": 0})

    def test_flatten_counts_translucent(self):
        f = self.tmp / "t.png"
        f.write_bytes(make_png(2, 1, bytes([200, 100, 50, 0, 10, 20, 30, 255]), 6))
        self.assertEqual(ss.flatten(f)["translucent"], 1)
        self.assertEqual(decode_rgb(f), bytes([0, 0, 0, 10, 20, 30]))

    def test_check_sizes(self):
        ok = self.tmp / "ok.png"
        ok.write_bytes(make_png(1206, 2, bytes(1206 * 2 * 3), 2))
        with self.assertRaises(ValueError):  # 1206x2 isn't a phone size
            ss.check(ok, "iphone63")


class ManifestTests(unittest.TestCase):
    def test_manifest_order_and_missing(self):
        run = Path(tempfile.mkdtemp())
        (run / "iphone63" / "he").mkdir(parents=True)
        # A real-size opaque PNG (fast: one solid colour compresses to nothing).
        f = run / "iphone63" / "he" / "01-today.png"
        f.write_bytes(make_png(1206, 2622, bytes(1206 * 2622 * 3), 2))
        g = run / "iphone63" / "he" / "02-sale.png"
        g.write_bytes(f.read_bytes())
        ss.add(run, {"order": 2, "screen": "Till", "locale": "he", "class": "iphone63",
                     "device": "iPhone 17 Pro", "file": str(g)})
        ss.add(run, {"order": 1, "screen": "Today", "locale": "he", "class": "iphone63",
                     "device": "iPhone 17 Pro", "file": str(f)})
        r = ss.write_manifest(run, ["iphone63", "ipad13"])
        self.assertEqual(r, {"count": 2, "missing": ["ipad13"]})
        doc = json.loads((run / "manifest.json").read_text())
        self.assertEqual([s["order"] for s in doc["screenshots"]], [1, 2])
        self.assertEqual(doc["screenshots"][0]["file"], "iphone63/he/01-today.png")
        self.assertIn("1206x2622", (run / "manifest.md").read_text())

    def test_add_refuses_wrong_size(self):
        run = Path(tempfile.mkdtemp())
        f = run / "x.png"
        f.write_bytes(make_png(1320, 2868, bytes(1320 * 2868 * 3), 2))
        with self.assertRaises(ValueError):
            ss.add(run, {"order": 1, "screen": "x", "locale": "he", "class": "iphone63",
                         "device": "d", "file": str(f)})
        self.assertFalse((run / "manifest.jsonl").exists())


if __name__ == "__main__":
    unittest.main()
