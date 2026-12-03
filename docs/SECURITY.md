# Security

An OTA system is remote code execution by design. A flaw here compromises every
installed app.

## Status in 0.1.0

**Built:** developer-side Ed25519 signing, HTTPS requirement, hash checks on
download and on every load, path and size limits, anti-downgrade on installed
devices, boot rollback.

**Not built:** revocation list, key rotation, scoped tokens, staged rollout.

**Known gaps:**
- A fresh install can be served an older, validly signed patch for the same
  release, since it has no history and manifests do not expire.
- Web updates rely on your host and HTTPS; they are not signed.
- `releaseId` is set by hand. If you ship a new build without changing it,
  old patches still apply.
- No independent security review.

## Server

**Built:** hashed passwords (PBKDF2) and API keys, CSRF and origin checks,
host-only session cookies, rate limits on sign-in and lifetime passwords, app
ownership, upload hash and size checks. The server holds no signing key.

**Gaps:** lifetime passwords are shared secrets and a lifetime key has no
limits, so use long random ones. No two-factor sign-in on admin, no email
verification, no audit log, no download rate limit.

## Threats and required controls

| Threat | Control |
|---|---|
| Compromised server or CDN | Developer-side Ed25519 signing; public key embedded in the app |
| Network interception | HTTPS plus signature verification |
| Old vulnerable patch replayed | Monotonic `patchNumber`; revocation list |
| Patch for another app or build | `appId`, fingerprint, platform and arch are signed and checked |
| Tampering on disk | Re-verify hashes before every load |
| Path traversal in artifacts | Reject absolute paths, `..` and symlinks |
| Oversized or malicious download | Enforce size limits before and during download and decompression |
| Bad patch bricks the app | Boot trial and automatic rollback |
| Stolen developer token | Scoped, revocable tokens; token alone cannot sign |
| Stolen signing key | Support two public keys for rotation; a store release replaces trust |

## Key handling

- Generate keys on the developer machine. Back the private key up offline.
- In CI, inject it from a secret manager.
- Never commit private keys or tokens, and never send them to the server.

## Limits to understand

- A rooted or compromised device can bypass client checks.
- Revocation reaches a device only when it next contacts the server, and an
  attacker who blocks the check can keep it on an old patch.

## Privacy

Collect only what rollout needs: app ID, version, platform, patch number,
outcome and a random client ID. No personal data or hardware identifiers.
Document this so app developers can fill in store privacy disclosures.

## Before any release

Independent review of verification, path handling, boot rollback and server
authorization, with tests that feed tampered, replayed and truncated patches.
