#!/usr/bin/env bash
set -euo pipefail

# Deploy "node shop" contracts onto an existing FullB2 deployment (Anvil/BSC/etc),
# then write addresses into deployments json for frontend usage.
#
# This script deploys (local dev / Anvil friendly):
# - Mock USDT (MockERC20)
# - Mock WETH (MockERC20)
# - MockRouterLike (1:1 swap, required by BuyNode/ThreeBuyNode exchange loop)
# - MockDeBoxShares (for ThreeBuyNode 5% donation)
# - BuyNode
# - ThreeBuyNode
#
# And wires:
# - BuyNode.changeVaults / ThreeBuyNode.changeVaults
# - NodeManager.setPurchaseCaller(buyNode,true) / setPurchaseCaller(threeBuyNode,true)
#
# Required env:
# - RPC_URL
# - PRIVATE_KEY   (must be owner of NodeManager; usually the system OWNER)
#
# Optional env:
# - DEPLOYMENTS_JSON (default: ./deployments.local.json)
# - VAULTS (comma-separated addresses; default: two anvil addresses)
# - SEED_ROUTER (default: true)  # mint USDT/WETH to router so exchange loop won't fail
#
# Output keys written to deployments json:
# - USDT, WETH, MockRouterLike, DeBoxShares, BuyNode, ThreeBuyNode

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

RPC_URL="${RPC_URL:-}"
PRIVATE_KEY="${PRIVATE_KEY:-}"
DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/deployments.local.json}"

# default vaults: anvil A3/A4 (safe for local)
DEFAULT_VAULTS="0x90F79bf6EB2c4f870365E785982E1f101E93b906,0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65"
VAULTS="${VAULTS:-$DEFAULT_VAULTS}"
SEED_ROUTER="${SEED_ROUTER:-true}"

if [[ -z "$RPC_URL" ]]; then echo "Missing RPC_URL" && exit 1; fi
if [[ -z "$PRIVATE_KEY" ]]; then echo "Missing PRIVATE_KEY" && exit 1; fi
if [[ ! -f "$DEPLOYMENTS_JSON" ]]; then echo "deployments json not found: $DEPLOYMENTS_JSON" && exit 1; fi

py_get() {
  python3 - "$DEPLOYMENTS_JSON" "$1" <<'PY'
import json,sys
obj=json.load(open(sys.argv[1]))
key=sys.argv[2]
print(obj.get(key,"") or "0x0000000000000000000000000000000000000000")
PY
}

OWNER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY")"
AM="$(py_get AccountManager)"
NM="$(py_get NodeManager)"

echo "rpc=$RPC_URL"
echo "owner=$OWNER_ADDR"
echo "deployments=$DEPLOYMENTS_JSON"
echo "AccountManager=$AM"
echo "NodeManager=$NM"
echo "vaults=$VAULTS"

if [[ "$AM" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing AccountManager in deployments json" && exit 1
fi
if [[ "$NM" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing NodeManager in deployments json (run deploy_node_reward.sh first)" && exit 1
fi

deploy_addr_from_forge_create() {
  awk '/Deployed to:/{print $3}' | tail -n 1
}

echo "== Deploy Mock USDT =="
USDT="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "test/mocks/MockERC20.sol:MockERC20" \
    --constructor-args "USDT" "USDT" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$USDT" ]]; then echo "failed to deploy USDT" && exit 1; fi
echo "USDT=$USDT"

echo "== Deploy Mock WETH =="
WETH="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "test/mocks/MockERC20.sol:MockERC20" \
    --constructor-args "WETH" "WETH" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$WETH" ]]; then echo "failed to deploy WETH" && exit 1; fi
echo "WETH=$WETH"

echo "== Deploy MockRouterLike =="
ROUTER="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "test/mocks/MockRouterLike.sol:MockRouterLike" \
    --constructor-args "$WETH" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$ROUTER" ]]; then echo "failed to deploy MockRouterLike" && exit 1; fi
echo "MockRouterLike=$ROUTER"

echo "== Deploy MockDeBoxShares =="
DEBOX="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "test/mocks/MockDeBoxShares.sol:MockDeBoxShares" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$DEBOX" ]]; then echo "failed to deploy DeBoxShares" && exit 1; fi
echo "DeBoxShares=$DEBOX"

if [[ "$SEED_ROUTER" == "true" ]]; then
  echo "== Seed router balances for swap loop (mint USDT/WETH to router) =="
  # seed 1,000,000 tokens (18 decimals) for both, so buy flows won't fail
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$USDT" "mint(address,uint256)" "$ROUTER" 1000000000000000000000000 >/dev/null
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$WETH" "mint(address,uint256)" "$ROUTER" 1000000000000000000000000 >/dev/null
fi

echo "== Deploy BuyNode =="
BUY_NODE="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "src/node/BuyNode.sol:BuyNode" \
    --constructor-args "$USDT" "$AM" "$NM" "$ROUTER" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$BUY_NODE" ]]; then echo "failed to deploy BuyNode" && exit 1; fi
echo "BuyNode=$BUY_NODE"

echo "== Deploy ThreeBuyNode =="
THREE_BUY_NODE="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    "src/node/ThreeBuyNode.sol:ThreeBuyNode" \
    --constructor-args "$AM" "$NM" "$USDT" "$ROUTER" "$DEBOX" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$THREE_BUY_NODE" ]]; then echo "failed to deploy ThreeBuyNode" && exit 1; fi
echo "ThreeBuyNode=$THREE_BUY_NODE"

echo "== Configure vaults (BuyNode / ThreeBuyNode) =="
VAULTS_ARG="$(
  python3 - "$VAULTS" <<'PY'
import sys
vs=[v.strip() for v in sys.argv[1].split(",") if v.strip()]
if not vs:
  raise SystemExit("no vaults")
# cast 对 address[] 参数的解析更稳定的格式是：[0x..,0x..]（不要空格/不要引号）
print("[" + ",".join(vs) + "]")
PY
)"
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$BUY_NODE" "changeVaults(address[])" "$VAULTS_ARG" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$THREE_BUY_NODE" "changeVaults(address[])" "$VAULTS_ARG" >/dev/null

echo "== Wire NodeManager purchase callers =="
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$NM" "setPurchaseCaller(address,bool)" "$BUY_NODE" true >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$NM" "setPurchaseCaller(address,bool)" "$THREE_BUY_NODE" true >/dev/null

echo "== Update deployments json (node shop addresses) =="
python3 - "$DEPLOYMENTS_JSON" "$USDT" "$WETH" "$ROUTER" "$DEBOX" "$BUY_NODE" "$THREE_BUY_NODE" <<'PY'
import json,sys
path,usdt,weth,router,debox,buy,tbuy = sys.argv[1:]
obj=json.load(open(path))
obj["USDT"]=usdt
obj["WETH"]=weth
obj["MockRouterLike"]=router
obj["DeBoxShares"]=debox
obj["BuyNode"]=buy
obj["ThreeBuyNode"]=tbuy
with open(path,"w") as f:
  json.dump(obj,f,indent=2,ensure_ascii=False)
  f.write("\n")
print("updated:", path)
PY

echo "done."


