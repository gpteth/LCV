#!/usr/bin/env bash
set -euo pipefail

echo "[deprecated] use ./keeper/deploy_node_reward.sh (independent keeper project)"
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/keeper/deploy_node_reward.sh" "$@"

# Deploy NodeManager + NodeReward onto an existing FullB2 deployment (Anvil/BSC/etc),
# then wire:
# - AccountManager.setNodeManager(NodeManager)
# - RewardDistributor.setNodeReward(NodeReward)   (delegate 8% node bucket)
# - InteractionContract.setRewardRecorder(NodeReward,true) (allow wallet.recordDappLCV)
#
# Required env:
# - RPC_URL
# - PRIVATE_KEY   (must be owner of AccountManager/RewardDistributor/InteractionContract)
#
# Optional env:
# - DEPLOYMENTS_JSON (default: lcv-vue-frontend/public/deployments.json)
# - SMALL_MAX (default: 10000)
# - SMALL_WEIGHT (default: 1)
# - BIG_MAX (default: 1000)
# - BIG_WEIGHT (default: 10)
# - ENABLE_OWNER_PURCHASE_CALLER (default: true)  # allow owner to call NodeManager.recordPurchase for simulation

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

RPC_URL="${RPC_URL:-}"
PRIVATE_KEY="${PRIVATE_KEY:-}"
DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/lcv-vue-frontend/public/deployments.json}"

SMALL_MAX="${SMALL_MAX:-10000}"
SMALL_WEIGHT="${SMALL_WEIGHT:-1}"
BIG_MAX="${BIG_MAX:-1000}"
BIG_WEIGHT="${BIG_WEIGHT:-10}"
ENABLE_OWNER_PURCHASE_CALLER="${ENABLE_OWNER_PURCHASE_CALLER:-true}"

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
IC="$(py_get InteractionContract)"
RD="$(py_get RewardDistributor)"
LCV="$(py_get LCVToken)"
if [[ "$LCV" == "0x0000000000000000000000000000000000000000" ]]; then
  LCV="$(py_get LCV_TOKEN)"
fi

echo "rpc=$RPC_URL"
echo "owner=$OWNER_ADDR"
echo "deployments=$DEPLOYMENTS_JSON"
echo "AccountManager=$AM"
echo "InteractionContract=$IC"
echo "RewardDistributor=$RD"
echo "LCV=$LCV"

if [[ "$AM" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing AccountManager in deployments json" && exit 1
fi
if [[ "$IC" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing InteractionContract in deployments json" && exit 1
fi
if [[ "$RD" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing RewardDistributor in deployments json" && exit 1
fi
if [[ "$LCV" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Missing LCVToken/LCV_TOKEN in deployments json" && exit 1
fi

deploy_addr_from_forge_create() {
  # reads forge create stdout, prints deployed address
  awk '/Deployed to:/{print $3}' | tail -n 1
}

echo "== Deploy NodeManager =="
NM="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    "src/node/NodeManager.sol:NodeManager" \
    --constructor-args "$AM" "$LCV" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$NM" ]]; then echo "failed to deploy NodeManager" && exit 1; fi
echo "NodeManager=$NM"

echo "== Configure NodeManager configs =="
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$NM" \
  "setNodeConfig(uint8,uint256,uint256)" 0 "$SMALL_MAX" "$SMALL_WEIGHT" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$NM" \
  "setNodeConfig(uint8,uint256,uint256)" 1 "$BIG_MAX" "$BIG_WEIGHT" >/dev/null

if [[ "$ENABLE_OWNER_PURCHASE_CALLER" == "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$NM" \
    "setPurchaseCaller(address,bool)" "$OWNER_ADDR" true >/dev/null || true
fi

echo "== Wire AccountManager.setNodeManager(NodeManager) =="
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$AM" \
  "setNodeManager(address)" "$NM" >/dev/null || true

echo "== Deploy NodeReward =="
NR="$(
  forge create \
    --rpc-url "$RPC_URL" \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    "src/reward/NodeReward.sol:NodeReward" \
    --constructor-args "$OWNER_ADDR" "$LCV" "$RD" "$NM" \
  | deploy_addr_from_forge_create
)"
if [[ -z "$NR" ]]; then echo "failed to deploy NodeReward" && exit 1; fi
echo "NodeReward=$NR"

echo "== Wire RewardDistributor.setNodeReward(NodeReward) =="
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$RD" \
  "setNodeReward(address)" "$NR" >/dev/null

echo "== Allow NodeReward to record DAPP cost in UserWallet (InteractionContract.setRewardRecorder) =="
cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$IC" \
  "setRewardRecorder(address,bool)" "$NR" true >/dev/null

echo "== Update deployments json (NodeManager/NodeReward) =="
python3 - "$DEPLOYMENTS_JSON" "$NM" "$NR" <<'PY'
import json,sys
path=sys.argv[1]
nm=sys.argv[2]
nr=sys.argv[3]
obj=json.load(open(path))
obj["NodeManager"]=nm
obj["NodeReward"]=nr
with open(path,"w") as f:
  json.dump(obj,f,indent=2)
  f.write("\n")
print("updated:", path)
PY

echo "done."


