# Hermes-ipa-source

A sideload source for Filip's own iPhone apps. Add one URL to your signer and new versions show up as updates there.

## Source URLs

| Signer | URL |
|---|---|
| KSign, Feather, SideStore, AltStore Classic, Scarlet | `https://raw.githubusercontent.com/argastefinnen/Hermes-ipa-source/main/apps.json` |
| ESign | `https://raw.githubusercontent.com/argastefinnen/Hermes-ipa-source/main/esign.json` |

### How to add
- **KSign / Feather:** Sources (Källor) → **+** → paste the `apps.json` URL.
- **SideStore / AltStore:** Sources → **+** → paste the `apps.json` URL.
- **ESign:** Sources → **+** → paste the `esign.json` URL.

The apps are unsigned; the signer signs them with your own certificate when it installs.

## Apps

- **Materialkalkylator** (`se.pelto.materialkalkylator`): puts, murbruk och sten för en vägg, med säckar och pallar.

## Files

- `apps.json`: AltStore source format (faq.altstore.io/developers/make-a-source), read by KSign, Feather and SideStore.
- `esign.json`: ESign's flat format (one entry per app with `version`, `versionDate`, `downloadURL`, `size`).
- `ipa/`: the latest `.ipa` of each app (older versions are not kept here).
- `icons/`: app icons, taken from each `.ipa`.
- `publish.sh <app.ipa> [--desc TEXT] [--notes TEXT] [--no-push]`: copies a new build in, reads bundle ID, version and build from its `Info.plist`, extracts the icon, rewrites both JSON files, removes the app's previous `.ipa`, commits and pushes.

## Status

Public on purpose (the only public Hermes repo). No source code here; each app's source lives in its own private repo.
