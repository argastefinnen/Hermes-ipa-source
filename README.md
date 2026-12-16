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

- `apps.json`: AltStore source format (faq.altstore.io/developers/make-a-source), read by KSign, Feather and SideStore. The first entry per app (plain name) carries all `versions` and is the one updates follow; for signers that read only top-level fields (KravaSigner) it also has legacy `version`/`versionDate`/`versionDescription`/`downloadURL`/`size`, a changelog of all versions, and each older version follows as its own entry "<App> <version>". Strict AltStore rejects duplicate bundle IDs in one source; KravaSigner is what this is tuned for. Each entry's `subtitle` is its own change line ("1.3 – …"), because Feather's AltSourceKit shows `subtitle ?? localizedDescription` in lists.
- `changelog.json`: each app's base description and the one-line note per version; `publish.sh` builds the changelogs from it.
- `esign.json`: ESign's flat format, which has no version list: one entry per version (`version`, `versionDate`, `downloadURL`, `size`), newest first, named "<App> <version>".
- `ipa/`: every published `.ipa`, as `<App>-<version>.ipa`. `apps.json` lists them newest first, so signers offer the newest as the update and older ones stay installable.
- `icons/`: app icons, taken from the newest `.ipa`.
- `publish.sh <app.ipa> [--desc TEXT] [--notes TEXT] [--date ISO] [--no-commit] [--no-push]`: adds a new build: copies it in, reads bundle ID, version and build from its `Info.plist`, extracts the icon, adds the version to both JSON files (older builds stay), commits and pushes. It refuses a version + build that is already in the source. `publish.sh --refresh` only regenerates the JSON (e.g. after editing `changelog.json`).

## Status

Public on purpose (the only public Hermes repo). No source code here; each app's source lives in its own private repo.
