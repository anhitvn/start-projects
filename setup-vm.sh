#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# VM Bootstrap Script for my-room
# Supported OS: Ubuntu (22.04, 24.04, latest) & Debian (12, 13.x)
# Actions:
#   1. System update & upgrade
#   2. Persistent swapfile (RAM <= 4GB: x2, RAM > 4GB: x1.5)
#   3. Docker Engine + Docker Compose plugin (official Docker repo)
# ==============================================================================

FORCE_SWAP=false
for arg in "$@"; do
  case "$arg" in
    --force-swap) FORCE_SWAP=true ;;
    -h|--help)
      echo "Usage: sudo bash $0 [--force-swap]"
      echo "  --force-swap   Recreate /swapfile even if swap is already configured"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

log()  { printf '\033[1;32m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[ERR ]\033[0m %s\n' "$*" >&2; exit 1; }

if [[ "${EUID}" -ne 0 ]]; then
  err "Please run as root (e.g. sudo bash $0)"
fi

if [[ ! -r /etc/os-release ]]; then
  err "Cannot read /etc/os-release"
fi

# shellcheck disable=SC1091
source /etc/os-release

OS_ID="${ID:-}"
CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"

case "$OS_ID" in
  ubuntu|debian)
    [[ -n "$CODENAME" ]] || err "Cannot detect OS codename from /etc/os-release"
    ;;
  *)
    err "Unsupported OS: ${OS_ID:-unknown}. Supported: Ubuntu (22.04, 24.04, latest), Debian (12, 13.x)."
    ;;
esac

log "Detected OS: ${PRETTY_NAME:-$OS_ID} (id=$OS_ID, codename=$CODENAME)"

export DEBIAN_FRONTEND=noninteractive

# ------------------------------------------------------------------------------
# 1. System Update & Upgrade
# ------------------------------------------------------------------------------
log "Updating apt cache and upgrading system packages..."
apt-get update -y
apt-get upgrade -y \
  -o Dpkg::Options::="--force-confdef" \
  -o Dpkg::Options::="--force-confold"
apt-get install -y ca-certificates curl gnupg

# ------------------------------------------------------------------------------
# 2. Swapfile Setup (<= 4GB RAM: x2 | > 4GB RAM: x1.5, persistent in /etc/fstab)
# ------------------------------------------------------------------------------
setup_swap() {
  local mem_kb ram_mb swap_mb swap_file="/swapfile"

  mem_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  [[ -n "$mem_kb" ]] || err "Failed to read MemTotal from /proc/meminfo"

  ram_mb=$(( (mem_kb + 512) / 1024 ))

  if (( ram_mb <= 4096 )); then
    swap_mb=$(( ram_mb * 2 ))
    log "RAM=${ram_mb}MB (<= 4GB) -> target swapfile=${swap_mb}MB (x2)"
  else
    swap_mb=$(( ram_mb * 3 / 2 ))
    log "RAM=${ram_mb}MB (> 4GB) -> target swapfile=${swap_mb}MB (x1.5)"
  fi

  if [[ -f "$swap_file" ]] && [[ "$FORCE_SWAP" == false ]]; then
    warn "$swap_file already exists. Ensuring it is enabled and in /etc/fstab (use --force-swap to recreate)."
    if ! swapon --show=NAME --noheadings | grep -qx "$swap_file"; then
      chmod 600 "$swap_file"
      mkswap "$swap_file" >/dev/null 2>&1 || true
      swapon "$swap_file"
    fi
  else
    if swapon --show=NAME --noheadings | grep -qx "$swap_file"; then
      log "Disabling existing $swap_file..."
      swapoff "$swap_file"
    fi
    rm -f "$swap_file"

    log "Creating $swap_file (${swap_mb}MB)..."
    if ! fallocate -l "${swap_mb}M" "$swap_file" 2>/dev/null; then
      dd if=/dev/zero of="$swap_file" bs=1M count="$swap_mb" status=progress
    fi

    chmod 600 "$swap_file"
    mkswap "$swap_file"
    swapon "$swap_file"
  fi

  if ! grep -qE "^${swap_file}[[:space:]]" /etc/fstab; then
    log "Persisting $swap_file in /etc/fstab..."
    printf '%s none swap sw 0 0\n' "$swap_file" >> /etc/fstab
  else
    log "$swap_file already present in /etc/fstab"
  fi

  cat > /etc/sysctl.d/99-swap.conf <<'EOF'
vm.swappiness=10
vm.vfs_cache_pressure=50
EOF
  sysctl -p /etc/sysctl.d/99-swap.conf >/dev/null 2>&1 || true
}

setup_swap

# ------------------------------------------------------------------------------
# 3. Docker & Docker Compose Plugin
# ------------------------------------------------------------------------------
install_docker() {
  log "Removing conflicting legacy Docker/Podman packages if any..."
  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
      apt-get remove -y "$pkg"
    fi
  done

  log "Adding Docker official GPG key and APT repository..."
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${OS_ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  # Remove legacy .list file if present to avoid duplicate source warnings
  rm -f /etc/apt/sources.list.d/docker.list

  cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/${OS_ID}
Suites: ${CODENAME}
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF

  apt-get update -y
  log "Installing Docker Engine and Docker Compose plugin..."
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

  systemctl enable --now docker

  if [[ -n "${SUDO_USER:-}" ]] && [[ "${SUDO_USER}" != "root" ]]; then
    usermod -aG docker "$SUDO_USER"
    log "Added user '$SUDO_USER' to 'docker' group."
  fi
}

install_docker

# ------------------------------------------------------------------------------
# 4. Cleanup & Summary
# ------------------------------------------------------------------------------
apt-get autoremove -y
apt-get clean

echo
log "=== SETUP COMPLETE ==="
free -h
echo "---"
swapon --show
echo "---"
docker --version
docker compose version

if [[ -n "${SUDO_USER:-}" ]] && [[ "${SUDO_USER}" != "root" ]]; then
  warn "Log out and back in (or run: newgrp docker) for '$SUDO_USER' to use docker without sudo."
fi
