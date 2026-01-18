<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import { useTxStore } from "@/stores/tx";
import type { Address, BombOrder } from "@/lib/types";
import { dayToBeijing, fromBigInt18, secondsToHHMMSS, shortAddr } from "@/lib/format";
import { BOMB_POOL_ABI, REWARD_DISTRIBUTOR_ABI } from "@/lib/abis";

const web3 = useWeb3();
const txs = useTxStore();
const err = ref<string | null>(null);
const loading = ref(false);

type Tab = "14" | "18" | "order";
const tab = ref<Tab>("14");

const payoutDayInput = ref<string>(""); // payoutDay

const payoutDay = computed(() => {
  const n = Number(payoutDayInput.value || "0");
  return Number.isFinite(n) && n >= 0 ? BigInt(n) : 0n;
});
const payoutDayBeijing = computed(() => dayToBeijing(payoutDay.value));

const poolTotal = ref<bigint>(0n);
const poolAvailable = ref<bigint>(0n);
const carryIn = ref<bigint>(0n);
const last10 = ref<BombOrder[]>([]);
const qual = ref<BombOrder[]>([]);
const daySeconds = ref<number>(86400); // 默认值，会从合约获取

const nowSec = ref<number>(Math.floor(Date.now() / 1000));
setInterval(() => (nowSec.value = Math.floor(Date.now() / 1000)), 1000);

// 使用动态 daySeconds 计算时间
const dayStart = computed(() => Number(payoutDay.value) * daySeconds.value);
const next14 = computed(() => dayStart.value + Math.floor(14 * 3600 * daySeconds.value / 86400));
const next18 = computed(() => dayStart.value + Math.floor(18 * 3600 * daySeconds.value / 86400));
const next24 = computed(() => dayStart.value + daySeconds.value);

const countdown = computed(() => {
  const t = nowSec.value;
  if (tab.value === "14") return secondsToHHMMSS(next14.value - t);
  if (tab.value === "18") return secondsToHHMMSS(next18.value - t);
  return secondsToHHMMSS(next24.value - t);
});

function sumWeight(orders: BombOrder[]) {
  return orders.reduce((a, b) => a + b.amountU, 0n);
}

const segAmount = computed(() => {
  // 总池的 32% / 32% / 16%（对应你图片规则）
  if (tab.value === "14" || tab.value === "18") return (poolTotal.value * 3200n) / 10_000n;
  return (poolTotal.value * 1600n) / 10_000n;
});

