#!/usr/bin/env bash
set -euo pipefail

# One-click keeper: daily redemption -> finalize -> compute -> release (auto distribution)
#
# ✅ 适配你现在的 B2 架构：
# - 奖励来源：BondCore 复投时记录 dailyReinvestU（注意：按 bondPoolBps 记账，默认 90% 进入交互合约用于发奖）
# - T+1：InteractionContract.triggerDailyRedemption(day) 会按 dailyReinvestU 换算应发 LCV 并转给 RewardDistributor
# - RewardDistributor.finalizeDay(day) 拆桶（节点/推广/小区/炸弹池/LP/动态税）
# - 各模块 compute + permissionless release/releaseDay，把 LCV 直接转入 UserWallet（无需用户点击）
#
# Required env:
# - RPC_URL: RPC endpoint
# - PRIVATE_KEY: keeper/owner private key (0x...)
#
# Optional env:
# - DEPLOYMENTS_JSON: path to deployments json (default: lcv-vue-frontend/public/deployments.json)
# - DAY: target activity day (UTC day index). Default: (chainNowDay - 1)
# - RELEASE_BACK_DAYS: how many days back to run vesting release for RR/PR (default: 7)
# - RR_BATCH: users per rr.computeDay call (default: 200)
# - PR_BATCH: users per pr.computeWeights / pr.distributePending call (default: 200)
# - NR_BATCH: holders per nr.computeDay call (default: 200)
# - RELEASE_PAGE: wallets per releaseDay page (default: 200)

echo "[deprecated] use ./keeper/auto_release_day.sh (independent keeper project)"
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/keeper/auto_release_day.sh" "$@"

py_get() {
  python3 - "$DEPLOYMENTS_JSON" "$1" <<'PY'
import json,sys
path=sys.argv[1]
key=sys.argv[2]
obj=json.load(open(path))
v=obj.get(key,"")
if not v:
  print("0x0000000000000000000000000000000000000000")
else:
  print(v)
PY
}

OWNER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY")"
NOW_TS="$(cast block latest --rpc-url "$RPC_URL" --json | python3 -c 'import json,sys;print(int(json.load(sys.stdin)["timestamp"],16))')"
NOW_DAY="$(( NOW_TS / 86400 ))"

# 默认处理“昨天”：dayNow-1；但如果链还在 day0，则没有“昨天”，这里做防呆 clamp 到 0
if [[ -z "${DAY:-}" ]]; then
  if (( NOW_DAY > 0 )); then
    DAY="$(( NOW_DAY - 1 ))"
  else
    DAY="0"
  fi
fi
if (( DAY < 0 )); then DAY="0"; fi
PAYOUT_DAY="$(( DAY + 1 ))"

echo "keeper=$OWNER_ADDR"
echo "rpc=$RPC_URL"
echo "deployments=$DEPLOYMENTS_JSON"
echo "chainNowTs=$NOW_TS dayNow=$NOW_DAY"
echo "activityDay=$DAY payoutDay=$PAYOUT_DAY"

IC="$(py_get InteractionContract)"
RD="$(py_get RewardDistributor)"
RR="$(py_get ReferralReward)"
PR="$(py_get PerformanceReward)"
NR="$(py_get NodeReward)"
BP="$(py_get BombPool)"

echo "IC=$IC"
echo "RD=$RD"
echo "RR=$RR"
echo "PR=$PR"
echo "NR=$NR"
echo "BP=$BP"

send_tx() {
  # usage: send_tx <to> <sig> [args...]
  local to="$1"; shift
  local sig="$1"; shift
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$to" "$sig" "$@" >/dev/null
}

try_send_tx() {
  set +e
  send_tx "$@" 2>/dev/null
  local rc=$?
  set -e
  return $rc
}

call_raw() {
  local to="$1"; shift
  local sig="$1"; shift
  cast call --rpc-url "$RPC_URL" "$to" "$sig" "$@" 2>/dev/null || true
}

call_u256() {
  local out
  out="$(call_raw "$@")"
  if [[ -z "$out" ]]; then echo "0"; else echo "$out"; fi
}

call_bool() {
  local to="$1"; shift
  local sig="$1"; shift
  local out
  out="$(cast call --rpc-url "$RPC_URL" "$to" "$sig" "$@" 2>/dev/null || true)"
  if [[ "$out" == "true" ]]; then
    echo "true"
  else
    echo "false"
  fi
}

