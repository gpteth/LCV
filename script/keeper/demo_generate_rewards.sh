#!/usr/bin/env bash
set -euo pipefail

echo "[deprecated] use ./keeper/demo_generate_rewards.sh (independent keeper project)"
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/keeper/demo_generate_rewards.sh" "$@"

# Demo: generate non-zero dynamic rewards on Anvil
#
# What it does:
# - Ensure A1/A2 registered; record node shares: A1 small=1, A2 big=1
# - Impersonate U(0xa0Ee...) to create a bond, advance 10 days, reinvest once
# - Advance to T+1, run keeper auto_release_day.sh for the reinvest day
# - Print NodeReward claimed+pending totals for A1/A2 wallets
#
# Required env:
# - RPC_URL (default: http://127.0.0.1:8558)
# - DEPLOYMENTS_JSON (default: lcv-vue-frontend/public/deployments.json)
#
# Uses anvil default owner PK0 for admin calls.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RPC_URL="${RPC_URL:-http://127.0.0.1:8558}"
DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/lcv-vue-frontend/public/deployments.json}"

PK0="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
PK1="0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d"
PK2="0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a"

A1="0x70997970C51812dc3A010C7d01b50e0d17dc79C8" # small node holder
A2="0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC" # big node holder
U="0xa0Ee7A142d267C1f36714E4a8F75612F20a79720"  # reinvest trigger user

get() {
  python3 - <<PY
import json
obj=json.load(open("$DEPLOYMENTS_JSON"))
print(obj.get("$1","0x0000000000000000000000000000000000000000"))
PY
}

pure_field() { tail -n 1 | awk '{print $1}'; }
pure_u256() { pure_field; }
pure_addr() { pure_field; }
pure_bool() { pure_field; }

parse_can_reinvest() {
  # legacy (unused): left for debugging
  python3 - <<'PY'
import re,sys
s=sys.stdin.read()
m=re.search(r'(true|false)', s)
nums=[int(x) for x in re.findall(r'\d+', s)]
ok=m.group(1) if m else "false"
reinvest=nums[0] if len(nums)>0 else 0
stage=nums[1] if len(nums)>1 else 0
print(ok, reinvest, stage)
PY
}

mul_u256() {
  # mul_u256 <a> <b>
  python3 - <<PY
print(int("$1")*int("$2"))
PY
}

AM="$(get AccountManager)"
BC="$(get BondCore)"
OR="$(get PriceOracle)"
IC="$(get InteractionContract)"
RD="$(get RewardDistributor)"
EPH="$(get EPHToken)"
NM="$(get NodeManager)"
NR="$(get NodeReward)"

echo "rpc=$RPC_URL"
echo "deployments=$DEPLOYMENTS_JSON"
echo "AM=$AM"
echo "BC=$BC"
echo "OR=$OR"
echo "IC=$IC"
echo "RD=$RD"
echo "EPH=$EPH"
echo "NM=$NM"
echo "NR=$NR"

echo "== Ensure A1/A2 registered =="
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$A1")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK1" "$AM" "register(address)(address)" 0x0000000000000000000000000000000000000000 >/dev/null
fi
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$A2")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --private-key "$PK2" "$AM" "register(address)(address)" 0x0000000000000000000000000000000000000000 >/dev/null
fi

echo "== Record node shares: A1 small=1, A2 big=1 =="
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$NM" "recordPurchase(address,uint8,uint256)" "$A1" 0 1 >/dev/null || true
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$NM" "recordPurchase(address,uint8,uint256)" "$A2" 1 1 >/dev/null || true
echo -n "holdersCount="; cast call --rpc-url "$RPC_URL" "$NM" "holdersCount()(uint256)" 2>/dev/null | pure_u256

echo "== Impersonate U and ensure registered + funded =="
cast rpc --rpc-url "$RPC_URL" anvil_setBalance "$U" 0x3635C9ADC5DEA00000 >/dev/null || true  # 1000 ETH
cast rpc --rpc-url "$RPC_URL" anvil_impersonateAccount "$U" >/dev/null || true
if [[ "$(cast call --rpc-url "$RPC_URL" "$AM" "isRegistered(address)(bool)" "$U")" != "true" ]]; then
  cast send --rpc-url "$RPC_URL" --unlocked --from "$U" "$AM" "register(address)(address)" 0x0000000000000000000000000000000000000000 >/dev/null
fi

echo "== Pick a bondId for U (prefer create new; fallback to existing active) =="
ACTIVE_IDS="$(cast call --rpc-url "$RPC_URL" "$BC" "getActiveBonds(address)(uint256[])" "$U" 2>/dev/null || true)"

AMT_U="300000000000000000000" # 300e18
EPH_NEED="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$AMT_U" 2>/dev/null | pure_u256)"
TOPUP="$(mul_u256 "$EPH_NEED" 5)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$U" "$TOPUP" >/dev/null
cast send --rpc-url "$RPC_URL" --unlocked --from "$U" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP" >/dev/null

set +e
cast send --rpc-url "$RPC_URL" --unlocked --from "$U" "$BC" "createBond(uint8,uint256,bool)" 1 "$AMT_U" false >/dev/null 2>/dev/null
rc=$?
set -e

AFTER_IDS="$(cast call --rpc-url "$RPC_URL" "$BC" "getActiveBonds(address)(uint256[])" "$U" 2>/dev/null || true)"

pick_max_id() {
  python3 - <<PY
import re
s="""$1"""
nums=[int(x) for x in re.findall(r'\\d+', s)]
print(max(nums) if nums else "")
PY
}

