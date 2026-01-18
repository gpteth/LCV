<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import type { Address } from "@/lib/types";
import { fromBigInt18 } from "@/lib/format";
import { ACCOUNT_MANAGER_ABI, BOND_CORE_ABI } from "@/lib/abis";

const web3 = useWeb3();
const loading = ref(false);
const err = ref<string | null>(null);

const level = ref<number | null>(null);
const activeTotalU = ref<bigint>(0n);
const smallAreaU = ref<bigint>(0n);
const smallAreaWeightedU = ref<bigint>(0n);

function bonusBpsByActiveU(activeU: bigint): bigint {
  // 对齐 PerformanceReward._levelBonusBps
  const e = 10n ** 18n;
  if (activeU >= 10_000n * e) return 15000n;
  if (activeU >= 7_000n * e) return 14000n;
  if (activeU >= 5_000n * e) return 13000n;
  if (activeU >= 3_000n * e) return 12000n;
  if (activeU >= 1_000n * e) return 11000n;
  if (activeU > 0n) return 10000n;
  return 0n;
}

async function refresh() {
  err.value = null;
  if (!web3.deployments || !web3.account) return;
  const amAddr = web3.deployments["AccountManager"] as Address;
  const bcAddr = web3.deployments["BondCore"] as Address;
  const ocAddr = web3.deployments["OnchainRewardsController"] as Address;
  if (!amAddr || !bcAddr || !ocAddr) return;

  loading.value = true;
  try {
    // 关键：如果你重启过 anvil、或 deployments.json 未同步到当前节点，
    // 这些地址在当前 RPC 上可能根本没有合约代码，eth_call 会返回 0x，进而触发 BAD_DATA 解码错误。
    await Promise.all([
      web3.assertDeployed(amAddr, "AccountManager"),
      web3.assertDeployed(bcAddr, "BondCore"),
      web3.assertDeployed(ocAddr, "OnchainRewardsController")
    ]);

    const am = web3.contractRead(amAddr, ACCOUNT_MANAGER_ABI);
    const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const oc = web3.contractRead(
      ocAddr,
      ["function smallAreaU(address) view returns (uint256)"]
    );

    const [lv, au, su] = await Promise.all([
      am.getLevel(web3.account),
      bc.activeTotalU(web3.account),
      oc.smallAreaU(web3.account)
    ]);

    level.value = Number(lv);
    activeTotalU.value = au as bigint;
    smallAreaU.value = su as bigint;
    const bps = bonusBpsByActiveU(activeTotalU.value);
    smallAreaWeightedU.value = (smallAreaU.value * bps) / 10_000n;
  } catch (e: any) {
    err.value = e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

watchEffect(() => {
  void refresh();
});

const levelLabel = computed(() => (level.value == null ? "-" : `V${level.value}`));
</script>

<template>
  <div class="card">
    <div class="title">债券社区</div>

    <div class="row">
      <div class="col card">
        <div class="kpi">
          <div class="muted">我的等级</div>
          <div class="v">{{ levelLabel }}</div>
        </div>
      </div>
      <div class="col card">
        <div class="kpi">
          <div class="muted">个人业绩</div>
          <div class="v">{{ fromBigInt18(activeTotalU) }}</div>
          <div class="muted">单位：U</div>
        </div>
      </div>
      <div class="col card">
        <div class="kpi">
          <div class="muted">小区业绩</div>
          <div class="v">{{ fromBigInt18(smallAreaU) }}</div>
          <div class="muted">单位：U</div>
        </div>
      </div>
      <div class="col card">
        <div class="kpi">
          <div class="muted">小区加成业绩</div>
          <div class="v">{{ fromBigInt18(smallAreaWeightedU) }}</div>
          <div class="muted">单位：U（= smallArea × 等级加成）</div>
        </div>
      </div>
    </div>

    <div style="margin-top:12px; display:flex; gap:10px; align-items:center; flex-wrap:wrap">
      <button class="btn" @click="refresh" :disabled="loading">刷新</button>
      <div class="muted" v-if="!web3.account">请先连接钱包</div>
      <div class="muted" v-else-if="!web3.deployments">请先配置 deployments.json</div>
      <div class="muted" v-else-if="loading">读取中…</div>
      <div style="color:#b91c1c" v-if="err">{{ err }}</div>
    </div>
  </div>
</template>