echo "== Step 1: triggerDailyRedemption(activityDay=$DAY) (permissionless) =="
if [[ "$IC" != "0x0000000000000000000000000000000000000000" ]]; then
  try_send_tx "$IC" "triggerDailyRedemption(uint256)" "$DAY" && echo "ok" || echo "skip/revert (maybe already redeemed / too early / no reinvestU)"
else
  echo "skip: InteractionContract missing"
fi

echo "== Step 2: finalizeDay(day=$DAY) (owner-only) =="
if [[ "$RD" != "0x0000000000000000000000000000000000000000" ]]; then
  try_send_tx "$RD" "finalizeDay(uint256)" "$DAY" && echo "ok" || echo "skip/revert (maybe already finalized / no rewards / not owner / lp/tax not set)"
else
  echo "skip: RewardDistributor missing"
fi

echo "== Step 3: compute ReferralReward(day=$DAY) =="
if [[ "$RR" != "0x0000000000000000000000000000000000000000" ]]; then
  RR_CTRL="$(call_raw "$RR" "controller()(address)")"
  while : ; do
    cur="$(call_u256 "$RR" "computeCursor(uint256)(uint256)" "$DAY")"
    total="$(cast call --rpc-url "$RPC_URL" "$RR_CTRL" "dayUserCount(uint256)(uint256)" "$DAY" 2>/dev/null || echo "0")"
    if [[ "$cur" -ge "$total" ]]; then
      echo "rr done: cursor=$cur total=$total"
      break
    fi
    if try_send_tx "$RR" "computeDay(uint256,uint256)" "$DAY" "$RR_BATCH"; then
      echo "rr compute ok"
    else
      echo "rr compute revert; break"
      break
    fi
  done
else
  echo "skip: ReferralReward missing"
fi

echo "== Step 4: compute PerformanceReward(day=$DAY) =="
if [[ "$PR" != "0x0000000000000000000000000000000000000000" ]]; then
  PR_AM="$(call_raw "$PR" "accountManager()(address)")"

  # weights
  if [[ "$(call_bool "$PR" "weightsDone(uint256)(bool)" "$DAY")" != "true" ]]; then
    while : ; do
      done_flag="$(call_bool "$PR" "weightsDone(uint256)(bool)" "$DAY")"
      if [[ "$done_flag" == "true" ]]; then
        echo "pr weights done"
        break
      fi
      if ! try_send_tx "$PR" "computeWeights(uint256,uint256)" "$DAY" "$PR_BATCH"; then
        echo "pr computeWeights revert; break"
        break
      fi
      echo "pr computeWeights ok"
    done
  fi

  # distribute pending
  while : ; do
    cur="$(call_u256 "$PR" "distributeCursor(uint256)(uint256)" "$DAY")"
    total_users="$(cast call --rpc-url "$RPC_URL" "$PR_AM" "totalUsers()(uint256)" 2>/dev/null || echo "0")"
    if [[ "$cur" -ge "$total_users" ]]; then
      echo "pr distribute done: cursor=$cur total=$total_users"
      break
    fi
    if ! try_send_tx "$PR" "distributePending(uint256,uint256)" "$DAY" "$PR_BATCH"; then
      echo "pr distributePending revert; break"
      break
    fi
    echo "pr distributePending ok"
  done
else
  echo "skip: PerformanceReward missing"
fi

echo "== Step 5: compute NodeReward(day=$DAY) =="
if [[ "$NR" != "0x0000000000000000000000000000000000000000" ]]; then
  NM="$(call_raw "$NR" "nodeManager()(address)")"
  while : ; do
    cur="$(call_u256 "$NR" "computeCursor(uint256)(uint256)" "$DAY")"
    total_holders="$(cast call --rpc-url "$RPC_URL" "$NM" "holdersCount()(uint256)" 2>/dev/null || echo "0")"
    if [[ "$cur" -ge "$total_holders" ]]; then
      echo "nr done: cursor=$cur total=$total_holders"
      break
    fi
    if ! try_send_tx "$NR" "computeDay(uint256,uint256)" "$DAY" "$NR_BATCH"; then
      echo "nr computeDay revert; break"
      break
    fi
    echo "nr computeDay ok"
  done
else
  echo "skip: NodeReward missing (if you want node auto distribution, add NodeReward address into deployments.json)"
