#!/usr/bin/env bash
set -euo pipefail

# One command to demo dynamic rewards on either 8558 (31337) or 8559 (31338)
# - auto picks correct frontend deployments file
# - copies it to keeper/deployments.local.json (gitignored)
# - runs keeper/demo_generate_rewards.sh which also runs keeper/auto_release_day.sh
#
# Usage:
#   RPC_URL=http://127.0.0.1:8558 ./keeper/run_demo_on_rpc.sh
#   RPC_URL=http://127.0.0.1:8559 ./keeper/run_demo_on_rpc.sh
#
# Optional:
#   DEPLOYMENTS_SRC=/path/to/deployments.json RPC_URL=... ./keeper/run_demo_on_rpc.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

RPC_URL="${RPC_URL:-}"
DEPLOYMENTS_SRC="${DEPLOYMENTS_SRC:-}"
OUT_JSON="$ROOT_DIR/keeper/deployments.local.json"

if [[ -z "$RPC_URL" ]]; then
  echo "Missing RPC_URL (e.g. http://127.0.0.1:8558)"
  exit 1
fi

if [[ -z "$DEPLOYMENTS_SRC" ]]; then
  CHAIN_ID="$(cast chain-id --rpc-url "$RPC_URL" 2>/dev/null || echo "")"
  case "$CHAIN_ID" in
    31337)
      DEPLOYMENTS_SRC="$ROOT_DIR/lcv-vue-frontend/public/deployments.json"
      ;;
    31338)
      DEPLOYMENTS_SRC="$ROOT_DIR/lcv-vue-frontend/public/deployments-8559.json"
      ;;
    *)
      echo "Unknown chainId=$CHAIN_ID. Please set DEPLOYMENTS_SRC manually."
      exit 1
      ;;
  esac
fi

if [[ ! -f "$DEPLOYMENTS_SRC" ]]; then
  echo "deployments src not found: $DEPLOYMENTS_SRC"
  exit 1
fi

cp -f "$DEPLOYMENTS_SRC" "$OUT_JSON"
echo "rpc=$RPC_URL"
echo "deployments src=$DEPLOYMENTS_SRC"
echo "deployments out=$OUT_JSON"

RPC_URL="$RPC_URL" DEPLOYMENTS_JSON="$OUT_JSON" "$ROOT_DIR/keeper/demo_generate_rewards.sh"


