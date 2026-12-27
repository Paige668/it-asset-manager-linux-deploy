# IT Asset Manager on Linux

Configuration for running [IT Asset Manager](https://github.com/Paige668/Asset-Lifestyle-System) (Angular, ASP.NET Core 8, SQL Server 2022) on an Ubuntu 24.04 virtual machine with Docker Compose, nginx and systemd.

**Status: in progress.** The Compose stack, the nginx configuration and the health check have been tested on macOS. The virtual machine, the firewall and the systemd units have not been set up yet.

## Architecture

```
Browser ── HTTPS 443 ──► nginx (on the host)
                          ├─ /      → /var/www/itam    Angular static files
                          └─ /api/  → 127.0.0.1:8080   API container
                                                         └─► SQL Server container (no published port)
```

## Files

| Path | What it does |
|---|---|
| `cloud-init.yaml.example` | Creates the `deploy` user with SSH key login only |
| `compose/docker-compose.prod.yml` | API and SQL Server; the API starts once the database is healthy |
| `nginx/itam.conf` | HTTPS, HTTP redirect, static files and the `/api` proxy |
| `systemd/` | Starts the stack at boot and runs the health check every 5 minutes |
| `scripts/healthcheck.sh` | Checks the website and the API, including its database |
| `.env.example` | The one secret the stack needs |

The Compose file expects the application source in `app/`, next to this repository in `deploy/`.

## Design decisions

- **The API is published on `127.0.0.1` only.** Docker writes its own firewall rules, so a port published on all interfaces can be reachable even when ufw does not allow it.
- **The API waits for a healthy database.** In a test, the API stopped waiting for SQL Server after about 16 seconds and then returned HTTP 500 until it was restarted.
- **`restart: on-failure` with a systemd unit.** Docker restarts a crashed container; systemd starts the stack at boot.

## Known limitations

- The application has no real authentication: anyone who can reach it can change its data. Run it on a local virtual machine only.
- There are no backups, and the certificate is a local one made with mkcert.
