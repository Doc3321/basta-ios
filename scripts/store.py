#!/usr/bin/env python3
"""One App Store version, from the API key: status | prepare | submit. No browser, no sign-in.

status   reads only. The log is public: it says whether review details exist, never what they are.
prepare  creates the version when it is missing, writes What's New, replaces the screenshots of a
         locale and display type that has pictures in store/<locale>/<DISPLAY_TYPE>/, attaches the build.
submit   checks that everything is in place, then sends the version to Apple's review.
"""
import argparse, hashlib, json, sys, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path
import asc

EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
OPEN = ("READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES")


class Api:
    def __init__(self):
        self.bearer, self.made = asc.token(), time.monotonic()

    def __call__(self, path, method="GET", body=None, missing_ok=False):
        if time.monotonic() - self.made > 600:
            self.bearer, self.made = asc.token(), time.monotonic()
        url = path if path.startswith("https://") else asc.API + path
        req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": f"Bearer {self.bearer}", "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if missing_ok and e.code == 404:
                return {"data": None}
            errors = [(x.get("code"), x.get("detail"), [(a.get("code"), a.get("detail")) for v in (x.get("meta") or {}).get("associatedErrors", {}).values() for a in v])
                      for x in json.loads(e.read() or b"{}").get("errors", [])]
            raise SystemExit(f"App Store Connect {e.code} on {method} {urllib.parse.urlsplit(url).path}: {errors}") from None


def rel(kind, id):
    return {"data": {"type": kind, "id": id}}


