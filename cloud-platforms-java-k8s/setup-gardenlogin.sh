#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2024 SAP SE or an SAP affiliate company and Gardener contributors
#
# SPDX-License-Identifier: Apache-2.0
#
# setup-gardenlogin.sh - Configure gardenlogin as a kubectl credential plugin
#
# Usage: ./setup-gardenlogin.sh <path-to-garden-cluster-kubeconfig>

set -euo pipefail

# ── Colours (disabled if no tty) ────────────────────────────────────────────
if [ -t 1 ]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BOLD='\033[1m'; RESET='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BOLD=''; RESET=''
fi

info()    { echo -e "${GREEN}[✓]${RESET} $*"; }
warn()    { echo -e "${YELLOW}[!]${RESET} $*"; }
error()   { echo -e "${RED}[✗]${RESET} $*" >&2; }
header()  { echo -e "\n${BOLD}$*${RESET}"; }
die()     { error "$*"; exit 1; }

# ── Detect OS / home dir ────────────────────────────────────────────────────
case "$(uname -s)" in
  Darwin)  OS=mac ;;
  Linux)   OS=linux ;;
  MINGW*|MSYS*|CYGWIN*) OS=windows ;;
  *)       OS=unknown ;;
esac

# On Git Bash / Windows, HOME may use Windows-style paths — normalise
if [ "$OS" = "windows" ]; then
  GARDEN_DIR="${USERPROFILE}/.garden"
  # Convert to Unix path if needed
  GARDEN_DIR="$(echo "$GARDEN_DIR" | sed 's|\\|/|g' | sed 's|^\([A-Za-z]\):|/\L\1|')"
else
  GARDEN_DIR="${HOME}/.garden"
fi

GARDENLOGIN_CONFIG="${GARDEN_DIR}/gardenlogin.yaml"

# ── Usage ───────────────────────────────────────────────────────────────────
usage() {
  echo "Usage: $0 <path-to-garden-cluster-kubeconfig>"
  echo ""
  echo "  Configures gardenlogin by reading the garden cluster kubeconfig you"
  echo "  downloaded from the Gardener Dashboard (Account page)."
  echo ""
  echo "Example:"
  echo "  $0 ~/Downloads/kubeconfig.yaml"
  exit 1
}

