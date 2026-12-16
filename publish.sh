#!/usr/bin/env bash
# publish.sh <app.ipa> [--desc "Swedish description"] [--notes "what's new"] [--no-push]
# Copies an .ipa into ipa/, reads bundle ID / version / build from its Info.plist,
# extracts the icon, rewrites apps.json (AltStore/KSign/Feather) and esign.json (ESign),
# removes the app's previous .ipa, commits and runs push-safe.
set -euo pipefail
cd "$(dirname "$0")"

[ $# -ge 1 ] || { echo "usage: $0 <app.ipa> [--desc TEXT] [--notes TEXT] [--no-push]" >&2; exit 2; }
IPA=$1; shift
DESC=""; NOTES=""; PUSH=1
while [ $# -gt 0 ]; do
  case $1 in
    --desc) DESC=$2; shift 2 ;;
    --notes) NOTES=$2; shift 2 ;;
    --no-push) PUSH=0; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -f "$IPA" ] || { echo "no such file: $IPA" >&2; exit 1; }

OUT=$(DESC="$DESC" NOTES="$NOTES" python3 - "$IPA" <<'PY'
import json, os, plistlib, shutil, subprocess, sys, zipfile, datetime

RAW = "https://raw.githubusercontent.com/argastefinnen/Hermes-ipa-source/main"
src = sys.argv[1]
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

# icon: CFBundleIconFile, else the largest AppIcon*.png in the bundle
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
fname = f"{name}-{ver}.ipa".replace(" ", "-")
dest = f"ipa/{fname}"

def load(path, default):
    try:
        with open(path) as fh:
            return json.load(fh)
    except FileNotFoundError:
        return default

alt = load("apps.json", {
    "name": "Hermes appar",
    "subtitle": "Filips egna iPhone-appar",
    "description": "Appar byggda för eget bruk. Lägg till källan i din signer så kommer uppdateringarna automatiskt.",
    "apps": [], "news": []})
es = load("esign.json", {"name": "Hermes appar", "identifier": "se.hermes.ipa-source",
                         "sourceURL": f"{RAW}/esign.json", "apps": []})

old = next((a for a in alt["apps"] if a["bundleIdentifier"] == bid), None)
desc = os.environ.get("DESC") or (old or {}).get("localizedDescription") or name
notes = os.environ.get("NOTES") or f"Version {ver}"

# remove the app's previous ipa(s) (from the JSON and any stale file of this app name)
removed = []
prev = {v["downloadURL"].rsplit("/", 1)[-1] for v in (old or {}).get("versions", [])}
for f in os.listdir("ipa"):
    stem = f"{name}-".replace(" ", "-")
    same_app = f.startswith(stem) and f[len(stem):][:1].isdigit() and f.endswith(".ipa")
    if f != fname and (f in prev or same_app):
        subprocess.run(["git", "rm", "-q", "--ignore-unmatch", f"ipa/{f}"], check=True)
        if os.path.exists(f"ipa/{f}"):
            os.remove(f"ipa/{f}")
        removed.append(f)
os.makedirs("ipa", exist_ok=True)   # git rm drops ipa/ when it held the only file
shutil.copyfile(src, dest)
size = os.path.getsize(dest)
if size > 50 * 1024 * 1024:
    sys.exit(f"{dest} is {size} bytes; GitHub warns above 50 MB, refuses above 100 MB")
today = datetime.date.today().isoformat()

version = {"version": ver, "buildVersion": build, "date": today, "localizedDescription": notes,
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
    "versions": [version],                       # only the latest version is kept
    "appPermissions": {"entitlements": [], "privacy": privacy},
}
alt["apps"] = [app if a["bundleIdentifier"] == bid else a for a in alt["apps"]]
if not old:
    alt["apps"].append(app)

# ESign: flat legacy format, one entry per app with the version fields inline
esapp = {"name": name, "bundleIdentifier": bid, "version": ver, "versionDate": today,
         "versionDescription": notes, "size": size, "downloadURL": version["downloadURL"],
         "developerName": app["developerName"], "localizedDescription": desc,
         "iconURL": app["iconURL"], "tintColor": app["tintColor"]}
if any(a["bundleIdentifier"] == bid for a in es["apps"]):
    es["apps"] = [esapp if a["bundleIdentifier"] == bid else a for a in es["apps"]]
else:
    es["apps"].append(esapp)

for path, data in (("apps.json", alt), ("esign.json", es)):
    with open(path, "w") as fh:
        json.dump(data, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
print(f"{name}|{ver}|{build}|{bid}|{dest}|{size}|{','.join(removed) or '-'}")
PY
)
IFS='|' read -r NAME VER BUILD BID DEST SIZE REMOVED <<<"$OUT"
echo "published $NAME $VER ($BUILD) $BID -> $DEST, $SIZE bytes; removed: $REMOVED"

git add -A apps.json esign.json ipa icons
if git diff --cached --quiet; then echo "nothing changed"; exit 0; fi
git commit -q -m "source: $NAME $VER ($BUILD)" \
  -m "Why: new build of $BID for the signer sources.
Checked: version/build/bundle read from the ipa's Info.plist; $SIZE bytes.
Undo: git revert this commit and push-safe.
Ref: publish.sh"
if [ "$PUSH" = 1 ]; then
  "$HOME/work/tools/github/push-safe"
else
  echo "committed, not pushed (--no-push)"
fi
