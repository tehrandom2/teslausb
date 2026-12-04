#!/bin/bash -eu

# Install Tailscale (TAILSCALE=true) and keep its state on the writable
# /mutable partition, so the node key and login survive the read-only root
# and reboots. This only installs and starts tailscaled: the device joins a
# tailnet when someone runs "sudo tailscale up" once and approves the login
# link. No auth key, funnel, serve, subnet routes or exit node are set up.

function log_progress () {
  if declare -F setup_progress > /dev/null
  then
    setup_progress "configure-tailscale: $*"
    return
  fi
  echo "configure-tailscale: $*"
}

if [ "${TAILSCALE:-false}" != "true" ]
then
  log_progress "TAILSCALE is not true, skipping"
  exit 0
fi

STATE_DIR=/mutable/var/lib/tailscale
CACHE_DIR=/mutable/var/cache/tailscale
DROPIN_DIR=/etc/systemd/system/tailscaled.service.d

if ! findmnt --mountpoint /mutable > /dev/null
then
  log_progress "Mounting the mutable partition..."
  mount /mutable
fi

if ! command -v tailscaled > /dev/null
then
  log_progress "Adding the Tailscale package repository"
  # shellcheck disable=SC1091
  distro_id=$(. /etc/os-release && echo "$ID")
  # shellcheck disable=SC1091
  codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
  # Raspberry Pi OS reports ID=raspbian on 32-bit and ID=debian on 64-bit;
  # Tailscale publishes a repository for both.
  case "$distro_id" in
    raspbian|debian|ubuntu) ;;
    *) distro_id=debian ;;
  esac
  curl -fsSL "https://pkgs.tailscale.com/stable/${distro_id}/${codename}.noarmor.gpg" -o /usr/share/keyrings/tailscale-archive-keyring.gpg
  curl -fsSL "https://pkgs.tailscale.com/stable/${distro_id}/${codename}.tailscale-keyring.list" -o /etc/apt/sources.list.d/tailscale.list
  apt-get update
  log_progress "Installing tailscale"
  DEBIAN_FRONTEND=noninteractive apt-get -y install tailscale
else
  log_progress "tailscale already installed"
fi

mkdir -p "$STATE_DIR" "$CACHE_DIR"
chmod 700 "$STATE_DIR"
chmod 750 "$CACHE_DIR"

# Move any state left on the root partition (from an earlier install or a
# first start before this ran) to /mutable.
if [ -f /var/lib/tailscale/tailscaled.state ] && [ ! -f "$STATE_DIR/tailscaled.state" ]
then
  log_progress "Moving existing tailscale state to $STATE_DIR"
  cp -a /var/lib/tailscale/. "$STATE_DIR/"
fi

mkdir -p "$DROPIN_DIR"
cat > "$DROPIN_DIR/teslausb-mutable.conf" <<EOF
# Written by teslausb setup (configure-tailscale.sh).
# The root partition is read-only, so keep tailscale's state on /mutable.
[Unit]
RequiresMountsFor=/mutable

[Service]
# StateDirectory/CacheDirectory would make systemd create directories on
# the read-only root; the state lives on /mutable instead.
StateDirectory=
CacheDirectory=
# tailscaled picks its log and cache folders from these; without them it
# falls back to /var/lib/tailscale or /root/.cache, both read-only.
Environment=STATE_DIRECTORY=$STATE_DIR
Environment=XDG_CACHE_HOME=$CACHE_DIR
ExecStart=
ExecStart=/usr/sbin/tailscaled --state=$STATE_DIR/tailscaled.state --statedir=$STATE_DIR --socket=/run/tailscale/tailscaled.sock --port=\${PORT} \$FLAGS
EOF

systemctl daemon-reload
systemctl enable tailscaled
if ! systemctl restart tailscaled
then
  log_progress "WARNING: tailscaled did not start; it will be retried at boot"
fi

log_progress "Tailscale installed. Run 'sudo tailscale up --accept-dns=false' once and open the link it prints to join your tailnet."
