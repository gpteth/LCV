#!/usr/bin/env bash
set -euo pipefail

# Demo: generate non-zero dynamic rewards on Anvil
#
# Required:
# - RPC_URL (default: http://127.0.0.1:8558)
# - DEPLOYMENTS_JSON (default: ./deployments.local.json)
#
# Uses anvil default owner PK0 for admin calls.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RPC_URL="${RPC_URL:-http://127.0.0.1:8558}"
DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/deployments.local.json}"

PK0="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
PK1="0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d"
PK2="0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a"
PK3="0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6"
PK4="0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a"

A1="0x70997970C51812dc3A010C7d01b50e0d17dc79C8"
A2="0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC"
LEG="0x90F79bf6EB2c4f870365E785982E1f101E93b906" # 备用：作为 A1 的第二条直推腿，保证 smallArea>0
ACT="0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65" # 活动用户：用它来下单+复投，产生当天 activityU（并把推荐奖励/小区业绩都挂到 A1）

get() {
  python3 - <<PY
import json
obj=json.load(open("$DEPLOYMENTS_JSON"))
print(obj.get("$1","0x0000000000000000000000000000000000000000"))
PY
}

mul_u256() {
  python3 - <<PY
print(int("$1")*int("$2"))
PY
}

AM="$(get AccountManager)"
BC="$(get BondCore)"
OR="$(get PriceOracle)"
IC="$(get InteractionContract)"
EPH="$(get EPHToken)"
NM="$(get NodeManager)"
NR="$(get NodeReward)"

echo "rpc=$RPC_URL"
echo "deployments=$DEPLOYMENTS_JSON"

echo "== Ensure A1 / LEG registered (LEG referrer=A1 to build 2 legs for smallArea) =="
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$A1")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK1" "$AM" "register(address)(address)" 0x0000000000000000000000000000000000000000 >/dev/null
fi
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$A2")" != "true" ]]; then
  # A2 只是用来做大节点示例；推荐关系不强制
  cast send --rpc-url "$RPC_URL" --private-key "$PK2" "$AM" "register(address)(address)" 0x0000000000000000000000000000000000000000 >/dev/null
fi
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$LEG")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK3" "$AM" "register(address)(address)" "$A1" >/dev/null
fi

echo "== (Optional) Record node shares: A1 small=1, A2 big=1 =="
if [[ "$NM" != "0x0000000000000000000000000000000000000000" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$NM" "recordPurchase(address,uint8,uint256)" "$A1" 0 1 >/dev/null || true
  cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$NM" "recordPurchase(address,uint8,uint256)" "$A2" 1 1 >/dev/null || true
else
  echo "skip: NodeManager missing"
fi

echo "== Use ACT to create bond + reinvest once (ACT referrer=A1) =="
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$ACT")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK4" "$AM" "register(address)(address)" "$A1" >/dev/null
fi

AMT_U="300000000000000000000"
EPH_NEED="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$AMT_U" | tail -n1 | awk '{print $1}')"
TOPUP="$(mul_u256 "$EPH_NEED" 5)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$ACT" "$TOPUP" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PK4" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP" >/dev/null

# 额外：让 A1 自己也持有 activeTotal（否则等级加成=0，PerformanceReward 不会给他分配）
EPH_NEED_A1="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$AMT_U" | tail -n1 | awk '{print $1}')"
TOPUP_A1="$(mul_u256 "$EPH_NEED_A1" 3)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$A1" "$TOPUP_A1" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PK1" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP_A1" >/dev/null
set +e
cast send --rpc-url "$RPC_URL" --private-key "$PK1" "$BC" "createBond(uint8,uint256,bool)" 1 "$AMT_U" false >/dev/null 2>/dev/null
set -e

# 额外：给 LEG 也下 1 单，确保 A1 的两条腿（ACT + LEG）都有 activeTotal，smallArea>0
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$LEG")" == "true" ]]; then
  EPH_NEED_LEG="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$AMT_U" | tail -n1 | awk '{print $1}')"
  TOPUP_LEG="$(mul_u256 "$EPH_NEED_LEG" 3)"
  cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$LEG" "$TOPUP_LEG" >/dev/null
  cast send --rpc-url "$RPC_URL" --private-key "$PK3" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP_LEG" >/dev/null
  set +e
  cast send --rpc-url "$RPC_URL" --private-key "$PK3" "$BC" "createBond(uint8,uint256,bool)" 1 "$AMT_U" false >/dev/null 2>/dev/null
  set -e
fi

set +e
cast send --rpc-url "$RPC_URL" --private-key "$PK4" "$BC" "createBond(uint8,uint256,bool)" 1 "$AMT_U" false >/dev/null 2>/dev/null
set -e

