# AirPatch server

Website, admin dashboard and patch hosting. All packages are free for now.

| Address | What it is |
|---|---|
| `airpatch.dev` | Accounts, packages, API keys, lifetime keys |
| `admin.airpatch.dev` | Packages, hosted apps, lifetime keys, users |
| `airpatch.dev/api/v1` | Patch uploads (API key) |
| `airpatch.dev/d` | Patch downloads used by apps |

## Run locally

Copy `.env.example` to `.env` and fill it in. Keep values in single quotes, so
characters such as `$` are taken literally. From this folder:

```bash
set -a && . ./.env && set +a && dart run bin/server.dart
```

Open <http://localhost:8080> and <http://admin.localhost:8080>.

## Settings

| Variable | Purpose |
|---|---|
| `AIRPATCH_DOMAIN` | `localhost`, or your domain such as `airpatch.dev` |
| `PORT` | Default 8080 |
| `AIRPATCH_DATA` | Database and hosted files, default `data/` |
| `AIRPATCH_ADMIN_EMAIL`, `AIRPATCH_ADMIN_PASSWORD` | Admin account, 12 characters or more; applied at every start |
| `AIRPATCH_LIFETIME_PASSWORD_1`, `_2` | Passwords for the two lifetime keys; empty disables that key |

Never commit `.env`.

## Publish through the site

1. Sign up, choose a package and create an API key.
2. Build a patch with `airpatch patch ... --out site`.
3. Upload it:

```bash
AIRPATCH_API_KEY=your-key airpatch push --server https://airpatch.dev --dir site --app-id myapp --release 1.0.0+1
```

4. In the app, set `serverUrl: Uri.parse('https://airpatch.dev/d')`.

The first upload claims the app id for your account. Web apps do not use this:
they update by redeploying.

## Lifetime keys

There are two. Each is claimed by the first account that enters its password.
That account can enter the password again to replace its key. Uploads made with
a lifetime key have no package limits. An admin can revoke a lifetime key,
which frees it.

## Deploy

For a VPS with Docker, follow [deploy/README.md](deploy/README.md). By hand:

1. Own the domain, and point `airpatch.dev` and `admin.airpatch.dev` at your
   server.
2. Run this server with `AIRPATCH_DOMAIN=airpatch.dev`. It listens on loopback
   only.
3. Put an HTTPS reverse proxy on the same machine that keeps the `Host` header
   and sets `X-Forwarded-For`. With Caddy:

```
airpatch.dev, admin.airpatch.dev {
    reverse_proxy localhost:8080
}
```

4. Back up the data folder.

`.dev` domains require HTTPS in browsers.

## Not built yet

Email verification, password reset, account deletion, download limits, usage
metering, billing, two-factor sign-in. Rate limits reset when the server
restarts. Run one server process only.
