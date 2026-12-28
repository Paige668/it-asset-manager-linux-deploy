#!/usr/bin/env bash
#
# Sets up a fresh Ubuntu 24.04 machine and deploys IT Asset Manager.
# Safe to run again: every step checks or overwrites, nothing is appended.
#
# Usage: sudo /opt/itam/deploy/bootstrap.sh
# Before the first run, copy assets.test.pem, assets.test-key.pem and
# rootCA.pem to the home directory of the "deploy" user.

set -euo pipefail

APP_REPO=https://github.com/Paige668/Asset-Lifestyle-System.git
APP_REF=e31552761831336b29ae2bf2f903f049dedb59c7   # tested version

BASE=/opt/itam
DEPLOY=$BASE/deploy
ENV_FILE=$BASE/.env
WEB_ROOT=/var/www/itam
TLS=/etc/nginx/tls
UPLOADS=/home/deploy
CERTS=(assets.test.pem assets.test-key.pem rootCA.pem)

step() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
as_deploy() { runuser -u deploy -- "$@"; }
compose() { as_deploy docker compose --env-file "$ENV_FILE" -f "$DEPLOY/compose/docker-compose.prod.yml" "$@"; }

# --- 1. Checks: stop before changing anything -------------------------------
step "Checking requirements"
[[ $EUID -eq 0 ]] || die "run this script with sudo"
# shellcheck source=/dev/null
. /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 ]] || die "expected Ubuntu 24.04, found $PRETTY_NAME"
id deploy >/dev/null 2>&1 || die "user 'deploy' does not exist (see cloud-init.yaml.example)"
[[ -s /home/deploy/.ssh/authorized_keys ]] || die "'deploy' has no SSH key; hardening SSH would lock you out"
[[ -f $DEPLOY/compose/docker-compose.prod.yml ]] || die "clone this repository to $DEPLOY first"
for cert in "${CERTS[@]}"; do
  [[ -f $UPLOADS/$cert || -f $TLS/$cert ]] || die "missing $cert: copy it to $UPLOADS"
done

cd "$DEPLOY"   # "deploy" may not be allowed to read the directory we started in

# --- 2. SSH: keys only, no root ---------------------------------------------
step "Hardening SSH"
cat > /etc/ssh/sshd_config.d/00-hardening.conf <<'CONF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
CONF
sshd -t
systemctl restart ssh

# --- 3. Packages ------------------------------------------------------------
step "Installing packages"
export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -o DPkg::Lock::Timeout=300 -qq)       # wait if another apt is running
cloud-init status --wait >/dev/null 2>&1 || true   # let the first boot finish
"${APT[@]}" update
"${APT[@]}" install -y ca-certificates curl git nginx ufw

install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
  > /etc/apt/sources.list.d/docker.list
"${APT[@]}" update
"${APT[@]}" install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
usermod -aG docker deploy
systemctl enable --now docker nginx

# --- 4. Firewall ------------------------------------------------------------
step "Configuring the firewall"
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH      # before "enable", or the SSH connection is lost
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

# --- 5. Application code and password ---------------------------------------
step "Fetching the application"
install -d -o deploy -g deploy "$BASE" "$WEB_ROOT"
if [[ -d $BASE/app/.git ]]; then
  as_deploy git -C "$BASE/app" fetch --quiet origin
else
  as_deploy git clone --quiet "$APP_REPO" "$BASE/app"
fi
as_deploy git -C "$BASE/app" checkout --quiet "$APP_REF"

if [[ ! -s $ENV_FILE ]]; then
  # The password is stored in the database when it is first created, so a new
  # password would not match an existing database.
  if docker volume inspect itam_sqldata >/dev/null 2>&1; then
    die "$ENV_FILE is missing but a database exists; restore the old file"
  fi
  install -o deploy -g deploy -m 600 /dev/null "$ENV_FILE"
  echo "MSSQL_SA_PASSWORD=$(openssl rand -hex 16)Aa1" > "$ENV_FILE"
  echo "Generated a database password in $ENV_FILE"
fi

# --- 6. Build and start -----------------------------------------------------
step "Building the website and the API (15-20 minutes the first time)"
as_deploy docker build --quiet -o "$WEB_ROOT" "$BASE/app/src/Frontend"
compose build --quiet
compose pull --quiet sqlserver

step "Starting the services"
install -m 644 "$DEPLOY"/systemd/itam* /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now itam.service
compose up -d          # applies changes if the stack was already running

# --- 7. nginx and TLS -------------------------------------------------------
step "Configuring nginx"
install -d "$TLS"
for cert in "${CERTS[@]}"; do
  [[ -f $UPLOADS/$cert ]] || continue
  mode=644
  [[ $cert == *-key.pem ]] && mode=600
  install -m "$mode" "$UPLOADS/$cert" "$TLS/$cert"
  rm "$UPLOADS/$cert"  # do not leave a second copy of the key
done
install -m 644 "$DEPLOY/nginx/itam.conf" /etc/nginx/sites-available/itam.conf
ln -sf /etc/nginx/sites-available/itam.conf /etc/nginx/sites-enabled/itam.conf
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx

# --- 8. Verify --------------------------------------------------------------
step "Checking the result"
for attempt in {1..12}; do
  if as_deploy "$DEPLOY/scripts/healthcheck.sh"; then
    systemctl enable --now itam-health.timer
    step "Done. Add this machine's address to /etc/hosts on your computer:"
    echo "$(hostname -I | cut -d' ' -f1) assets.test"
    exit 0
  fi
  echo "Not ready yet (attempt $attempt of 12)"
  sleep 5
done
die "the health check still fails; see 'docker ps -a' and 'journalctl -u itam'"
