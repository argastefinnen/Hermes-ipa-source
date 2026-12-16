#!/usr/bin/env bash
# publish.sh <app.ipa> [--desc TEXT] [--notes TEXT] [--date ISO] [--no-commit] [--no-push]
# publish.sh --refresh [--no-commit] [--no-push]   (regenerate the JSON only)
# ADDS a build to the source: copies the .ipa into ipa/, reads bundle ID / version /
# build from its Info.plist, extracts the icon, adds the version (newest first) to
# apps.json (AltStore/KSign/Feather) and regenerates esign.json (ESign, one entry per
# version), then commits and runs push-safe. Older builds stay. A version+build that
# is already in the source is refused.
# For KravaSigner (reads only top-level fields), every app also gets legacy top-level
# version fields, a cumulative changelog (newest first) and one extra entry per older
# version named "<App> <version>" after the main entry. Raw one-line notes and the base
# description live in changelog.json.
set -euo pipefail
cd "$(dirname "$0")"

[ $# -ge 1 ] || { echo "usage: $0 <app.ipa> [--desc TEXT] [--notes TEXT] [--date ISO] [--no-commit] [--no-push]" >&2; exit 2; }
IPA=$1; shift
DESC=""; NOTES=""; DATE=""; COMMIT=1; PUSH=1
while [ $# -gt 0 ]; do
  case $1 in
    --desc) DESC=$2; shift 2 ;;
    --notes) NOTES=$2; shift 2 ;;
    --date) DATE=$2; shift 2 ;;
    --no-commit) COMMIT=0; PUSH=0; shift ;;
    --no-push) PUSH=0; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ "$IPA" = --refresh ] || [ -f "$IPA" ] || { echo "no such file: $IPA" >&2; exit 1; }

