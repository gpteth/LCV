<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import type { Address } from "@/lib/types";
import { fromBigInt18, tsSecToBeijing } from "@/lib/format";
import { ACCOUNT_MANAGER_ABI, BOND_CORE_ABI, ONCHAIN_REWARDS_CONTROLLER_ABI, ORACLE_ABI, PERFORMANCE_REWARD_ABI } from "@/lib/abis";

const web3 = useWeb3();

const loading = ref(false);
const err = ref<string | null>(null);

const chainNowTs = ref<number>(0);
const daySeconds = ref<number>(86400); // 默认主网；测试网会从 TimeConfig 读取
const dayNow = computed(() => Math.floor(chainNowTs.value / (daySeconds.value || 86400)));

const wallet = ref<Address | null>(null);

// 实时价格（U/LCV）
const lcvPriceUSDT = ref<bigint>(0n);

// 个人指标（用于解释公式）
const level = ref<number | null>(null);
const activeTotalU = ref<bigint>(0n);
const smallAreaU = ref<bigint>(0n);

function levelBonusBpsFromActiveU(activeU: bigint) {
  // 与合约 PerformanceReward._levelBonusBps 保持一致
  if (activeU >= 10_000n * 10n ** 18n) return 15000;
  if (activeU >= 7_000n * 10n ** 18n) return 14000;
  if (activeU >= 5_000n * 10n ** 18n) return 13000;
  if (activeU >= 3_000n * 10n ** 18n) return 12000;
  if (activeU >= 1_000n * 10n ** 18n) return 11000;
  if (activeU > 0n) return 10000;
  return 0;
}

const bonusBps = computed(() => levelBonusBpsFromActiveU(activeTotalU.value));
const weightedSmallAreaU = computed(() => (smallAreaU.value * BigInt(bonusBps.value)) / 10_000n);

type LockRow = {
  day: bigint;
  entitlementLCV: bigint;
  claimedLCV: bigint;
  claimableNowLCV: bigint;
  vestingStartTs: bigint;
  priceU: bigint; // U/LCV (1e18)
  dayPoolLCV: bigint;
  dayTotalWeightedU: bigint;
};

const rows = ref<LockRow[]>([]);

const totalEntLCV = computed(() => rows.value.reduce((a, x) => a + x.entitlementLCV, 0n));
const totalClaimedLCV = computed(() => rows.value.reduce((a, x) => a + x.claimedLCV, 0n));
const totalClaimableNowLCV = computed(() => rows.value.reduce((a, x) => a + x.claimableNowLCV, 0n));
const totalRemainingLCV = computed(() => totalEntLCV.value - totalClaimedLCV.value);

function fmt(v: bigint, digits = 2) {
  return fromBigInt18(v, digits);
}

function lcvToUSDT(lcv: bigint, priceU: bigint) {
  return (lcv * priceU) / 10n ** 18n;
}

async function safe<T>(fn: () => Promise<T>, fallback: T): Promise<T> {
  try {
    return await fn();
  } catch {
    return fallback;
  }
}