if [[ $rc -eq 0 ]]; then
  BID="$(pick_max_id "$AFTER_IDS")"
  echo "created new bond, bondId=$BID"
else
  BID="$(pick_max_id "$AFTER_IDS")"
  echo "createBond skipped (maybe too many active/cooldown). use existing bondId=$BID"
fi
if [[ -z "$BID" ]]; then
  echo "U has no active bonds to reinvest; abort" && exit 1
fi

echo "== Advance time until canReinvest(bondId) becomes true, then reinvest once =="
for _ in 1 2 3 4 5; do
  OUT_CAN="$(cast call --rpc-url "$RPC_URL" "$BC" "canReinvest(uint256)(bool,uint256,uint256)" "$BID" 2>/dev/null)"
  OK="$(printf "%s\n" "$OUT_CAN" | sed -n '1p' | awk '{print $1}')"
  if [[ "$OK" == "true" ]]; then
    break
  fi
  cast rpc --rpc-url "$RPC_URL" evm_increaseTime 864010 >/dev/null
  cast rpc --rpc-url "$RPC_URL" evm_mine >/dev/null
done

OUT_CAN="$(cast call --rpc-url "$RPC_URL" "$BC" "canReinvest(uint256)(bool,uint256,uint256)" "$BID" 2>/dev/null)"
OK="$(printf "%s\n" "$OUT_CAN" | sed -n '1p' | awk '{print $1}')"
REU="$(printf "%s\n" "$OUT_CAN" | sed -n '2p' | awk '{print $1}')"
STG="$(printf "%s\n" "$OUT_CAN" | sed -n '3p' | awk '{print $1}')"
echo "canReinvest ok=$OK reinvestU=$REU stage=$STG"
if [[ "$OK" != "true" ]]; then
  echo "cannot reinvest yet; abort" && exit 1
fi

EPH_REINV="$(cast call --rpc-url "$RPC_URL" "$OR" "getEPHAmountForU(uint256)(uint256)" "$REU" 2>/dev/null | pure_u256)"
TOPUP2="$(mul_u256 "$EPH_REINV" 5)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$EPH" "transfer(address,uint256)(bool)" "$U" "$TOPUP2" >/dev/null
cast send --rpc-url "$RPC_URL" --unlocked --from "$U" "$EPH" "approve(address,uint256)(bool)" "$BC" "$TOPUP2" >/dev/null
cast send --rpc-url "$RPC_URL" --unlocked --from "$U" "$BC" "reinvest(uint256,bool)" "$BID" false >/dev/null

DAY_REC="$(cast call --rpc-url "$RPC_URL" "$IC" "currentDay()(uint256)" 2>/dev/null | pure_u256)"
echo "reinvestDay=$DAY_REC"

echo "== Move to T+1 and run keeper for that day =="
NOW_TS="$(cast block latest --rpc-url "$RPC_URL" --json | python3 -c 'import json,sys;print(int(json.load(sys.stdin)["timestamp"],16))')"
TARGET_TS="$(( (DAY_REC + 1) * 86400 + 60 ))"
if [[ "$TARGET_TS" -gt "$NOW_TS" ]]; then
  cast rpc --rpc-url "$RPC_URL" evm_increaseTime "$(( TARGET_TS - NOW_TS ))" >/dev/null
  cast rpc --rpc-url "$RPC_URL" evm_mine >/dev/null
fi

# Demo safety: if local liquidity/reserve is insufficient for triggerDailyRedemption,
# the redemption may revert with "IC: insufficient LCV for rewards".
# For demo purposes we top up some LCV into InteractionContract.
LCV="$(get LCVToken)"
cast send --rpc-url "$RPC_URL" --private-key "$PK0" "$LCV" "transfer(address,uint256)(bool)" "$IC" 1000000000000000000000 >/dev/null || true

RPC_URL="$RPC_URL" PRIVATE_KEY="$PK0" DAY="$DAY_REC" RELEASE_BACK_DAYS=7 "$ROOT_DIR/script/keeper/auto_release_day.sh"

echo "== Verify NodeReward totals (claimed+pending) =="
W1="$(cast call --rpc-url "$RPC_URL" "$AM" "getWallet(address)(address)" "$A1" 2>/dev/null | pure_addr)"
W2="$(cast call --rpc-url "$RPC_URL" "$AM" "getWallet(address)(address)" "$A2" 2>/dev/null | pure_addr)"

CS1="$(cast call --rpc-url "$RPC_URL" "$NR" "claimedAmount(uint256,uint8,address)(uint256)" "$DAY_REC" 0 "$W1" 2>/dev/null | pure_u256)"
PS1="$(cast call --rpc-url "$RPC_URL" "$NR" "pending(uint256,uint8,address)(uint256)" "$DAY_REC" 0 "$W1" 2>/dev/null | pure_u256)"
CB2="$(cast call --rpc-url "$RPC_URL" "$NR" "claimedAmount(uint256,uint8,address)(uint256)" "$DAY_REC" 1 "$W2" 2>/dev/null | pure_u256)"
PB2="$(cast call --rpc-url "$RPC_URL" "$NR" "pending(uint256,uint8,address)(uint256)" "$DAY_REC" 1 "$W2" 2>/dev/null | pure_u256)"

echo "A1(small) wallet=$W1 claimed=$CS1 pending=$PS1 total=$((CS1+PS1))"
echo "A2(big)   wallet=$W2 claimed=$CB2 pending=$PB2 total=$((CB2+PB2))"

cast rpc --rpc-url "$RPC_URL" anvil_stopImpersonatingAccount "$U" >/dev/null || true
echo "done."


