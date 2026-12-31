#!/usr/bin/env python3
"""Answers the app the way the API did for made-up businesses, so every screen can be opened on a
simulator with no network, account or customer data.

    python3 demo-api/replay.py [--port 3000]     # then run the app with EPONA_ENV=local

`fixtures.json.gz` holds what the API answered four people of two invented businesses (a flower
chain's owner and a stand employee, a barbershop's owner and a barber); `record.py` made it.
Dates move with the calendar, so the recorded day is always today. `POST /__role {"role": …}`
picks who is signed in; with `"signed_in": false` the app opens on the sign-in screen, and any
password or code signs that person in. Requests nobody recorded are written to `--misses`.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import gzip
import json
import pathlib
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, unquote, urlsplit
from zoneinfo import ZoneInfo

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
DAY = re.compile(r"(?<![\w-])(20\d\d-\d\d-\d\d)(?=[T\"&]|$)")
DATA = json.loads(gzip.decompress((pathlib.Path(__file__).parent / "fixtures.json.gz").read_bytes()))
STATE = {"role": "owner", "signed_in": True}
PLANS = {
    "plans": [
        {"key": "free", "name_he": "חינם", "name_en": "Free", "clients": 3, "ai_credits": 100, "staff_seats": 1},
        {"key": "starter", "name_he": "סטרטר", "name_en": "Starter", "clients": 25, "ai_credits": 1000, "staff_seats": 1},
        {"key": "pro", "name_he": "פרו", "name_en": "Pro", "clients": 60, "ai_credits": 3000, "staff_seats": 3},
        {"key": "growth", "name_he": "צמיחה", "name_en": "Growth", "clients": 120, "ai_credits": 4000, "staff_seats": 5},
    ]
}
"""The plan screen's demo data, as in `billing/plans.py`. Off unless `/__role` sends `"plan"`: who pays
now ("none", "apple" or "web")."""
SIGN_IN = ("/v1/auth/login", "/v1/auth/mfa/verify", "/v1/auth/login/sms/verify", "/v1/station/auth/verify")


def shift() -> int:
    today = dt.datetime.now(ZoneInfo("Asia/Jerusalem")).date()
    return (today - dt.date.fromisoformat(DATA["recorded"])).days


def move(text: str, days: int) -> str:
    if not days:
        return text

    def one(m: re.Match[str]) -> str:
        try:
            return (dt.date.fromisoformat(m.group(1)) + dt.timedelta(days=days)).isoformat()
        except ValueError:
            return m.group(1)

    return DAY.sub(one, text)


def find(role: str, path: str, query: str) -> dict | None:
    """The recorded answer: the same query, else the closest one for the same path."""
    answers = DATA["roles"][role]
    want = dict(parse_qsl(move(query, -shift())))
    key = path + ("?" + "&".join(f"{k}={v}" for k, v in sorted(want.items())) if want else "")
    if key in answers:
        return answers[key]
    if query and f"{path}?{query}" in answers:
        return answers[f"{path}?{query}"]
    best, score = None, -99
    for known, answer in answers.items():
        known_path, _, known_query = known.partition("?")
        if known_path != path:
            continue
        have = dict(parse_qsl(known_query))
        # Another person's or stand's answer is never a stand-in.
        if any(k in have and have[k] != v for k, v in want.items() if k.endswith(("_id", "worker"))):
            continue
        s = sum(2 if have.get(k) == v else -1 for k, v in want.items()) - sum(k not in want for k in have)
        if s > score and answer["s"] < 400:
            best, score = answer, s
    return best or answers.get(path)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    misses: str | None = None

    def log_message(self, *_: object) -> None:
        pass

    def reply(self, status: int, body: bytes, kind: str = "application/json") -> None:
        self.send_response(status)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        if status != 204:
            self.wfile.write(body)

    def problem(self, status: int, title: str) -> None:
        self.reply(status, json.dumps({"type": "about:blank", "title": title, "status": status}).encode())

    def miss(self, what: str) -> None:
        if self.misses:
            with open(self.misses, "a", encoding="utf8") as f:
                f.write(f"{STATE['role']} {what}\n")

    def answer(self, a: dict) -> None:
        if "b" in a:
            return self.reply(a["s"], base64.b64decode(a["b"]), a["t"])
        english = (self.headers.get("accept-language") or "").startswith("en")
        value = a["en"] if english and "en" in a else a.get("j")
        self.reply(a["s"], move(json.dumps(value, ensure_ascii=False), shift()).encode())

    def handle_any(self) -> None:
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else b""
        url = urlsplit(self.path)
        path = re.sub(r"^(/api)+", "", unquote(url.path)).lower()  # file links in answers start with /api too
        if path == "/__role":
            STATE.update(json.loads(body))
            return self.reply(200, b"{}")
        role = STATE["role"]
        if path == "/v1/auth/logout":
            STATE["signed_in"] = False
            return self.reply(204, b"")
        if path in SIGN_IN and self.command == "POST":
            STATE["signed_in"] = True
            me = DATA["roles"][role]["/v1/auth/me"]
            if path.endswith("mfa/verify"):
                return self.answer({"s": 200, "j": {"me": me["j"], "recovery_codes": None}})
            return self.answer(me)
        if path == "/v1/auth/options":
            options = dict(DATA["roles"][role][path]["j"])
            options.update({k: True for k in ("sms", "google", "apple") if k in options})
            return self.answer({"s": 200, "j": options})
        if not STATE["signed_in"] and path != "/v1/station/auth/start":
            return self.problem(401, "Not signed in")
        if path.startswith("/v1/billing") and STATE.get("plan"):
            return self.billing(path, body)
        if self.command == "GET":
            a = find(role, path, url.query)
            if a is None or a.get("j", 0) is None and a["s"] >= 400:
                self.miss(f"GET {self.path}")
                return self.problem(404, "Not found")
            if a["s"] in (404, 422):
                self.miss(f"GET {self.path} ({a['s']})")
            return self.answer(a)
        for key in (path, UUID.sub("{id}", path)):
            a = DATA["writes"][role].get(f"{self.command} {key}")
            if a:
                return self.answer(a)
        self.miss(f"{self.command} {self.path}")
        # Reads that were posted, marks and settings: nothing to show for them.
        self.reply(204, b"")

    def billing(self, path: str, body: bytes) -> None:
        """The business's own plan (`billing/apple_router.py`), bought from a local App Store."""
        ids = [
            {"product_id": f"com.eponaapp.business.{p}.{per}", "plan_key": p, "interval": i}
            for p in ("starter", "pro", "growth")
            for per, i in (("monthly", "month"), ("yearly", "year"))
        ]
        kind = STATE.get("units")  # "stand" or "barber": priced by how many are open
        count = STATE.get("count", 2)
        plan_key = {"stand": "stands", "barber": "barbershop"}.get(kind)
        if kind:
            name, top = ("stands", 20) if kind == "stand" else ("barbers", 10)
            ids = [
                {"product_id": f"com.eponaapp.business.{name}.{n}.monthly", "plan_key": plan_key, "interval": "month", "units": n}
                for n in range(1, top + 1)
            ]
        if path.endswith("/trial"):
            # Not Apple's signature: only the App Store on the simulator sees it.
            self.reply(200, json.dumps({"free_trial": STATE["plan"] == "none", "signature": "e30.e30.e30"}).encode())
            return
        if path.endswith("/transactions"):
            payload = json.loads(body)["transaction"].split(".")[1]
            bought = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))["productId"]
            entry = next(p for p in ids if p["product_id"] == bought)
            STATE.update(plan="apple", plan_key=entry["plan_key"], interval=entry["interval"], paid_for=entry.get("units"))
        pays = STATE["plan"]
        key = plan_key or STATE.get("plan_key") or ("free" if pays == "none" else "pro")
        plans = [p | {"most_popular": p["key"] == "growth"} for p in PLANS["plans"]]
        if path.endswith("/plans"):
            value: dict = {"plans": plans}
        elif path.endswith("/apple"):
            value = {
                "enabled": True, "account_token": DATA["roles"][STATE["role"]]["/v1/auth/me"]["j"]["business"]["id"],
                "products": ids, "pays_with": pays, "second_payment": False, "next_plan_key": None,
                "state": "active" if pays == "apple" else None, "free_trial": bool(kind) and pays == "none",
            }
        else:
            trial = bool(kind) and STATE.get("trial", True)
            end = dt.date.today() + dt.timedelta(days=14 if trial else 30)
            plan = next((p for p in plans if p["key"] == key), None) or plans[0] | {
                "key": plan_key, "name_he": "דוכנים" if kind == "stand" else "מספרה",
                "name_en": "Stands" if kind == "stand" else "Barbershop",
            }
            paid = STATE.get("paid_for") if pays == "apple" else None
            first, more = 1000, 1000  # made up; the app shows only the store's price
            units = {
                "plan_key": plan_key, "unit": kind, "count": count, "first_agorot": first, "next_agorot": more,
                "price_agorot": first + (max(1, count) - 1) * more, "vat_included": None, "paid_for": paid,
                "next_paid_for": None, "can_add": True, "add_until": end.isoformat() if paid and paid < count else None,
            } if kind else None
            value = {
                "billing_interval": STATE.get("interval", "month"), "cancel_at_period_end": False,
                "period_end": end.isoformat(), "plan": plan, "units": units,
                "status": "trialing" if trial else "active", "trial_ends_on": end.isoformat() if trial else None,
            }
        self.reply(200, json.dumps(value, ensure_ascii=False).encode())

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = handle_any


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--port", type=int, default=3000)
    p.add_argument("--misses")
    args = p.parse_args()
    Handler.misses = args.misses
    print(f"replaying {DATA['recorded']} on :{args.port}", file=sys.stderr)
    ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