fi

echo "== Step 6: BombPool settlement (payoutDay=$PAYOUT_DAY) (owner-only) =="
if [[ "$BP" != "0x0000000000000000000000000000000000000000" ]]; then
  day_start_ts="$(( PAYOUT_DAY * 86400 ))"
  if [[ "$NOW_TS" -ge $(( day_start_ts + 14*3600 )) ]]; then
    try_send_tx "$BP" "settleAt14(uint256)" "$PAYOUT_DAY" && echo "bp settleAt14 ok" || echo "bp settleAt14 skip/revert"
  fi
  if [[ "$NOW_TS" -ge $(( day_start_ts + 18*3600 )) ]]; then
    try_send_tx "$BP" "settleAt18(uint256)" "$PAYOUT_DAY" && echo "bp settleAt18 ok" || echo "bp settleAt18 skip/revert"
  fi
  if [[ "$NOW_TS" -ge $(( day_start_ts + 24*3600 )) ]]; then
    try_send_tx "$BP" "settleMinute(uint256)" "$PAYOUT_DAY" && echo "bp settleMinute ok" || echo "bp settleMinute skip/revert"
  fi
else
  echo "skip: BombPool missing"
fi

echo "== Step 7: release vesting buckets for last $RELEASE_BACK_DAYS days (RR/PR) =="
start_day="$(( NOW_DAY - RELEASE_BACK_DAYS ))"
if [[ "$start_day" -lt 0 ]]; then start_day=0; fi

for d in $(seq "$start_day" "$(( NOW_DAY - 1 ))"); do
  if [[ "$RR" != "0x0000000000000000000000000000000000000000" ]]; then
    for kind in 2 3; do
      cnt="$(call_u256 "$RR" "dayWalletCount(uint256,uint8)(uint256)" "$d" "$kind")"
      if [[ "$cnt" -gt 0 ]]; then
        echo "rr release day=$d kind=$kind wallets=$cnt"
        off=0
        while [[ "$off" -lt "$cnt" ]]; do
          try_send_tx "$RR" "releaseDay(uint256,uint8,uint256,uint256)" "$d" "$kind" "$off" "$RELEASE_PAGE" || true
          off="$(( off + RELEASE_PAGE ))"
        done
      fi
    done
  fi

  if [[ "$PR" != "0x0000000000000000000000000000000000000000" ]]; then
    cnt="$(call_u256 "$PR" "dayWalletCount(uint256)(uint256)" "$d")"
    if [[ "$cnt" -gt 0 ]]; then
      echo "pr release day=$d wallets=$cnt"
      off=0
      while [[ "$off" -lt "$cnt" ]]; do
        try_send_tx "$PR" "releaseDay(uint256,uint256,uint256)" "$d" "$off" "$RELEASE_PAGE" || true
        off="$(( off + RELEASE_PAGE ))"
      done
    fi
  fi
done

echo "== Step 8: release NodeReward(day=$DAY) and BombPool(payoutDay=$PAYOUT_DAY) =="
if [[ "$NR" != "0x0000000000000000000000000000000000000000" ]]; then
  for kind in 0 1; do
    cnt="$(call_u256 "$NR" "dayWalletCount(uint256,uint8)(uint256)" "$DAY" "$kind")"
    if [[ "$cnt" -gt 0 ]]; then
      echo "nr release day=$DAY kind=$kind wallets=$cnt"
      off=0
      while [[ "$off" -lt "$cnt" ]]; do
        try_send_tx "$NR" "releaseDay(uint256,uint8,uint256,uint256)" "$DAY" "$kind" "$off" "$RELEASE_PAGE" || true
        off="$(( off + RELEASE_PAGE ))"
      done
    fi
  done
fi

if [[ "$BP" != "0x0000000000000000000000000000000000000000" ]]; then
  cnt="$(call_u256 "$BP" "dayWalletCount(uint256)(uint256)" "$PAYOUT_DAY")"
  if [[ "$cnt" -gt 0 ]]; then
    echo "bp release payoutDay=$PAYOUT_DAY wallets=$cnt"
    off=0
    while [[ "$off" -lt "$cnt" ]]; do
      try_send_tx "$BP" "releaseDay(uint256,uint256,uint256)" "$PAYOUT_DAY" "$off" "$RELEASE_PAGE" || true
      off="$(( off + RELEASE_PAGE ))"
    done
  fi
