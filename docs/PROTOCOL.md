# Formats, CLI and API

Describes version 0.1.0 as built.

## Hosted layout

Static files only; there is no server code.

```
<serverUrl>/<appId>/<releaseId>/<channel>/latest.json
<serverUrl>/<appId>/files/<sha256>
```

`serverUrl` must be HTTPS, except `http` on loopback for development. A missing
`latest.json` (404) means up to date.

## latest.json

```json
{ "manifest": "<base64>", "signature": "<base64 Ed25519>" }
```

The decoded manifest:

```json
{
  "schemaVersion": 1,
  "appId": "demo",
  "releaseId": "1.0.0+1",
  "channel": "stable",
  "patchNumber": 3,
  "files": [{ "path": "assets/content/message.txt", "size": 21, "sha256": "..." }]
}
```

The signature covers the raw manifest bytes and is checked before parsing.
Limits: 2000 files, 25 MB per file, 100 MB per patch, 1 MB for `latest.json`.
Paths are relative, use `/`, and may not contain `..` or hidden files.

## Web

`airpatch-version.json` beside the app: `{ "buildId": "web-2" }`. A value that
differs from `AirPatchConfig.releaseId` means `available`.

## CLI

| Command | Options |
|---|---|
| `keygen` | `--out` |
| `patch` | `--app-id --release --content --out [--channel] [--key]` |
| `web-stamp` | `--build --build-id` |

`patch` reads the key from `--key` or `AIRPATCH_PRIVATE_KEY`. It takes the next
patch number from the existing `latest.json` in `--out`, so **keep that folder
(or download it first)**. A fresh folder restarts at 1, which devices ignore.

## Dart API

| Member | Purpose |
|---|---|
| `initializeAirPatch(config)` | Verify and load the current patch |
| `patchNumber` | Patch in use, or null |
| `read(path)` | Patched bytes, or null |
| `bundle` | `AssetBundle`: patch first, then app assets |
| `markBootSuccessful()` | Confirm this launch |
| `checkAndDownload()` | Returns `upToDate`, `staged`, `available` or `failed` |
| `reload()` | Web only |

Loaded patch files are held in memory, so keep patches small.
