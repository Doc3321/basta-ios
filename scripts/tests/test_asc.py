"""Tests for scripts/asc.py with a fake App Store Connect (no network, no key).

    python3 -m unittest discover -s apps/ios/scripts/tests
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asc  # noqa: E402

BUNDLE = "com.eponaapp.business"


class FakeASC:
    def __init__(self, builds: list[tuple[str, str]], states: list[str | None] | None = None):
        self.builds = builds
        self.states = list(states or [])
        self.calls: list[str] = []

    def __call__(self, path: str) -> dict:
        self.calls.append(path)
        if path.startswith("/v1/apps?"):
            return {"data": [{"id": "999", "attributes": {"bundleId": BUNDLE}},
                             {"id": "1", "attributes": {"bundleId": BUNDLE + ".staging"}}]}
        if "filter%5Bversion%5D" in path:
            st = self.states.pop(0) if self.states else None
            return {"data": [] if st is None else [{"attributes": {"version": "7", "processingState": st}}]}
        if path.startswith("/v1/builds?") and "cursor" not in path:
            half = [{"attributes": {"version": v, "processingState": s}} for v, s in self.builds[:2]]
            return {"data": half, "links": {"next": "https://api.appstoreconnect.apple.com/v1/builds?cursor=2"}}
        if "cursor=2" in path:
            return {"data": [{"attributes": {"version": v, "processingState": s}} for v, s in self.builds[2:]],
                    "links": {}}
        raise AssertionError(path)


class AscTests(unittest.TestCase):
    def test_app_id_exact_bundle(self):
        self.assertEqual(asc.app_id(FakeASC([]), BUNDLE), "999")

    def test_missing_app_explains(self):
        with self.assertRaises(SystemExit) as e:
            asc.app_id(lambda p: {"data": []}, BUNDLE)
        self.assertIn("New App", str(e.exception))

    def test_next_build_counts_every_page_and_failed_builds(self):
        fake = FakeASC([("41", "VALID"), ("40", "VALID"), ("57", "FAILED"), ("3.1", "VALID")])
        self.assertEqual(asc.next_build(fake, BUNDLE, floor=12), 58)

    def test_floor_wins_when_higher(self):
        self.assertEqual(asc.next_build(FakeASC([("4", "VALID"), ("5", "VALID")]), BUNDLE, floor=300), 300)

    def test_first_upload(self):
        self.assertEqual(asc.next_build(FakeASC([]), BUNDLE, floor=1), 1)

    def test_wait_until_valid(self):
        fake = FakeASC([], states=[None, "PROCESSING", "PROCESSING", "VALID"])
        t = [0.0]
        rc = asc.wait(fake, BUNDLE, 7, timeout=600, interval=30,
                      sleep=lambda s: t.__setitem__(0, t[0] + s), clock=lambda: t[0])
        self.assertEqual(rc, 0)

    def test_wait_invalid_and_timeout(self):
        self.assertEqual(asc.wait(FakeASC([], ["INVALID"]), BUNDLE, 7, 600, sleep=lambda s: None), 1)
        t = [0.0]
        rc = asc.wait(FakeASC([], ["PROCESSING"] * 10), BUNDLE, 7, timeout=60, interval=30,
                      sleep=lambda s: t.__setitem__(0, t[0] + s), clock=lambda: t[0])
        self.assertEqual(rc, 2)

    def test_never_writes(self):
        fake = FakeASC([("1", "VALID")], ["VALID"])
        asc.next_build(fake, BUNDLE, 1)
        asc.wait(fake, BUNDLE, 7, 60, sleep=lambda s: None)
        # Only GETs exist in the module; every path is a read of apps or builds.
        self.assertTrue(all(c.startswith(("/v1/apps?", "/v1/builds?", "https://")) for c in fake.calls))
        src = Path(asc.__file__).read_text()
        for word in ("method=\"POST\"", "PATCH", "reviewSubmissions", "appStoreVersionSubmissions"):
            self.assertNotIn(word, src)


if __name__ == "__main__":
    unittest.main()