async function refresh() {
  err.value = null;
  if (!web3.deployments || !web3.account) return;
  loading.value = true;
  try {
    const block = await web3.readProvider.getBlock("latest");
    chainNowTs.value = Number(block?.timestamp ?? 0);

    const amAddr = web3.deployments["AccountManager"] as Address;
    const prAddr = web3.deployments["PerformanceReward"] as Address;
    const oracleAddr = web3.deployments["PriceOracle"] as Address;
    const bcAddr = web3.deployments["BondCore"] as Address;
    const orcAddr = web3.deployments["OnchainRewardsController"] as Address;
    const tcAddr = (web3.deployments["TimeConfig"] || (web3.deployments as any)["TIME_CONFIG"]) as Address | undefined;

    if (!amAddr || !prAddr) throw new Error("deployments 缺少 AccountManager/PerformanceReward");

    // daySeconds（测试网加速：以 TimeConfig 为准；否则默认 86400）
    if (tcAddr && tcAddr !== ("0x0000000000000000000000000000000000000000" as Address)) {
      try {
        await web3.assertDeployed(tcAddr, "TimeConfig");
        const tc = web3.contractRead(tcAddr, ["function daySeconds() view returns (uint256)"]);
        const ds = Number((await tc.daySeconds()) as bigint);
        daySeconds.value = Number.isFinite(ds) && ds > 0 ? ds : 86400;
      } catch {
        daySeconds.value = 86400;
      }
    } else {
      daySeconds.value = 86400;
    }

    // wallet + level
    await web3.assertDeployed(amAddr, "AccountManager");
    const am = web3.contractRead(amAddr, ACCOUNT_MANAGER_ABI);
    const w = (await am.getWallet(web3.account)) as Address;
    wallet.value = w;
    web3.wallet = w;
    level.value = Number((await safe(async () => (await am.getLevel(web3.account)) as bigint, 0n)) as bigint);

    // real-time price
    if (oracleAddr) {
      await web3.assertDeployed(oracleAddr, "PriceOracle");
      const oracle = web3.contractRead(oracleAddr, ORACLE_ABI);
      lcvPriceUSDT.value = await safe(async () => (await oracle.getLCVPriceUSDT()) as bigint, 0n);
    }

    // personal numbers for formula explanation
    if (bcAddr) {
      await web3.assertDeployed(bcAddr, "BondCore");
      const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
      activeTotalU.value = (await safe(async () => (await bc.activeTotalU(web3.account)) as bigint, 0n)) as bigint;
    }
    if (orcAddr) {
      await web3.assertDeployed(orcAddr, "OnchainRewardsController");
      const orc = web3.contractRead(orcAddr, ONCHAIN_REWARDS_CONTROLLER_ABI);
      smallAreaU.value = (await safe(async () => (await orc.smallAreaU(web3.account)) as bigint, 0n)) as bigint;
    }

    // list orders (一次取 100)
    await web3.assertDeployed(prAddr, "PerformanceReward");
    const pr = web3.contractRead(prAddr, PERFORMANCE_REWARD_ABI);
    const w0 = wallet.value;
    if (!w0 || w0 === ("0x0000000000000000000000000000000000000000" as Address)) {
      rows.value = [];
      return;
    }

    const cnt = (await safe(async () => (await pr.walletDayCount(w0)) as bigint, 0n)) as bigint;
    if (cnt === 0n) {
      rows.value = [];
      return;
    }
    const days = (await safe(async () => (await pr.getWalletDays(w0, 0n, 100n)) as bigint[], [] as bigint[])) as bigint[];

    const items = await Promise.all(
      days.map(async (d) => {
        const r = (await pr.getLockOrder(d, w0)) as [bigint, bigint, bigint, bigint, bigint, bigint, bigint];
        return {
          day: d,
          entitlementLCV: r[0],
          claimedLCV: r[1],
          claimableNowLCV: r[2],
          vestingStartTs: r[3],
          priceU: r[4],
          dayPoolLCV: r[5],
          dayTotalWeightedU: r[6]
        } as LockRow;
      })
    );

    rows.value = items.sort((a, b) => Number(b.day - a.day));
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

watchEffect(() => {
  void refresh();
});
</script>

<template>
  <div class="card">
    <div class="title" style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap">
      <div>小区收益锁仓释放</div>
      <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap">
        <button class="btn" @click="refresh" :disabled="loading">刷新</button>
      </div>
    </div>

    <div style="color:#b91c1c; margin-top:10px" v-if="err">{{ err }}</div>

    <div class="card" style="margin-top:12px">
      <div class="muted" style="margin-bottom:8px">汇总（LCV，7天线性释放；dayNow={{ dayNow }}）</div>
      <div style="display:flex; gap:18px; flex-wrap:wrap">
        <div>
          <div class="muted">剩余释放总收益</div>
          <div style="font-weight:600">{{ fmt(totalRemainingLCV) }} LCV</div>
        </div>
        <div>
          <div class="muted">累计释放总收益</div>
          <div style="font-weight:600">{{ fmt(totalClaimedLCV) }} LCV</div>
        </div>
        <div>
          <div class="muted">今日可释放LCV</div>
          <div style="font-weight:600">{{ fmt(totalClaimableNowLCV) }} LCV</div>
        </div>
        <div>
          <div class="muted">实时价</div>
          <div style="font-weight:600">1 LCV = {{ fmt(lcvPriceUSDT, 6) }} USDT</div>
        </div>
      </div>
    </div>

    <div class="card" style="margin-top:12px">
      <div class="muted" style="margin-bottom:8px">公式解释（用于验收）</div>
      <div class="muted">个人等级：{{ level == null ? "-" : "V" + level }}</div>
      <div class="muted">个人未到期订单金额(activeTotalU)：{{ fmt(activeTotalU) }} U</div>
      <div class="muted">个人小区业绩(smallAreaU)：{{ fmt(smallAreaU) }} U</div>
      <div class="muted">个人等级加成：{{ (bonusBps / 100).toFixed(0) }}%</div>
      <div class="muted">个人加成后小区业绩：{{ fmt(weightedSmallAreaU) }} U</div>
    </div>

    <div class="title" style="font-size:16px; margin-top:14px">锁仓订单</div>

    <div class="card" v-if="rows.length === 0" style="margin-top:8px">
      <div class="muted">暂无锁仓订单（需要先完成 T+1 兑付 + finalize + weights + distribute）</div>
    </div>

    <div class="card" v-for="r in rows" :key="r.day.toString()" style="margin-top:10px">
      <div class="muted">小区总收益：{{ fmt(lcvToUSDT(r.entitlementLCV, r.priceU)) }} USDT</div>
      <div class="muted">收益实时价：1.00 LCV = {{ fmt(lcvPriceUSDT, 6) }} USDT</div>
      <div class="muted">收益锁仓总额：{{ fmt(r.entitlementLCV) }} LCV</div>
      <div class="muted">已释放锁仓总额：{{ fmt(r.claimedLCV) }} LCV</div>
      <div class="muted">当前可释放：{{ fmt(r.claimableNowLCV) }} LCV</div>
      <div class="muted">锁仓时间：{{ r.vestingStartTs ? tsSecToBeijing(r.vestingStartTs) : "-" }}</div>
      <div class="muted">订单 day：{{ r.day.toString() }}</div>

      <div class="muted" style="margin-top:6px">全网加成后小区业绩总和(dayTotalWeighted)：{{ fmt(r.dayTotalWeightedU) }} U</div>
      <div class="muted">当日小区池(dayPool)：{{ fmt(r.dayPoolLCV) }} LCV</div>
    </div>
  </div>
</template>


