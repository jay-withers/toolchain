#!/usr/bin/env bash
set -euo pipefail

SUDO=""
[[ "$(id -u)" != "0" ]] && SUDO="sudo"

# Signing keys are checked before apt trusts them.
# (Named without "KEY": gitleaks reads any *KEY* assignment as a secret.)
MISE_SIGNER_FPR="24853EC9F655CE80B48E6C3A8B81C9D17413A06D"
PGDG_ASC_SHA256="0144068502a1eddd2a0280ede10ef607d1ec592ce819940991203941564e8e76"
# Newer than Ubuntu's 16: an older client mis-renders \d against newer servers.
PGDG_CLIENT_MAJOR="18"
# ble.sh publishes no checksum file, so it is pinned to a hand-maintained digest.
BLESH_URL="https://github.com/akinomyoga/ble.sh/releases/download/v0.4.0-devel3/ble-0.4.0-devel3.tar.xz"
BLESH_SHA256="c8612ee612bc6b10dbfd6e85c6cbdfd7caf152a12d1f9de22ea0a9d735b3080c"

echo "==> Installing apt prerequisites"
$SUDO apt-get update -qq
# bubblewrap and socat for Claude Code's sandbox; libicu74 for pwsh.
$SUDO apt-get install -y -qq build-essential ca-certificates curl git gpg unzip xz-utils libicu74 bubblewrap socat

echo "==> Installing Chromium's system libraries (Playwright browser tests)"
# Playwright's Chromium links these; mise can't provide shared libraries. Re-check
# on a Playwright minor bump (`playwright install-deps --dry-run chromium`).
$SUDO apt-get install -y -qq libasound2t64 libatk-bridge2.0-0t64 libatk1.0-0t64 \
  libatspi2.0-0t64 libcairo2 libcups2t64 libdbus-1-3 libdrm2 libgbm1 \
  libglib2.0-0t64 libnspr4 libnss3 libpango-1.0-0 libx11-6 libxcb1 \
  libxcomposite1 libxdamage1 libxext6 libxfixes3 libxkbcommon0 libxrandr2
$SUDO install -dm 755 /etc/apt/keyrings
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"
ARCH="$(dpkg --print-architecture)"

echo "==> Adding the mise apt repository"
tmp="$(mktemp -d)"
curl -fsSL https://mise.jdx.dev/gpg-key.pub -o "$tmp/mise.pub"
if ! gpg --show-keys --with-colons "$tmp/mise.pub" 2>/dev/null | grep -q "^fpr:*:${MISE_SIGNER_FPR}:"; then
  echo "  FAIL: mise signing key fingerprint is not ${MISE_SIGNER_FPR}"
  exit 1
fi
gpg --dearmor < "$tmp/mise.pub" | $SUDO tee /etc/apt/keyrings/mise-archive-keyring.gpg >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.gpg arch=${ARCH}] https://mise.jdx.dev/deb stable main" |
  $SUDO tee /etc/apt/sources.list.d/mise.list >/dev/null

echo "==> Adding the PostgreSQL apt repository (psql ${PGDG_CLIENT_MAJOR})"
curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc -o "$tmp/pgdg.asc"
if [[ "$(sha256sum "$tmp/pgdg.asc" | awk '{print $1}')" != "$PGDG_ASC_SHA256" ]]; then
  echo "  FAIL: PostgreSQL signing key digest changed"
  exit 1
fi
gpg --dearmor < "$tmp/pgdg.asc" | $SUDO tee /etc/apt/keyrings/pgdg.gpg >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/pgdg.gpg] https://apt.postgresql.org/pub/repos/apt ${CODENAME}-pgdg main" |
  $SUDO tee /etc/apt/sources.list.d/pgdg.list >/dev/null
rm -rf "$tmp"

$SUDO apt-get update -qq
$SUDO apt-get install -y -qq mise "postgresql-client-${PGDG_CLIENT_MAJOR}" \
  zsh zsh-autosuggestions zsh-syntax-highlighting

echo "==> Installing ble.sh (bash autosuggestions)"
# Its own directory, so a ble.sh you installed yourself is never touched. Only
# reinstalled when the pin changes: replacing it under a running shell breaks it.
BLESH_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/toolchain/blesh"
if [[ "$(cat "$BLESH_DIR/.toolchain-sha256" 2>/dev/null)" == "$BLESH_SHA256" ]]; then
  echo "  already installed: $BLESH_DIR/ble.sh"
else
  tmp="$(mktemp -d)"
  curl -fsSL "$BLESH_URL" -o "$tmp/blesh.tar.xz"
  if [[ "$(sha256sum "$tmp/blesh.tar.xz" | awk '{print $1}')" != "$BLESH_SHA256" ]]; then
    echo "  FAIL: ble.sh tarball digest is not ${BLESH_SHA256}"
    exit 1
  fi
  rm -rf "$BLESH_DIR"
  mkdir -p "$BLESH_DIR"
  tar -xJ -C "$BLESH_DIR" --strip-components=1 -f "$tmp/blesh.tar.xz"
  rm -rf "$tmp"
  test -f "$BLESH_DIR/ble.sh"
  echo "$BLESH_SHA256" > "$BLESH_DIR/.toolchain-sha256"
  echo "  ok: $BLESH_DIR/ble.sh"
fi