fi

echo "done."

#!/usr/bin/env bash
set -euo pipefail

# One-click keeper: daily redemption -> finalize -> compute -> release (auto distribution)
#
# Works for Anvil/BSC/etc as long as contracts are deployed and deployments.json is provided.
#
# Required env:
# - RPC_URL: RPC endpoint
# - PRIVATE_KEY: keeper/owner private key (0x...)
#
# Optional env:
# - DEPLOYMENTS_JSON: path to deployments json (default: lcv-vue-frontend/public/deployments.json)
# - DAY: target activity day (UTC day index). Default: (chainNowDay - 1)
# - RELEASE_BACK_DAYS: how many days back to run vesting release for RR/PR (default: 7)
# - RR_BATCH: users per rr.computeDay call (default: 200)
# - PR_BATCH: users per pr.computeWeights / pr.distributePending call (default: 200)
# - NR_BATCH: holders per nr.computeDay call (default: 200)
# - RELEASE_PAGE: wallets per releaseDay page (default: 200)

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

RPC_URL="${RPC_URL:-}"
PRIVATE_KEY="${PRIVATE_KEY:-}"
DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/lcv-vue-frontend/public/deployments.json}"

RR_BATCH="${RR_BATCH:-200}"
PR_BATCH="${PR_BATCH:-200}"
NR_BATCH="${NR_BATCH:-200}"
RELEASE_PAGE="${RELEASE_PAGE:-200}"
RELEASE_BACK_DAYS="${RELEASE_BACK_DAYS:-7}"

if [[ -z "$RPC_URL" ]]; then
  echo "Missing RPC_URL"
  exit 1
fi
if [[ -z "$PRIVATE_KEY" ]]; then
  echo "Missing PRIVATE_KEY"
  exit 1
fi
if [[ ! -f "$DEPLOYMENTS_JSON" ]]; then
  echo "deployments json not found: $DEPLOYMENTS_JSON"
  exit 1
fi

py_get() {
  python3 - "$DEPLOYMENTS_JSON" "$1" <<'PY'
import json,sys
path=sys.argv[1]
key=sys.argv[2]
obj=json.load(open(path))
v=obj.get(key,"")
if not v:
  print("0x0000000000000000000000000000000000000000")
else:
  print(v)
PY
}

OWNER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY")"
NOW_TS="$(cast block latest --rpc-url "$RPC_URL" --json | python3 -c 'import json,sys;print(int(json.load(sys.stdin)["timestamp"],16))')"
NOW_DAY="$(( NOW_TS / 86400 ))"

DAY="${DAY:-$(( NOW_DAY - 1 ))}"
PAYOUT_DAY="$(( DAY + 1 ))"

echo "keeper=$OWNER_ADDR"
echo "rpc=$RPC_URL"
echo "deployments=$DEPLOYMENTS_JSON"
echo "chainNowTs=$NOW_TS dayNow=$NOW_DAY"
echo "activityDay=$DAY payoutDay=$PAYOUT_DAY"

IC="$(py_get InteractionContract)"
RD="$(py_get RewardDistributor)"
RR="$(py_get ReferralReward)"
PR="$(py_get PerformanceReward)"
NR="$(py_get NodeReward)"
BP="$(py_get BombPool)"

echo "IC=$IC"
echo "RD=$RD"
echo "RR=$RR"
echo "PR=$PR"
echo "NR=$NR"
echo "BP=$BP"

send_tx() {
  # usage: send_tx <to> <sig> [args...]
  local to="$1"; shift
  local sig="$1"; shift
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" "$to" "$sig" "$@" >/dev/null
}

try_send_tx() {
  set +e
  send_tx "$@" 2>/dev/null
  local rc=$?
  set -e
  return $rc
}

call_raw() {
  local to="$1"; shift
  local sig="$1"; shift
  cast call --rpc-url "$RPC_URL" "$to" "$sig" "$@" 2>/dev/null || true
}

call_u256() {
  local out
  out="$(call_raw "$@")"
  if [[ -z "$out" ]]; then echo "0"; else echo "$out"; fi
}

call_bool() {
  local to="$1"; shift
  local sig="$1"; shift
  local out
  out="$(cast call --rpc-url "$RPC_URL" "$to" "$sig" "$@" 2>/dev/null || true)"
  if [[ "$out" == "true" ]]; then
    echo "true"
  else
    echo "false"
  fi
}