OUT=$(DESC="$DESC" NOTES="$NOTES" DATE="$DATE" python3 - "$IPA" <<'PY'
import json, os, plistlib, shutil, sys, zipfile, datetime

RAW = "https://raw.githubusercontent.com/argastefinnen/Hermes-ipa-source/main"
src = sys.argv[1]

def load(path, default):
    try:
        with open(path) as fh:
            return json.load(fh)
    except FileNotFoundError:
        return default

def save(path, data):
    with open(path, "w") as fh:
        json.dump(data, fh, indent=2, ensure_ascii=False)
        fh.write("\n")

def regenerate():
    """Rebuild derived fields of apps.json and all of esign.json from the main entries."""
    alt = load("apps.json", None)
    es = load("esign.json", None)
    log = load("changelog.json", {})
    mains, seen = [], set()
    for a in alt["apps"]:
        if a["bundleIdentifier"] not in seen and "versions" in a:
            seen.add(a["bundleIdentifier"]); mains.append(a)
    out = []
    for a in mains:
        bid = a["bundleIdentifier"]
        ent = log.setdefault(bid, {"description": a["localizedDescription"].split("\n\nVersioner:")[0],
                                   "notes": {}})
        notes = ent["notes"]
        for v in a["versions"]:          # migrate: first time, the description is the one-liner
            notes.setdefault(f"{v['version']}|{v['buildVersion']}", v.get("localizedDescription", ""))
        line = lambda v: f"{v['version']} – {notes[v['version'] + '|' + v['buildVersion']]}"
        vs = a["versions"]
        for i, v in enumerate(vs):       # history up to and including this version
            v["localizedDescription"] = "\n".join(line(x) for x in vs[i:])
        hist = vs[0]["localizedDescription"]
        a["localizedDescription"] = f"{ent['description']}\n\nVersioner:\n{hist}"
        legacy = lambda v: {"version": v["version"], "versionDate": v["date"],
                            "versionDescription": v["localizedDescription"],
                            "downloadURL": v["downloadURL"], "size": v["size"]}
        a.update(legacy(vs[0]))
        # Feather's AltSourceKit (KSign/KravaSigner-like) lists `subtitle ?? localizedDescription`,
        # so the subtitle carries the version's own change line.
        a["subtitle"] = line(vs[0])
        out.append(a)
        for v in vs[1:]:
            old = {k: x for k, x in a.items() if k not in ("versions",)}
            old.update(legacy(v), name=f"{a['name']} {v['version']}", versions=[v], subtitle=line(v),
                       localizedDescription=f"{ent['description']}\n\nVersioner:\n{v['localizedDescription']}")
            out.append(old)
    alt["apps"] = out
    # ESign's format has no version list: one entry per version, newest first,
    # with the version in the name.
    es["apps"] = [
        {"name": f"{a['name']} {v['version']}", "bundleIdentifier": a["bundleIdentifier"],
         "version": v["version"], "versionDate": v["date"][:10],
         "versionDescription": v["localizedDescription"], "size": v["size"],
         "downloadURL": v["downloadURL"], "developerName": a["developerName"],
         "localizedDescription": f"{log[a['bundleIdentifier']]['description']}\n\nVersioner:\n{v['localizedDescription']}",
         "iconURL": a["iconURL"], "tintColor": a["tintColor"]}
        for a in mains for v in a["versions"]]
    save("apps.json", alt); save("esign.json", es); save("changelog.json", log)

if src == "--refresh":
    regenerate()
    print("refresh|-|-|-|-|-")
    sys.exit(0)
z = zipfile.ZipFile(src)
plists = [n for n in z.namelist()
          if n.startswith("Payload/") and n.count("/") == 2 and n.endswith(".app/Info.plist")]
if len(plists) != 1:
    sys.exit(f"expected one Payload/*.app/Info.plist, found {plists}")
appdir = plists[0][: -len("Info.plist")]
info = plistlib.loads(z.read(plists[0]))
bid = info["CFBundleIdentifier"]
ver = info["CFBundleShortVersionString"]
build = str(info.get("CFBundleVersion", ver))
name = info.get("CFBundleName") or info.get("CFBundleDisplayName") or bid
minos = info.get("MinimumOSVersion")
privacy = {k: v for k, v in info.items() if k.endswith("UsageDescription")}

alt = load("apps.json", {
    "name": "Hermes appar",
    "subtitle": "Filips egna iPhone-appar",
    "description": "Appar byggda för eget bruk. Lägg till källan i din signer så kommer uppdateringarna automatiskt.",
    "apps": [], "news": []})
es = load("esign.json", {"name": "Hermes appar", "identifier": "se.hermes.ipa-source",
                         "sourceURL": f"{RAW}/esign.json", "apps": []})

old = next((a for a in alt["apps"] if a["bundleIdentifier"] == bid), None)
versions = (old or {}).get("versions", [])
if any(v["version"] == ver and str(v["buildVersion"]) == build for v in versions):
    sys.exit(f"REFUSED: {bid} {ver} ({build}) is already in the source")

stem = name.replace(" ", "-")
dest = f"ipa/{stem}-{ver}.ipa"
if os.path.exists(dest):            # same version, new build: keep both files
    dest = f"ipa/{stem}-{ver}-{build}.ipa"
if os.path.exists(dest):
    sys.exit(f"REFUSED: {dest} already exists")

# icon: CFBundleIconFile, else the largest AppIcon*.png in the bundle (newest build wins)
icon_rel = None
cands = []
if info.get("CFBundleIconFile"):
    f = info["CFBundleIconFile"]
    cands.append(appdir + (f if f.endswith(".png") else f + ".png"))
cands += sorted((n for n in z.namelist() if n.startswith(appdir + "AppIcon") and n.endswith(".png")
                 and n.count("/") == 2), key=lambda n: -z.getinfo(n).file_size)
for c in cands:
    if c in z.namelist():
        os.makedirs("icons", exist_ok=True)
        icon_rel = f"icons/{bid}.png"
        with open(icon_rel, "wb") as fh:
            fh.write(z.read(c))
        break

os.makedirs("ipa", exist_ok=True)
shutil.copyfile(src, dest)
size = os.path.getsize(dest)
if size > 50 * 1024 * 1024:
    os.remove(dest)
    sys.exit(f"{src} is {size} bytes; GitHub warns above 50 MB, refuses above 100 MB")

date = os.environ.get("DATE") or datetime.datetime.now().astimezone().replace(microsecond=0).isoformat()
log = load("changelog.json", {})
desc = os.environ.get("DESC") or log.get(bid, {}).get("description") or name
notes = os.environ.get("NOTES") or f"Version {ver}"
ent = log.setdefault(bid, {"description": desc, "notes": {}})
ent["description"] = desc
ent["notes"][f"{ver}|{build}"] = notes
save("changelog.json", log)

version = {"version": ver, "buildVersion": build, "date": date, "localizedDescription": notes,
           "downloadURL": f"{RAW}/{dest}", "size": size}
if minos:
    version["minOSVersion"] = minos
app = {
    "name": name,
    "bundleIdentifier": bid,
    "developerName": (old or {}).get("developerName", "Filip"),
    "subtitle": (old or {}).get("subtitle", desc.split(".")[0][:80]),
    "localizedDescription": desc,
    "iconURL": f"{RAW}/{icon_rel}" if icon_rel else (old or {}).get("iconURL", ""),
    "tintColor": (old or {}).get("tintColor", "#FF9500"),
    "category": (old or {}).get("category", "utilities"),
    "screenshots": (old or {}).get("screenshots", []),
    "versions": [version] + versions,       # newest first: AltStore takes the first as latest
    "appPermissions": {"entitlements": [], "privacy": privacy},
}
alt["apps"] = [app if a["bundleIdentifier"] == bid else a for a in alt["apps"]]
if not old:
    alt["apps"].append(app)

save("apps.json", alt)
if not os.path.exists("esign.json"):
    save("esign.json", es)
regenerate()
print(f"{name}|{ver}|{build}|{bid}|{dest}|{size}")
PY
)
IFS='|' read -r NAME VER BUILD BID DEST SIZE <<<"$OUT"
[ "$IPA" = --refresh ] && echo "refreshed apps.json, esign.json" || echo "added $NAME $VER ($BUILD) $BID -> $DEST, $SIZE bytes"

git add -A apps.json esign.json changelog.json ipa icons
[ "$COMMIT" = 1 ] || { echo "staged, not committed (--no-commit)"; exit 0; }
if git diff --cached --quiet; then echo "nothing changed"; exit 0; fi
[ "$IPA" = --refresh ] && SUBJ="source: regenerate JSON" || SUBJ="source: add $NAME $VER ($BUILD)"
git commit -q -m "$SUBJ" \
  -m "Why: new build of $BID for the signer sources.
Checked: version/build/bundle read from the ipa's Info.plist; $SIZE bytes.
Undo: git revert this commit and push-safe.
Ref: publish.sh"
if [ "$PUSH" = 1 ]; then
  "$HOME/work/tools/github/push-safe"
else
  echo "committed, not pushed (--no-push)"
fi
