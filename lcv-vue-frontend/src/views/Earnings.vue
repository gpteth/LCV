<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import { useTxStore } from "@/stores/tx";
import type { Address } from "@/lib/types";
import { dayStartTs, fromBigInt18, tsSecToBeijing } from "@/lib/format";
import { ACCOUNT_MANAGER_ABI, BOND_CORE_ABI, ORACLE_ABI, REFERRAL_REWARD_ABI, PERFORMANCE_REWARD_ABI, NODE_REWARD_ABI, BOMB_POOL_ABI } from "@/lib/abis";

const web3 = useWeb3();
const txs = useTxStore();

const loading = ref(false);
const err = ref<string | null>(null);

// prices (USDT, 18 decimals)
const ephPriceUSDT = ref<bigint>(0n);
const lcvPriceUSDT = ref<bigint>(0n);

// static bond earnings (U, 18 decimals)
const totalPrincipalU = ref<bigint>(0n);
const claimablePrincipalU = ref<bigint>(0n);
const totalInterestEarnedU = ref<bigint>(0n);
const claimableInterestU = ref<bigint>(0n);

// day (UTC)
const chainNowTs = ref<number>(0);
const daySeconds = ref<number>(86400); // 默认主网；测试网会从 TimeConfig 读取
const dayNow = computed(() => Math.floor(chainNowTs.value / (daySeconds.value || 86400)));
const activityDay = computed(() => Math.max(0, dayNow.value - 1)); // 通常：昨天（T+1）
const payoutDay = computed(() => activityDay.value + 1); // 爆破池：activityDay+1

const activityDayBeijing = computed(() => {
  if (!activityDay.value) return "-";
  const ds = BigInt(daySeconds.value || 86400);
  return tsSecToBeijing(dayStartTs(BigInt(activityDay.value), ds));
});

// dynamic earnings (LCV, 18 decimals) — 自动发放到 UserWallet
const wallet = computed(() => web3.wallet);

// referral (day-based, 7-day vest)
const refDirectEnt = ref<bigint>(0n);
const refIndirectEnt = ref<bigint>(0n);
const refDirectClaimed = ref<bigint>(0n);
const refIndirectClaimed = ref<bigint>(0n);
const refDirectClaimable = ref<bigint>(0n);
const refIndirectClaimable = ref<bigint>(0n);
const refVestingStart = ref<bigint>(0n);

// performance (day-based, 7-day vest)
const perfEnt = ref<bigint>(0n);
const perfClaimed = ref<bigint>(0n);
const perfClaimable = ref<bigint>(0n);
const perfVestingStart = ref<bigint>(0n);

// node reward (day-based)
const nodeSmallPending = ref<bigint>(0n);
const nodeSmallClaimed = ref<bigint>(0n);
const nodeBigPending = ref<bigint>(0n);
const nodeBigClaimed = ref<bigint>(0n);

// bombpool (payoutDay-based)
const bombEnt = ref<bigint>(0n);
const bombClaimed = ref<bigint>(0n);
const bombClaimable = ref<bigint>(0n);

const showReferralDetail = ref(false);
const showPerfDetail = ref(false);

function fmtU(v: bigint) {
  return fromBigInt18(v, 2);
}
function fmtPrice(v: bigint) {
  // 价格建议多显示几位，方便验收
  return fromBigInt18(v, 6);
}

const totalReferralEnt = computed(() => refDirectEnt.value + refIndirectEnt.value);
const totalReferralClaimed = computed(() => refDirectClaimed.value + refIndirectClaimed.value);
const totalReferralPending = computed(() => totalReferralEnt.value - totalReferralClaimed.value);