echo "== Step 1: triggerDailyRedemption(activityDay=$DAY) (permissionless) =="
if [[ "$IC" != "0x0000000000000000000000000000000000000000" ]]; then
  try_send_tx "$IC" "triggerDailyRedemption(uint256)" "$DAY" && echo "ok" || echo "skip/revert (maybe already redeemed / too early / no reinvestU)"
else
  echo "skip: InteractionContract missing"
fi

echo "== Step 2: finalizeDay(day=$DAY) (owner-only) =="
if [[ "$RD" != "0x0000000000000000000000000000000000000000" ]]; then
  try_send_tx "$RD" "finalizeDay(uint256)" "$DAY" && echo "ok" || echo "skip/revert (maybe already finalized / no rewards / not owner)"
else
  echo "skip: RewardDistributor missing"
fi

echo "== Step 3: compute ReferralReward(day=$DAY) =="
if [[ "$RR" != "0x0000000000000000000000000000000000000000" ]]; then
  RR_CTRL="$(call_raw "$RR" "controller()(address)")"
  while : ; do
    local_n="$(call_u256 "$RR" "computeCursor(uint256)(uint256)" "$DAY")"
    total_n="$(cast call --rpc-url "$RPC_URL" "$RR_CTRL" "dayUserCount(uint256)(uint256)" "$DAY")"
    if [[ "$local_n" -ge "$total_n" ]]; then
      echo "rr done: cursor=$local_n total=$total_n"
      break
    fi
    if try_send_tx "$RR" "computeDay(uint256,uint256)" "$DAY" "$RR_BATCH"; then
      echo "rr compute: cursor=$local_n -> ..."
    else
      echo "rr compute revert; break"
      break
    fi
  done
else
  echo "skip: ReferralReward missing"
fi

echo "== Step 4: compute PerformanceReward(day=$DAY) =="
if [[ "$PR" != "0x0000000000000000000000000000000000000000" ]]; then
  PR_AM="$(call_raw "$PR" "accountManager()(address)")"
  # weights
  if [[ "$(call_bool "$PR" "weightsDone(uint256)(bool)" "$DAY")" != "true" ]]; then
    while : ; do
      done_flag="$(call_bool "$PR" "weightsDone(uint256)(bool)" "$DAY")"
      if [[ "$done_flag" == "true" ]]; then
        echo "pr weights done"
        break
      fi
      if ! try_send_tx "$PR" "computeWeights(uint256,uint256)" "$DAY" "$PR_BATCH"; then
        echo "pr computeWeights revert; break"
        break
      fi
      echo "pr computeWeights ok"
    done
  fi

  # distribute pending
  while : ; do
    cur="$(call_u256 "$PR" "distributeCursor(uint256)(uint256)" "$DAY")"
    total_users="$(cast call --rpc-url "$RPC_URL" "$PR_AM" "totalUsers()(uint256)")"
    if [[ "$cur" -ge "$total_users" ]]; then
      echo "pr distribute done: cursor=$cur total=$total_users"
      break
    fi
    if ! try_send_tx "$PR" "distributePending(uint256,uint256)" "$DAY" "$PR_BATCH"; then
      echo "pr distributePending revert; break"
      break
    fi
    echo "pr distributePending ok"
  done
else
  echo "skip: PerformanceReward missing"
fi

echo "== Step 5: compute NodeReward(day=$DAY) =="
if [[ "$NR" != "0x0000000000000000000000000000000000000000" ]]; then
  NM="$(call_raw "$NR" "nodeManager()(address)")"
  while : ; do
    cur="$(call_u256 "$NR" "computeCursor(uint256)(uint256)" "$DAY")"
    total_holders="$(cast call --rpc-url "$RPC_URL" "$NM" "holdersCount()(uint256)")"
    if [[ "$cur" -ge "$total_holders" ]]; then
      echo "nr done: cursor=$cur total=$total_holders"
      break
    fi
    if ! try_send_tx "$NR" "computeDay(uint256,uint256)" "$DAY" "$NR_BATCH"; then
      echo "nr computeDay revert; break"
      break
    fi
    echo "nr computeDay ok"
  done
else
  echo "skip: NodeReward missing"
fi

