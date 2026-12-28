# IT Asset Manager on Linux

This repository deploys [IT Asset Manager](https://github.com/Paige668/Asset-Lifestyle-System) (Angular, ASP.NET Core 8, SQL Server 2022) on an Ubuntu 24.04 virtual machine. nginx handles HTTPS and serves the website, Docker Compose runs the API and the database, and systemd starts everything at boot and checks its health every 5 minutes. I first set the machine up by hand; `bootstrap.sh` automates the same steps.

## Architecture

```
Browser ── HTTPS 443 ──► nginx (on the host)
                          ├─ /      → /var/www/itam    Angular static files
                          └─ /api/  → 127.0.0.1:8080   API container
                                                         └─► SQL Server container (no published port)
```

ufw allows ports 22, 80 and 443 only. SSH accepts keys only, and root cannot log in.

## Test results

Measured on 28 and 29 December 2026 on a virtual machine with 4 CPUs and 6 GB of memory.

| Test | Result |
|---|---|
| Reboot the machine | Database and API running again 30 seconds after boot, without manual steps; data kept |
| Stop the API container | The health check fails with `FAIL api` and `OK web`; both are OK after the container is started |
| Connect from another machine | 22, 80 and 443 open; 8080 (API) and 1433 (database) not reachable |
| SSH as root, or without a key | `Permission denied (publickey)` |
| Run `bootstrap.sh` on a second machine (4 GB) | Working deployment in 22.5 minutes, mostly downloads |
| Run `bootstrap.sh` again on that machine | 22 seconds; no container restarted, data unchanged |

[docs/networking.md](docs/networking.md) has the network checks in detail: DNS, listening ports, TLS, and how a published Docker port bypasses ufw.

## Set up a new machine

You need [Multipass](https://canonical.com/multipass), [mkcert](https://github.com/FiloSottile/mkcert) and an SSH key.

**1. Create the virtual machine** (on your computer). Put your public key in a copy of the cloud-init file first:

```bash
cp cloud-init.yaml.example cloud-init.yaml
multipass launch 24.04 --name itam --cpus 4 --memory 6G --disk 30G --cloud-init cloud-init.yaml
multipass info itam
```

On an Intel Mac this image may not boot. I used a slightly modified one; see [docs/intel-mac-boot.md](docs/intel-mac-boot.md).

**2. Create a certificate and copy it to the machine:**

```bash
mkcert -install
mkcert assets.test
cp "$(mkcert -CAROOT)/rootCA.pem" .
scp assets.test.pem assets.test-key.pem rootCA.pem deploy@<VM IP>:
```

Never copy `rootCA-key.pem`: it can sign a certificate for any website your computer visits.

**3. Run the script** (on the virtual machine, `ssh deploy@<VM IP>`):

```bash
sudo install -d -o deploy -g deploy /opt/itam
git clone https://github.com/Paige668/it-asset-manager-linux-deploy.git /opt/itam/deploy
sudo /opt/itam/deploy/bootstrap.sh
```

**4. Add the address to `/etc/hosts`** on your computer (`<VM IP> assets.test`) and open <https://assets.test>.

To remove everything: `multipass delete itam && multipass purge`, then delete the line in `/etc/hosts`.

## Files

| Path | What it does |
|---|---|
| `bootstrap.sh` | Sets up a fresh machine; safe to run again |
| `cloud-init.yaml.example` | Creates the `deploy` user with SSH key login only |
| `compose/docker-compose.prod.yml` | API and SQL Server |
| `nginx/itam.conf` | HTTPS, HTTP redirect, static files and the `/api` proxy |
| `systemd/` | Starts the stack at boot and runs the health check |
| `scripts/healthcheck.sh` | Checks the website and the API, including its database |
| `scripts/ssh-report.sh` | Counts refused SSH logins by address; run it with `sudo`, for example `sudo scripts/ssh-report.sh 24` for the last 24 hours |
| `.env.example` | The one secret the stack needs; `bootstrap.sh` generates it |

## Design decisions

- **The API is published on `127.0.0.1` only.** Docker writes its own firewall rules, so a port published on all interfaces is reachable even when ufw does not allow it. I [tested this](docs/networking.md#7-a-published-docker-port-bypasses-ufw).
- **The API waits for a healthy database.** In a test, the API stopped waiting for SQL Server after about 16 seconds and then returned HTTP 500 until it was restarted.
- **`restart: on-failure` with a systemd unit.** Docker restarts a crashed container; systemd starts the stack at boot.
- **The application version is pinned.** The script checks out one tested commit, so a new machine gets the same version every time.

## Known limitations

- The application has no real authentication: anyone who can reach it can change its data. Run it on a local virtual machine only.
- There are no backups, and a failed health check is only written to the log; nobody is notified.
- The certificate is a local one made with mkcert.
- It needs an x86-64 machine, because Microsoft does not publish an ARM image of SQL Server 2022. It has only been tested on an Intel Mac.
- `deploy` can use `sudo` without a password and is in the `docker` group, so its SSH key gives full control of the machine.