# ── Args ─────────────────────────────────────────────────────────────────────
[ $# -lt 1 ] && usage

GARDEN_KC="$1"

# Expand ~ manually (needed on some Git Bash versions)
GARDEN_KC="${GARDEN_KC/#\~/$HOME}"

[ -f "$GARDEN_KC" ] || die "File not found: $GARDEN_KC"

header "Gardenlogin Setup"
echo "Garden kubeconfig : $GARDEN_KC"
echo "Config destination: $GARDENLOGIN_CONFIG"

# ── Check kubectl is available ───────────────────────────────────────────────
header "Checking prerequisites"
command -v kubectl >/dev/null 2>&1 || die "kubectl not found on PATH. Please install kubectl first."
info "kubectl found"

# ── Check kubectl-gardenlogin is on PATH ─────────────────────────────────────
if command -v kubectl-gardenlogin >/dev/null 2>&1; then
  info "kubectl-gardenlogin found"
else
  if command -v brew >/dev/null 2>&1; then
    die "kubectl-gardenlogin not found. Install it with:\n\n    brew install gardener/tap/gardenlogin\n"
  elif command -v choco >/dev/null 2>&1; then
    die "kubectl-gardenlogin not found. Install it with:\n\n    choco install gardenlogin\n"
  else
    die "kubectl-gardenlogin not found. See: https://github.com/gardener/gardenlogin#installation"
  fi
fi
# ── Check kubectl-oidc-login is on PATH ──────────────────────────────────────
if command -v kubectl-oidc_login >/dev/null 2>&1 || command -v kubectl-oidc-login >/dev/null 2>&1; then
  info "kubectl-oidc-login found"
else
  if command -v brew >/dev/null 2>&1; then
    die "kubectl-oidc-login not found. Install it with:\n\n    brew install kubelogin\n"
  elif command -v choco >/dev/null 2>&1; then
    die "kubectl-oidc-login not found. Install it with:\n\n    choco install kubelogin\n"
  else
    die "kubectl-oidc-login not found. See: https://github.com/int128/kubelogin#setup"
  fi
fi

header "Checking garden kubeconfig"

SERVER=$(grep -m1 '^\s*server:' "$GARDEN_KC" | awk '{print $2}' | tr -d '[:space:]')

if [ -z "$SERVER" ]; then
  SERVER="https://api.canary.gardener.cloud.sap"
  warn "The 'server:' field in the garden kubeconfig is blank — defaulting to $SERVER"

  # Patch the blank server: line in-place (works on mac/linux/git bash)
  if [ "$OS" = "mac" ]; then
    sed -i '' "s|^\(\s*server:\)\s*$|\1 ${SERVER}|" "$GARDEN_KC"
  else
    sed -i "s|^\(\s*server:\)\s*$|\1 ${SERVER}|" "$GARDEN_KC"
  fi
  info "Patched server URL in $GARDEN_KC"
else
  info "Server URL: $SERVER"
fi

# ── Fetch cluster identity from the garden cluster ───────────────────────────
header "Reading cluster identity"
echo "  Connecting to the garden cluster to read its identity..."
echo "  (A browser window may open for OIDC authentication)"
echo ""

KUBECTL_STDERR=$(mktemp)
IDENTITY=$(kubectl --kubeconfig "$GARDEN_KC" \
  get configmap cluster-identity \
  -n kube-system \
  -o jsonpath='{.data.cluster-identity}' 2>"$KUBECTL_STDERR")
KUBECTL_EXIT=$?
KUBECTL_ERR=$(cat "$KUBECTL_STDERR")
rm -f "$KUBECTL_STDERR"

if echo "$KUBECTL_ERR" | grep -q "unknown flag: --oidc-pkce-method"; then
  die "Your kubectl oidc-login plugin is outdated. Please upgrade it:\n\n    kubectl krew upgrade oidc-login\n"
elif echo "$KUBECTL_ERR" | grep -q "context deadline exceeded\|connection timed out\|Client.Timeout exceeded"; then
  die "Could not reach the garden cluster — it may be hibernated.\n  Please wake up the cluster in the Gardener Dashboard and try again."
elif [ $KUBECTL_EXIT -ne 0 ] || [ -z "$IDENTITY" ]; then
  die "Failed to read cluster identity from garden cluster.\n  Error: $KUBECTL_ERR\n\n  Make sure the server URL is correct and you have network access."
fi

info "Cluster identity: $IDENTITY"

# ── Write gardenlogin.yaml ───────────────────────────────────────────────────
header "Writing gardenlogin config"

mkdir -p "$GARDEN_DIR"

# ── Copy garden kubeconfig into ~/.garden/ ───────────────────────────────────
DEST_KC="${GARDEN_DIR}/${IDENTITY}.yaml"

if [ -f "$DEST_KC" ] && [ "$(realpath "$GARDEN_KC" 2>/dev/null || echo "$GARDEN_KC")" != "$(realpath "$DEST_KC" 2>/dev/null || echo "$DEST_KC")" ]; then
  warn "Garden kubeconfig already exists at $DEST_KC"
  read -r -p "  Overwrite? [y/N] " confirm
  if [[ "$confirm" =~ ^[Yy]$ ]]; then
    cp "$GARDEN_KC" "$DEST_KC"
    info "Copied to $DEST_KC"
  else
    info "Keeping existing $DEST_KC"
  fi
elif [ "$(realpath "$GARDEN_KC" 2>/dev/null || echo "$GARDEN_KC")" != "$(realpath "$DEST_KC" 2>/dev/null || echo "$DEST_KC")" ]; then
  cp "$GARDEN_KC" "$DEST_KC"
  info "Copied garden kubeconfig to $DEST_KC"
else
  info "Garden kubeconfig already in place: $DEST_KC"
fi

if [ -f "$GARDENLOGIN_CONFIG" ]; then
  warn "Config already exists at $GARDENLOGIN_CONFIG"
  read -r -p "  Overwrite? [y/N] " confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { echo "Skipped. Existing config unchanged."; exit 0; }
fi

cat > "$GARDENLOGIN_CONFIG" <<EOF
gardens:
- identity: ${IDENTITY}
  kubeconfig: ${DEST_KC}
EOF

info "Written: $GARDENLOGIN_CONFIG"

# ── Next steps ───────────────────────────────────────────────────────────────
header "Setup complete. Next steps:"
echo ""
echo "  1. Go to the Gardener Dashboard and navigate to your project"
echo "  2. Click on your shoot cluster"
echo "  3. Go to the Connect tab and download the shoot kubeconfig"
echo "  4. Save it to ~/.kube/config"
echo "  5. Run:"
echo ""
echo "       kubectl get nodes"
echo ""
echo "  A browser window will open for OIDC authentication."
echo "  After logging in, credentials are cached until the token expires."
echo ""
