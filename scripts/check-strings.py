#!/usr/bin/env python3
"""Checks the app's String Catalogs: every key has Hebrew and English, and every copy key the
Swift code uses (`"area.name"` literals, with interpolations) exists in `Localizable.xcstrings`.

    python3 apps/ios/scripts/check-strings.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOGS = [ROOT / "App/Resources/Localizable.xcstrings", ROOT / "App/Resources/InfoPlist.xcstrings"]
SOURCES = [ROOT / "App", ROOT / "EponaKit/Sources"]
AREAS = {
    "action", "alert", "alerts", "ask", "bonus", "brand", "briefing", "chain", "channel", "close",
    "comingSoon", "dayClose", "deleteAccount", "discount", "employee", "expense", "field", "forecast",
    "gateway", "lock", "map", "me", "mfa", "more", "move", "notifications", "ops", "orders", "pay",
    "photo", "portfolio", "pos", "problem", "proof", "reason", "receipt", "reports", "return", "role",
    "sales", "scan", "settings", "shift", "signIn", "stand", "station", "stations", "status", "supply",
    "switcher", "tab", "voice", "waste",
    # Business hub (More): notification centre, operations, marketing, sales and finance.
    "audit", "bellCenter", "broadcasts", "campaigns", "exports", "factors", "giftCards", "hub",
    "invoices", "quotes", "range", "rules", "stallToday", "subscriptions", "supplySplit",
    "transfer", "waOrders",
    # Menu and combinations, shift handover, decisions, competitions, the ordering plan.
    "competitions", "decisions", "handover", "markdowns", "menu", "ordering", "stock",
    # The stand control center, stand presence.
    "control", "sale", "presence",
    # Employee tools, owner insights, customer reach.
    "goal", "goals", "voiceSale", "photoSale", "cashCount", "earn", "supplierOrder", "accountant",
    "dayVoice", "reach", "preorders",
    # Partners (the business's owners).
    "partners",
    # Requests between employees and managers.
    "tickets",
    # Shifts: the managers' week and the employee's market.
    "shifts",
    # The AI helper on the home screens, the team feed.
    "copilot", "team",
    # Appointments, the barbers and what each brought in.
    "appointments", "barbers", "revenue",
    # The app's own rating ask.
    "rating",
    # The shop's back office: products, the shop's setup.
    "catalog", "shopSetup",
    # The business's own plan.
    "plan",
}
# Literals that look like copy keys but aren't: SF Symbols and storage keys.
NOT_COPY = {
    "lock.enabled", "lock.fill", "lock.shield", "lock.shield.fill", "pos.device", "pos.worker",
    "photo.on.rectangle", "photo.fill", "photo.jpg", "lock.open", "rating.pacer.v1",
}
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
# UI-test handles (`.accessibilityIdentifier("signIn.email")`) are never shown, so not copy.
IDENTIFIER = re.compile(r'accessibilityIdentifier\(\s*(?:[^()"]*\?\s*)?"(?:[^"\\]|\\.)*"(?:\s*:\s*"(?:[^"\\]|\\.)*")?\s*\)')
KEY = re.compile(r"^([a-z][a-zA-Z]*)(\.[a-zA-Z_\-]+)+")


def base(key: str) -> str:
    return key.split(" ", 1)[0]


def main() -> int:
    errors: list[str] = []
    known: set[str] = set()
    for path in CATALOGS:
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.get("sourceLanguage") != "he":
            errors.append(f"{path.name}: sourceLanguage must be he")
        for key, entry in data["strings"].items():
            locs = entry.get("localizations", {})
            for lang in ("he", "en"):
                if lang not in locs:
                    errors.append(f"{path.name}: '{key}' has no {lang}")
            known.add(base(key))
            he = json.dumps(locs.get("he", {}), ensure_ascii=False)
            for value in re.findall(r'"value": "((?:[^"\\]|\\.)*)"', he):
                # Isolated arguments don't count as Hebrew: such a line would run left to right.
                bare = re.sub(r"%(\d+\$)?(#@\w+@|lld|@|arg)", "", value)
                if len(re.findall(r"%(?!%)", value)) > 1 and not re.search("[\u05d0-\u05ea\u200f]", bare):
                    errors.append(f"{path.name}: '{key}' in Hebrew needs U+200F first (only placeholders)")
            if re.search(r"\b(kg|items|sales)\b", he):
                errors.append(f"{path.name}: '{key}' has English in Hebrew copy")
    used: dict[str, str] = {}
    for src in SOURCES:
        for f in src.rglob("*.swift"):
            if f.name.endswith(".generated.swift"):
                continue
            text = IDENTIFIER.sub("", f.read_text(encoding="utf-8"))
            for m in LITERAL.finditer(text):
                k = KEY.match(m.group(1))
                if k and k.group(1) in AREAS and m.group(1) not in NOT_COPY:
                    used.setdefault(base(m.group(1)), f.name)
    for key, file in sorted(used.items()):
        if key not in known:
            errors.append(f"{file}: '{key}' is not in Localizable.xcstrings")
    if errors:
        print("String catalog problems:")
        for e in errors:
            print("  -", e)
        return 1
    print(f"check-strings: {len(known)} keys, {len(used)} used, he + en complete")
    return 0


if __name__ == "__main__":
    sys.exit(main())