echo "== Step 6: BombPool settlement (payoutDay=$PAYOUT_DAY) (owner-only) =="
if [[ "$BP" != "0x0000000000000000000000000000000000000000" ]]; then
  day_start_ts="$(( PAYOUT_DAY * 86400 ))"
  if [[ "$NOW_TS" -ge $(( day_start_ts + 14*3600 )) ]]; then
    try_send_tx "$BP" "settleAt14(uint256)" "$PAYOUT_DAY" && echo "bp settleAt14 ok" || echo "bp settleAt14 skip/revert"
  fi
  if [[ "$NOW_TS" -ge $(( day_start_ts + 18*3600 )) ]]; then
    try_send_tx "$BP" "settleAt18(uint256)" "$PAYOUT_DAY" && echo "bp settleAt18 ok" || echo "bp settleAt18 skip/revert"
  fi
  if [[ "$NOW_TS" -ge $(( day_start_ts + 24*3600 )) ]]; then
    try_send_tx "$BP" "settleMinute(uint256)" "$PAYOUT_DAY" && echo "bp settleMinute ok" || echo "bp settleMinute skip/revert"
  fi
else
  echo "skip: BombPool missing"
fi

echo "== Step 7: release vesting buckets for last $RELEASE_BACK_DAYS days (RR/PR) =="
start_day="$(( NOW_DAY - RELEASE_BACK_DAYS ))"
if [[ "$start_day" -lt 0 ]]; then start_day=0; fi

for d in $(seq "$start_day" "$(( NOW_DAY - 1 ))"); do
  if [[ "$RR" != "0x0000000000000000000000000000000000000000" ]]; then
    for kind in 2 3; do
      cnt="$(call_u256 "$RR" "dayWalletCount(uint256,uint8)(uint256)" "$d" "$kind")"
      if [[ "$cnt" -gt 0 ]]; then
        echo "rr release day=$d kind=$kind wallets=$cnt"
        off=0
        while [[ "$off" -lt "$cnt" ]]; do
          try_send_tx "$RR" "releaseDay(uint256,uint8,uint256,uint256)" "$d" "$kind" "$off" "$RELEASE_PAGE" || true
          off="$(( off + RELEASE_PAGE ))"
        done
      fi
    done
  fi

  if [[ "$PR" != "0x0000000000000000000000000000000000000000" ]]; then
    cnt="$(call_u256 "$PR" "dayWalletCount(uint256)(uint256)" "$d")"
    if [[ "$cnt" -gt 0 ]]; then
      echo "pr release day=$d wallets=$cnt"
      off=0
      while [[ "$off" -lt "$cnt" ]]; do
        try_send_tx "$PR" "releaseDay(uint256,uint256,uint256)" "$d" "$off" "$RELEASE_PAGE" || true
        off="$(( off + RELEASE_PAGE ))"
      done
    fi
  fi
done

echo "== Step 8: release NodeReward(day=$DAY) and BombPool(payoutDay=$PAYOUT_DAY) =="
if [[ "$NR" != "0x0000000000000000000000000000000000000000" ]]; then
  for kind in 0 1; do
    cnt="$(call_u256 "$NR" "dayWalletCount(uint256,uint8)(uint256)" "$DAY" "$kind")"
    if [[ "$cnt" -gt 0 ]]; then
      echo "nr release day=$DAY kind=$kind wallets=$cnt"
      off=0
      while [[ "$off" -lt "$cnt" ]]; do
        try_send_tx "$NR" "releaseDay(uint256,uint8,uint256,uint256)" "$DAY" "$kind" "$off" "$RELEASE_PAGE" || true
        off="$(( off + RELEASE_PAGE ))"
      done
    fi
  done
fi

if [[ "$BP" != "0x0000000000000000000000000000000000000000" ]]; then
  cnt="$(call_u256 "$BP" "dayWalletCount(uint256)(uint256)" "$PAYOUT_DAY")"
  if [[ "$cnt" -gt 0 ]]; then
    echo "bp release payoutDay=$PAYOUT_DAY wallets=$cnt"
    off=0
    while [[ "$off" -lt "$cnt" ]]; do
      try_send_tx "$BP" "releaseDay(uint256,uint256,uint256)" "$PAYOUT_DAY" "$off" "$RELEASE_PAGE" || true
      off="$(( off + RELEASE_PAGE ))"
    done
  fi
fi

echo "done."


