# Deploy to a VPS

For an Ubuntu 24.04 or newer server with a public IP. Caddy gets the HTTPS
certificates. Replace `SERVER_IP` below.

The containers have not yet been built or run; only the Dart build step has
been checked, on macOS.

## 1. DNS (Namecheap)

Keep nameservers on **Namecheap BasicDNS**. Delete the redirect and parking
records for `@`, then add:

| Type | Host | Value |
|---|---|---|
| A Record | `@` | `SERVER_IP` |
| A Record | `admin` | `SERVER_IP` |

Do not add AAAA records unless the server's IPv6 is set up.

## 2. Prepare the server

```bash
ssh root@SERVER_IP
```

```bash
apt-get update && apt-get install -y docker.io docker-buildx docker-compose-v2 rsync
```

```bash
ufw allow OpenSSH && ufw allow 80/tcp && ufw allow 443/tcp && ufw --force enable
```

Also open ports 80 and 443 in your provider's firewall, if it has one.

## 3. Upload (from your computer, in the repository root)

```bash
sh server/deploy/upload.sh root@SERVER_IP
```

## 4. Settings and start (on the server)

```bash
cd /opt/airpatch/server/deploy
```

```bash
cp env.example .env && chmod 600 .env && nano .env
```

```bash
docker compose up -d --build
```

## 5. Check

```bash
docker compose ps
```

```bash
docker compose logs --tail 50
```

Open `https://airpatch.dev` and `https://admin.airpatch.dev`. A certificate
error usually means DNS does not point here yet, or ports 80/443 are closed.

## Update

Run the upload again, then on the server:

```bash
cd /opt/airpatch/server/deploy && docker compose up -d --build
```

## Back up

Accounts, keys and patches live in the `airpatch_data` volume. From
`/opt/airpatch/server/deploy`:

```bash
docker compose stop airpatch
```

```bash
docker run --rm -v airpatch_data:/data:ro -v "$PWD":/backup debian:trixie-slim tar czf /backup/airpatch-data.tgz -C /data .
```

```bash
docker compose start airpatch
```

Copy the archive off the server. `docker compose down -v` deletes the data.