async function refresh() {
  err.value = null;
  if (!web3.deployments) return;
  const bpAddr = web3.deployments["BombPool"] as Address;
  if (!bpAddr) return;
  loading.value = true;
  try {
    const bp = web3.contractRead(bpAddr, BOMB_POOL_ABI);
    // 获取 daySeconds（测试网可能是 300，主网是 86400）
    try {
      const ds = await bp.getDaySeconds();
      daySeconds.value = Number(ds);
    } catch {
      daySeconds.value = 86400; // 如果合约没有这个方法，使用默认值
    }
    const [t, a, c] = await Promise.all([
      bp.dayTotalPool(payoutDay.value),
      bp.dayAvailable(payoutDay.value),
      bp.carryInLCV(payoutDay.value)
    ]);
    poolTotal.value = t as bigint;
    poolAvailable.value = a as bigint;
    carryIn.value = c as bigint;

    if (tab.value === "14") {
      // ✅ 结算后可拿到每一行真实奖金 prizeLCV（上期榜单就应该用这个，而不是“预估”）
      last10.value = (await bp.getLast10Before14WithPrize(payoutDay.value)) as BombOrder[];
    } else if (tab.value === "18") {
      last10.value = (await bp.getLast10Before18WithPrize(payoutDay.value)) as BombOrder[];
    } else {
      qual.value = (await bp.getQualOrders(payoutDay.value)) as BombOrder[];
    }
  } catch (e: any) {
    err.value = e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function settle(kind: "14" | "18" | "24") {
  err.value = null;
  if (!web3.deployments) return;
  await web3.ensureChain();
  loading.value = true;
  try {
    const bpAddr = web3.deployments["BombPool"] as Address;
    const bp = await web3.contractWrite(bpAddr, BOMB_POOL_ABI);
    const tx =
      kind === "14"
        ? await bp.settleAt14(payoutDay.value)
        : kind === "18"
          ? await bp.settleAt18(payoutDay.value)
          : await bp.settleMinute(payoutDay.value);
    txs.addPending({
      hash: tx.hash,
      label: `BombPool.settle(${kind}, payoutDay=${payoutDay.value})`,
      chainId: web3.connectedChainId,
      from: web3.account
    });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

// 初始化时获取正确的 currentDay
async function initDay() {
  if (!web3.deployments) return;
  const bpAddr = web3.deployments["BombPool"] as Address;
  if (!bpAddr) return;
  try {
    const bp = web3.contractRead(bpAddr, BOMB_POOL_ABI);
    // 尝试直接从合约获取 currentDay
    try {
      const cd = await bp.currentDay();
      payoutDayInput.value = String(cd);
      const ds = await bp.getDaySeconds();
      daySeconds.value = Number(ds);
      return;
    } catch {
      // 如果合约没有 currentDay 方法，使用默认计算
    }
    // 使用默认的 86400 秒/天
    daySeconds.value = 86400;
    payoutDayInput.value = String(Math.floor(Date.now() / 1000 / 86400));
  } catch {
    payoutDayInput.value = String(Math.floor(Date.now() / 1000 / 86400));
  }
}

watchEffect(() => {
  if (!payoutDayInput.value) {
    void initDay();
  } else {
    void refresh();
  }
});
</script>

<template>
  <div class="card">
    <div class="title">爆破池</div>

    <div class="card" style="margin-bottom:12px">
      <div class="row" style="align-items:center">
        <div class="col">
          <div class="muted">payoutDay（发奖日）</div>
          <input class="input" v-model="payoutDayInput" />
          <div class="muted" style="margin-top:6px">北京时间：{{ payoutDayBeijing }}</div>
        </div>
        <div class="col">
          <div class="muted">当前奖池金额（LCV）</div>
          <div class="v">{{ fromBigInt18(poolTotal) }}</div>
          <div class="muted">当日可领剩余（80%部分）：{{ fromBigInt18(poolAvailable) }}</div>
          <div class="muted">结转进来：{{ fromBigInt18(carryIn) }}</div>
        </div>
      </div>
    </div>

    <div class="tabs" style="margin-bottom:12px">
      <button class="tab" :class="{ active: tab === '14' }" @click="tab = '14'; refresh()">14:00奖池</button>
      <button class="tab" :class="{ active: tab === '18' }" @click="tab = '18'; refresh()">18:00奖池</button>
      <button class="tab" :class="{ active: tab === 'order' }" @click="tab = 'order'; refresh()">下单奖池</button>
    </div>

    <div class="card" style="margin-bottom:12px">
      <div class="muted">距离开奖：{{ countdown }}</div>
      <div class="muted">本段可分配金额（LCV）：{{ fromBigInt18(segAmount) }}</div>
      <div style="margin-top:10px; display:flex; gap:10px; flex-wrap:wrap">
        <button v-if="tab==='14'" class="btn" @click="settle('14')" :disabled="loading">owner 结算 14:00</button>
        <button v-if="tab==='18'" class="btn" @click="settle('18')" :disabled="loading">owner 结算 18:00</button>
        <button v-if="tab==='order'" class="btn" @click="settle('24')" :disabled="loading">owner 结算 24:00</button>
        <button class="btn" @click="refresh" :disabled="loading">刷新</button>
      </div>
      <div style="color:#b91c1c; margin-top:10px" v-if="err">{{ err }}</div>
    </div>

    <div class="card" v-if="tab !== 'order'">
      <div style="font-weight:800; margin-bottom:10px">最后10笔下单（按金额加权）</div>
      <table class="table">
        <thead>
          <tr>
            <th>排名</th>
            <th>钱包</th>
            <th>下单金额(U)</th>
            <th>下单时间</th>
            <th>奖金(LCV)</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(o, i) in last10" :key="i">
            <td>{{ i + 1 }}</td>
            <td>{{ shortAddr(o.wallet) }}</td>
            <td>{{ fromBigInt18(o.amountU) }}</td>
            <td>{{ new Date(Number(o.ts) * 1000).toLocaleString() }}</td>
            <td>
              <span class="muted">
                {{
                  // ✅ 优先显示合约结算后的真实奖金（prizeLCV）
                  // - 未结算时 prizeLCV 通常为 0，此时用“预估”兜底，避免出现“上期没奖金”的错觉
                  o.prizeLCV && o.prizeLCV > 0n
                    ? fromBigInt18(o.prizeLCV)
                    : sumWeight(last10) === 0n
                      ? "-"
                      : fromBigInt18((segAmount * o.amountU) / sumWeight(last10))
                }}
              </span>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <div class="card" v-else>
      <div style="font-weight:800; margin-bottom:10px">1000U订单时间片（06:00~24:00）</div>
      <table class="table">
        <thead>
          <tr>
            <th>序号</th>
            <th>钱包</th>
            <th>下单金额(U)</th>
            <th>下单时间</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(o, i) in qual" :key="i">
            <td>{{ i + 1 }}</td>
            <td>{{ shortAddr(o.wallet) }}</td>
            <td>{{ fromBigInt18(o.amountU) }}</td>
            <td>{{ new Date(Number(o.ts) * 1000).toLocaleString() }}</td>
          </tr>
        </tbody>
      </table>
      <div class="muted" style="margin-top:10px">
        注：本段真实奖金按合约“区间秒数占比 + 24点后剩余给第1笔1000U订单”计算。
      </div>
    </div>
  </div>
</template>