AFTER_IDS="$(cast call --rpc-url "$RPC_URL" "$BC" "getActiveBonds(address)(uint256[])" "$ACT" 2>/dev/null || true)"
BID="$(python3 - <<PY
import re
nums=[int(x) for x in re.findall(r'\\d+', """$AFTER_IDS""")]
print(max(nums) if nums else "")
PY
)"
if [[ -z "$BID" ]]; then echo "ACT has no active bonds" && exit 1; fi

for _ in 1 2 3 4 5; do
  OUT="$(cast call --rpc-url "$RPC_URL" "$BC" "canReinvest(uint256)(bool,uint256,uint256)" "$BID" 2>/dev/null)"
  OK="$(printf "%s\n" "$OUT" | sed -n '1p' | awk '{print $1}')"
  if [[ "$OK" == "true" ]]; then break; fi
  cast rpc --rpc-url "$RPC_URL" evm_increaseTime 864010 >/dev/null
  cast rpc --rpc-url "$RPC_URL" evm_mine >/dev/null
done

OUT="$(cast call --rpc-url "$RPC_URL" "$BC" "canReinvest(uint256)(bool,uint256,uint256)" "$BID" 2>/dev/null)"
OK="$(printf "%s\n" "$OUT" | sed -n '1p' | awk '{print $1}')"
REU="$(printf "%s\n" "$OUT" | sed -n '2p' | awk '{print $1}')"
if [[ "$OK" != "true" ]]; then echo "cannot reinvest" && exit 1; fi

EPH_REINV="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$REU" | tail -n1 | awk '{print $1}')"
TOPUP2="$(mul_u256 "$EPH_REINV" 5)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$ACT" "$TOPUP2" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PK4" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP2" >/dev/null
cast send --rpc-url "$RPC_URL" --private-key "$PK4" "$BC" "reinvest(uint256,bool)" "$BID" false >/dev/null

DAY_REC="$(cast call --rpc-url "$RPC_URL" "$IC" "currentDay()(uint256)" | tail -n1 | awk '{print $1}')"
echo "reinvestDay=$DAY_REC"

echo "== Move to T+1 and run keeper for that day =="
NOW_TS="$(cast block latest --rpc-url "$RPC_URL" --json | python3 -c 'import json,sys;print(int(json.load(sys.stdin)["timestamp"],16))')"
TARGET_TS="$(( (DAY_REC + 1) * 86400 + 60 ))"
if [[ "$TARGET_TS" -gt "$NOW_TS" ]]; then
  cast rpc --rpc-url "$RPC_URL" evm_increaseTime "$(( TARGET_TS - NOW_TS ))" >/dev/null
  cast rpc --rpc-url "$RPC_URL" evm_mine >/dev/null
fi

# demo safety: top up some LCV to pass redemption if local liquidity is insufficient
LCV="$(get LCVToken)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$LCV" "transfer(address,uint256)(bool)" "$IC" 1000000000000000000000 >/dev/null || true

RPC_URL="$RPC_URL" PRIVATE_KEY="$PK0" DAY="$DAY_REC" RELEASE_BACK_DAYS=7 "$ROOT_DIR/keeper/auto_release_day.sh"

if [[ "$NR" != "0x0000000000000000000000000000000000000000" ]]; then
  echo "== Verify NodeReward totals for A1/A2 (claimed+pending) =="
  W1="$(cast call --rpc-url "$RPC_URL" "$AM" "getWallet(address)(address)" "$A1" | tail -n1 | awk '{print $1}')"
  W2="$(cast call --rpc-url "$RPC_URL" "$AM" "getWallet(address)(address)" "$A2" | tail -n1 | awk '{print $1}')"

  CS1="$(cast call --rpc-url "$RPC_URL" "$NR" "claimedAmount(uint256,uint8,address)(uint256)" "$DAY_REC" 0 "$W1" | tail -n1 | awk '{print $1}')"
  PS1="$(cast call --rpc-url "$RPC_URL" "$NR" "pending(uint256,uint8,address)(uint256)" "$DAY_REC" 0 "$W1" | tail -n1 | awk '{print $1}')"
  CB2="$(cast call --rpc-url "$RPC_URL" "$NR" "claimedAmount(uint256,uint8,address)(uint256)" "$DAY_REC" 1 "$W2" | tail -n1 | awk '{print $1}')"
  PB2="$(cast call --rpc-url "$RPC_URL" "$NR" "pending(uint256,uint8,address)(uint256)" "$DAY_REC" 1 "$W2" | tail -n1 | awk '{print $1}')"

  echo "A1(small) wallet=$W1 claimed=$CS1 pending=$PS1 total=$((CS1+PS1))"
  echo "A2(big)   wallet=$W2 claimed=$CB2 pending=$PB2 total=$((CB2+PB2))"
else
  echo "skip: NodeReward missing"
fi

echo "done."