def versions(api, app):
    return api(f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=10")["data"]


def find(api, app, number):
    return next((v for v in versions(api, app) if v["attributes"]["versionString"] == number), None)


def locales(api, version):
    return api(f"/v1/appStoreVersions/{version}/appStoreVersionLocalizations?limit=50")["data"]


def shots(api, loc):
    out = {}
    for s in api(f"/v1/appStoreVersionLocalizations/{loc}/appScreenshotSets?limit=50")["data"]:
        pics = api(f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=20")["data"]
        out[s["attributes"]["screenshotDisplayType"]] = (s["id"], pics)
    return out


def describe(api, v):
    a = v["attributes"]
    print(f"\n{a['versionString']}: {a.get('appVersionState') or a.get('appStoreState')}, release {a.get('releaseType')}")
    b = api(f"/v1/appStoreVersions/{v['id']}/build", missing_ok=True)["data"]
    print("  build:", b and (b["attributes"]["version"], b["attributes"]["processingState"]))
    for loc in locales(api, v["id"]):
        t = loc["attributes"]
        lens = {k: len(t.get(k) or "") for k in ("description", "keywords", "promotionalText", "whatsNew")}
        links = [k for k in ("supportUrl", "marketingUrl") if t.get(k)]
        print(f"  {t['locale']}: {lens} {links}")
        for kind, (_, pics) in shots(api, loc["id"]).items():
            print(f"    {kind}: {len(pics)} pictures, {sorted({(p['attributes'].get('assetDeliveryState') or {}).get('state') for p in pics}, key=str)}")
    d = api(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail", missing_ok=True)["data"]
    if d:
        x = d["attributes"]
        print("  review details:", {k: (x[k] if isinstance(x.get(k), bool) else bool(x.get(k))) for k in x})
    else:
        print("  review details: none")


def submissions(api, app):
    return api(f"/v1/reviewSubmissions?filter[app]={app}&filter[platform]=IOS&limit=10")["data"]


def status(api, app, args):
    vs = versions(api, app)
    print("versions:", [(v["attributes"]["versionString"], v["attributes"].get("appStoreState")) for v in vs])
    for v in vs[:2]:
        describe(api, v)
    print("\nsubmissions:", [(s["attributes"]["state"], (s["attributes"].get("submittedDate") or "")[:16]) for s in submissions(api, app)])


def upload(api, set_id, file):
    data = file.read_bytes()
    r = api("/v1/appScreenshots", "POST", {"data": {"type": "appScreenshots", "attributes": {"fileName": file.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": rel("appScreenshotSets", set_id)}}})["data"]
    for op in r["attributes"]["uploadOperations"]:
        req = urllib.request.Request(op["url"], method=op["method"], data=data[op["offset"]:op["offset"] + op["length"]],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        urllib.request.urlopen(req, timeout=120).read()
    api(f"/v1/appScreenshots/{r['id']}", "PATCH", {"data": {"type": "appScreenshots", "id": r["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return r["id"]


def prepare(api, app, args):
    v = find(api, app, args.version)
    if v is None:
        v = api("/v1/appStoreVersions", "POST", {"data": {"type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": args.version, "releaseType": "AFTER_APPROVAL"},
                "relationships": {"app": rel("apps", app)}}})["data"]
        print("created", args.version)
    state = v["attributes"].get("appStoreState")
    if state not in EDITABLE:
        raise SystemExit(f"{args.version} is {state}: nothing changed")
    here = {l["attributes"]["locale"]: l["id"] for l in locales(api, v["id"])}
    root = Path("store")
    for locale, loc in here.items():
        news = root / locale / "whats-new.txt"
        if not news.exists():
            raise SystemExit(f"no What's New for {locale}")
        api(f"/v1/appStoreVersionLocalizations/{loc}", "PATCH", {"data": {"type": "appStoreVersionLocalizations", "id": loc,
            "attributes": {"whatsNew": news.read_text(encoding="utf-8").strip()}}})
        have = shots(api, loc)
        for folder in sorted(p for p in (root / locale).iterdir() if p.is_dir()):
            files = sorted(folder.glob("*.png"))
            if not 1 <= len(files) <= 10:
                raise SystemExit(f"{folder}: {len(files)} pictures")
            set_id, old = have.get(folder.name) or (None, [])
            if set_id is None:
                set_id = api("/v1/appScreenshotSets", "POST", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": folder.name},
                             "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", loc)}}})["data"]["id"]
            for p in old:
                api(f"/v1/appScreenshots/{p['id']}", "DELETE")
            ids = [upload(api, set_id, f) for f in files]
            api(f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots", "PATCH", {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
            print(f"{locale} {folder.name}: {len(ids)} pictures")
    if args.build:
        q = urllib.parse.urlencode({"filter[app]": app, "filter[version]": args.build, "filter[preReleaseVersion.version]": args.version, "limit": 2})
        b = api(f"/v1/builds?{q}")["data"]
        if len(b) != 1 or b[0]["attributes"]["processingState"] != "VALID":
            raise SystemExit(f"build {args.build} of {args.version} is not ready")
        api(f"/v1/appStoreVersions/{v['id']}/relationships/build", "PATCH", rel("builds", b[0]["id"]))
        print("build", args.build, "attached")
    time.sleep(15)
    describe(api, find(api, app, args.version))


def submit(api, app, args):
    v = find(api, app, args.version)
    if v is None or v["attributes"].get("appStoreState") not in EDITABLE:
        raise SystemExit("this version cannot be submitted now")
    b = api(f"/v1/appStoreVersions/{v['id']}/build", missing_ok=True)["data"]
    if not b or b["attributes"]["version"] != args.build:
        raise SystemExit("another build, or none, is attached")
    if not api(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail", missing_ok=True)["data"]:
        raise SystemExit("review details are missing")
    for loc in locales(api, v["id"]):
        if not loc["attributes"].get("whatsNew"):
            raise SystemExit("What's New is missing")
        for kind, (_, pics) in shots(api, loc["id"]).items():
            if any((p["attributes"].get("assetDeliveryState") or {}).get("state") != "COMPLETE" for p in pics):
                raise SystemExit(f"{kind}: pictures are still processing")
    opened = [s for s in submissions(api, app) if s["attributes"]["state"] in OPEN]
    if any(s["attributes"]["state"] != "READY_FOR_REVIEW" for s in opened):
        raise SystemExit(f"a submission is already open: {[s['attributes']['state'] for s in opened]}")
    s = opened[0] if opened else api("/v1/reviewSubmissions", "POST", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                                     "relationships": {"app": rel("apps", app)}}})["data"]
    items = api(f"/v1/reviewSubmissions/{s['id']}/items?include=appStoreVersion")["data"]
    mine = [i for i in items if (((i.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}).get("id") == v["id"]]
    if len(items) != len(mine):
        raise SystemExit("the open draft holds something else too: look at it first")
    if not mine:
        api("/v1/reviewSubmissionItems", "POST", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": rel("reviewSubmissions", s["id"]), "appStoreVersion": rel("appStoreVersions", v["id"])}}})
    api(f"/v1/reviewSubmissions/{s['id']}", "PATCH", {"data": {"type": "reviewSubmissions", "id": s["id"], "attributes": {"submitted": True}}})
    time.sleep(10)
    status(api, app, args)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("action", choices=["status", "prepare", "submit"])
    p.add_argument("--bundle-id", default="com.eponaapp.business")
    p.add_argument("--version", default="")
    p.add_argument("--build", default="")
    args = p.parse_args()
    if args.action != "status" and not args.version or args.action == "submit" and not args.build:
        sys.exit("version (and build) needed")
    api = Api()
    {"status": status, "prepare": prepare, "submit": submit}[args.action](api, asc.app_id(api, args.bundle_id), args)