const nodeSmallTotal = computed(() => nodeSmallPending.value + nodeSmallClaimed.value);
const nodeBigTotal = computed(() => nodeBigPending.value + nodeBigClaimed.value);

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
    // 1) chain time
    const block = await web3.readProvider.getBlock("latest");
    chainNowTs.value = Number(block?.timestamp ?? 0);

    // 2) addresses
    const oracleAddr = web3.deployments["PriceOracle"] as Address;
    const bcAddr = web3.deployments["BondCore"] as Address;
    const amAddr = web3.deployments["AccountManager"] as Address;
    const tcAddr = (web3.deployments["TimeConfig"] || (web3.deployments as any)["TIME_CONFIG"]) as Address | undefined;

    // reward modules (optional)
    const rrAddr = web3.deployments["ReferralReward"] as Address;
    const prAddr = web3.deployments["PerformanceReward"] as Address;
    const nrAddr = web3.deployments["NodeReward"] as Address;
    const bpAddr = web3.deployments["BombPool"] as Address;

    // 3) wallet (UserWallet)
    if (amAddr) {
      await web3.assertDeployed(amAddr, "AccountManager");
      const am = web3.contractRead(amAddr, ACCOUNT_MANAGER_ABI);
      // 保险：以链上为准（web3.wallet 可能还没刷新）
      const w = (await am.getWallet(web3.account)) as Address;
      web3.wallet = w;
    }

    // 3.5) daySeconds（测试网加速：以 TimeConfig 为准；否则默认 86400）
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

    // 4) prices
    if (oracleAddr) {
      await web3.assertDeployed(oracleAddr, "PriceOracle");
      const oracle = web3.contractRead(oracleAddr, ORACLE_ABI);
      // 价格可能在本地测试链没有池子，会 revert；用 try/catch 兜底显示 0
      try {
        ephPriceUSDT.value = (await oracle.getEPHPriceUSDT()) as bigint;
      } catch {
        ephPriceUSDT.value = 0n;
      }
      try {
        lcvPriceUSDT.value = (await oracle.getLCVPriceUSDT()) as bigint;
      } catch {
        lcvPriceUSDT.value = 0n;
      }
    }

    // 5) static earnings: sum over all bonds of this user
    totalPrincipalU.value = 0n;
    claimablePrincipalU.value = 0n;
    totalInterestEarnedU.value = 0n;
    claimableInterestU.value = 0n;

    if (bcAddr) {
      await web3.assertDeployed(bcAddr, "BondCore");
      const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
      const ids = (await bc.getActiveBonds(web3.account)) as bigint[];
      const reads = await Promise.all(
        ids.map(async (id) => {
          const b = await bc.bonds(id);
          const c = await bc.getClaimable(id);
          return { b, c };
        })
      );
      for (const r of reads) {
        const principalU = r.b[2] as bigint;
        const claimedInterestU = r.b[6] as bigint;
        const cPrincipal = r.c[0] as bigint;
        const cInterest = r.c[1] as bigint;
        totalPrincipalU.value += principalU;
        claimablePrincipalU.value += cPrincipal;
        claimableInterestU.value += cInterest;
        totalInterestEarnedU.value += claimedInterestU + cInterest;
      }
    }

    // 6) dynamic earnings: read “昨天 activityDay”
    const d = BigInt(activityDay.value);
    const pd = BigInt(payoutDay.value);
    const w = wallet.value;
    // 如果用户未注册，则钱包为 0 地址；此时跳过动态收益读取，避免调用到旧版合约接口产生 revert
    if (!w || w === ("0x0000000000000000000000000000000000000000" as Address)) {
      return;
    }

    if (rrAddr) {
      await web3.assertDeployed(rrAddr, "ReferralReward");
      const rr = web3.contractRead(rrAddr, REFERRAL_REWARD_ABI);
      refDirectEnt.value = (await rr.pending(d, 2, w)) as bigint;
      refIndirectEnt.value = (await rr.pending(d, 3, w)) as bigint;
      // 兼容旧合约：如果 claimedAmount/claimableNow/dayVestingStart 不存在，会 revert(no data)；这里降级为 0
      refDirectClaimed.value = await safe(async () => (await rr.claimedAmount(d, 2, w)) as bigint, 0n);
      refIndirectClaimed.value = await safe(async () => (await rr.claimedAmount(d, 3, w)) as bigint, 0n);
      refDirectClaimable.value = await safe(async () => (await rr.claimableNow(d, 2, w)) as bigint, 0n);
      refIndirectClaimable.value = await safe(async () => (await rr.claimableNow(d, 3, w)) as bigint, 0n);
      refVestingStart.value = await safe(async () => (await rr.dayVestingStart(d)) as bigint, 0n);
    } else {
      refDirectEnt.value = 0n;
      refIndirectEnt.value = 0n;
      refDirectClaimed.value = 0n;
      refIndirectClaimed.value = 0n;
      refDirectClaimable.value = 0n;
      refIndirectClaimable.value = 0n;
      refVestingStart.value = 0n;
    }

    if (prAddr) {
      await web3.assertDeployed(prAddr, "PerformanceReward");
      const pr = web3.contractRead(prAddr, PERFORMANCE_REWARD_ABI);
      perfEnt.value = (await pr.pending(d, w)) as bigint;
      // 兼容旧合约：claimedAmount/claimableNow/dayVestingStart 可能不存在
      perfClaimed.value = await safe(async () => (await pr.claimedAmount(d, w)) as bigint, 0n);
      perfClaimable.value = await safe(async () => (await pr.claimableNow(d, w)) as bigint, 0n);
      perfVestingStart.value = await safe(async () => (await pr.dayVestingStart(d)) as bigint, 0n);
    } else {
      perfEnt.value = 0n;
      perfClaimed.value = 0n;
      perfClaimable.value = 0n;
      perfVestingStart.value = 0n;
    }

    if (nrAddr) {
      await web3.assertDeployed(nrAddr, "NodeReward");
      const nr = web3.contractRead(nrAddr, NODE_REWARD_ABI);
      nodeSmallPending.value = (await nr.pending(d, 0, w)) as bigint;
      nodeSmallClaimed.value = await safe(async () => (await nr.claimedAmount(d, 0, w)) as bigint, 0n);
      nodeBigPending.value = (await nr.pending(d, 1, w)) as bigint;
      nodeBigClaimed.value = await safe(async () => (await nr.claimedAmount(d, 1, w)) as bigint, 0n);
    } else {
      nodeSmallPending.value = 0n;
      nodeSmallClaimed.value = 0n;
      nodeBigPending.value = 0n;
      nodeBigClaimed.value = 0n;
    }

    if (bpAddr) {
      await web3.assertDeployed(bpAddr, "BombPool");
      const bp = web3.contractRead(bpAddr, BOMB_POOL_ABI);
      bombEnt.value = (await bp.entitlementAmount(pd, w)) as bigint;
      // 兼容旧合约：claimedAmount/claimableNow 可能不存在
      bombClaimed.value = await safe(async () => (await bp.claimedAmount(pd, w)) as bigint, 0n);
      bombClaimable.value = await safe(async () => (await bp.claimableNow(pd, w)) as bigint, 0n);
    } else {
      bombEnt.value = 0n;
      bombClaimed.value = 0n;
      bombClaimable.value = 0n;
    }
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function claimAll() {
  err.value = null;
  if (!web3.deployments) return;
  if (!web3.account) return;
  await web3.ensureChain();
  loading.value = true;
  try {
    const bcAddr = web3.deployments["BondCore"] as Address;
    const bc = await web3.contractWrite(bcAddr, BOND_CORE_ABI);
    const tx = await bc.claimAll();
    txs.addPending({ hash: tx.hash, label: "claimAll()", chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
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
    <div class="title">LCV 债券收益（验收页）</div>

    <div class="card" style="margin-bottom: 12px">
      <div class="row" style="align-items:center; justify-content:space-between; gap:12px">
        <div class="col">
          <div class="muted">当前 EPH 价格</div>
          <div class="v">1 EPH = {{ fmtPrice(ephPriceUSDT) }} USDT</div>
        </div>
        <div class="col">
          <div class="muted">当前 LCV 价格</div>
          <div class="v">1 LCV = {{ fmtPrice(lcvPriceUSDT) }} USDT</div>
        </div>
      </div>
    </div>

    <div class="card" style="margin-bottom: 12px">
      <div style="font-weight: 800; margin-bottom: 8px">债券收益（静态：手动领取）</div>

      <div class="row">
        <div class="col">
          <div class="muted">累计投资本金</div>
          <div class="v">{{ fmtU(totalPrincipalU) }} USDT</div>
        </div>
        <div class="col">
          <div class="muted">当前可领取本金</div>
          <div class="v">{{ fmtU(claimablePrincipalU) }} USDT</div>
        </div>
      </div>

      <div class="row" style="margin-top: 10px">
        <div class="col">
          <div class="muted">累计投资收益（已释放利息 = 已领 + 可领）</div>
          <div class="v">{{ fmtU(totalInterestEarnedU) }} USDT</div>
        </div>
        <div class="col">
          <div class="muted">当前可领取投资收益</div>
          <div class="v">{{ fmtU(claimableInterestU) }} USDT</div>
        </div>
      </div>

      <div style="margin-top: 12px; display:flex; gap:10px; flex-wrap:wrap">
        <button class="btn primary" @click="claimAll" :disabled="loading || (claimablePrincipalU === 0n && claimableInterestU === 0n)">
          领取
        </button>
        <div class="muted" style="align-self:center" v-if="wallet">到账地址：{{ wallet }}</div>
      </div>
    </div>

    <div class="card">
      <div style="font-weight: 800; margin-bottom: 8px">动态收益（自动发放到 UserWallet）</div>
      <div class="muted" style="margin-bottom: 10px">
        默认展示 activityDay=昨天（UTC）：{{ activityDay }}（北京时间：{{ activityDayBeijing }}）
      </div>

      <div class="card" style="margin-bottom: 12px">
        <div class="row" style="align-items:center; justify-content:space-between">
          <div style="font-weight:800">累计小节点收益</div>
          <div class="v">{{ fmtU(nodeSmallTotal) }} LCV</div>
        </div>
        <div class="row" style="margin-top: 6px">
          <div class="muted">已发放：{{ fmtU(nodeSmallClaimed) }} / 待发放：{{ fmtU(nodeSmallPending) }}</div>
        </div>
      </div>

      <div class="card" style="margin-bottom: 12px">
        <div class="row" style="align-items:center; justify-content:space-between">
          <div style="font-weight:800">累计大节点收益</div>
          <div class="v">{{ fmtU(nodeBigTotal) }} LCV</div>
        </div>
        <div class="row" style="margin-top: 6px">
          <div class="muted">已发放：{{ fmtU(nodeBigClaimed) }} / 待发放：{{ fmtU(nodeBigPending) }}</div>
        </div>
      </div>

      <div class="card" style="margin-bottom: 12px">
        <div class="row" style="align-items:center; justify-content:space-between">
          <div style="font-weight:800">累计爆破奖池收益</div>
          <div class="v">{{ fmtU(bombClaimed) }} LCV</div>
        </div>
        <div class="row" style="margin-top: 6px">
          <div class="muted">总应得：{{ fmtU(bombEnt) }} / 当前可释放：{{ fmtU(bombClaimable) }}</div>
        </div>
      </div>

      <div class="card" style="margin-bottom: 12px">
        <div class="row" style="align-items:center; justify-content:space-between">
          <div style="font-weight:800">累计推广收益</div>
          <div class="v">{{ fmtU(totalReferralEnt) }} LCV</div>
        </div>
        <div class="row" style="margin-top: 6px; align-items:center; justify-content:space-between">
          <div class="muted">已释放：{{ fmtU(totalReferralClaimed) }} / 未释放：{{ fmtU(totalReferralPending) }}</div>
          <button class="btn" @click="showReferralDetail = !showReferralDetail" :disabled="loading">
            查看钱包释放 &gt;
          </button>
        </div>

        <div v-if="showReferralDetail" class="card" style="margin-top: 10px">
          <div class="muted">释放开始时间（链上）：{{ refVestingStart ? tsSecToBeijing(refVestingStart) : "-" }}</div>
          <div class="row" style="margin-top: 10px">
            <div class="col">
              <div class="muted">直推（5%）</div>
              <div>总应得：{{ fmtU(refDirectEnt) }} / 已释放：{{ fmtU(refDirectClaimed) }} / 当前可释放：{{ fmtU(refDirectClaimable) }}</div>
            </div>
            <div class="col">
              <div class="muted">间推（10%）</div>
              <div>总应得：{{ fmtU(refIndirectEnt) }} / 已释放：{{ fmtU(refIndirectClaimed) }} / 当前可释放：{{ fmtU(refIndirectClaimable) }}</div>
            </div>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="row" style="align-items:center; justify-content:space-between">
          <div style="font-weight:800">累计小区收益</div>
          <div class="v">{{ fmtU(perfEnt) }} LCV</div>
        </div>
        <div class="row" style="margin-top: 6px; align-items:center; justify-content:space-between">
          <div class="muted">已释放：{{ fmtU(perfClaimed) }} / 当前可释放：{{ fmtU(perfClaimable) }}</div>
          <button class="btn" @click="showPerfDetail = !showPerfDetail" :disabled="loading">
            查看钱包释放 &gt;
          </button>
        </div>
        <div v-if="showPerfDetail" class="card" style="margin-top: 10px">
          <div class="muted">释放开始时间（链上）：{{ perfVestingStart ? tsSecToBeijing(perfVestingStart) : "-" }}</div>
          <div style="margin-top: 10px">
            <div>总应得：{{ fmtU(perfEnt) }} / 已释放：{{ fmtU(perfClaimed) }} / 当前可释放：{{ fmtU(perfClaimable) }}</div>
          </div>
        </div>
      </div>
    </div>

    <div style="margin-top: 12px; display:flex; gap:10px; align-items:center; flex-wrap:wrap">
      <button class="btn" @click="refresh" :disabled="loading">刷新</button>
      <div class="muted" v-if="!web3.account">请先连接钱包</div>
      <div class="muted" v-else-if="!web3.deployments">请先在“设置”里加载 deployments.json</div>
      <div class="muted" v-else-if="loading">读取中…</div>
      <div style="color:#b91c1c" v-if="err">{{ err }}</div>
    </div>
  </div>
</template>


