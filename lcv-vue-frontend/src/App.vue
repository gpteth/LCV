<script setup lang="ts">
import { onMounted, ref } from "vue";
import { useWeb3 } from "@/stores/web3";
import SettingsModal from "@/components/SettingsModal.vue";
import TxModal from "@/components/TxModal.vue";
import { useTxStore } from "@/stores/tx";

const web3 = useWeb3();
const settingsOpen = ref(false);
const txOpen = ref(false);
const txs = useTxStore();

onMounted(async () => {
  try {
    await web3.loadDeployments();
    await web3.refreshAccount();
    await web3.initWalletPassive();
  } catch {
    // ignore; user can still open and configure deployments.json
  }
});
</script>

<template>
  <div>
    <div class="topbar">
      <div class="brand">LCV Vue</div>
      <div class="nav">
        <RouterLink to="/earnings">债券收益</RouterLink>
        <RouterLink to="/referral-lock">推广锁仓</RouterLink>
        <RouterLink to="/team-lock">小区锁仓</RouterLink>
        <RouterLink to="/dashboard">债券社区</RouterLink>
        <RouterLink to="/bonds">债券理财</RouterLink>
        <RouterLink to="/bombpool">爆破池</RouterLink>
        <RouterLink to="/admin">管理设置</RouterLink>
      </div>
      <div style="display:flex; gap:10px; align-items:center">
        <div class="muted" style="font-size:12px">
          chain: {{ web3.connectedChainId ?? "-" }} / target: {{ web3.chainId }}
        </div>
        <button class="btn" @click="txOpen = true">
          交易{{ txs.pendingCount ? `(${txs.pendingCount})` : "" }}
        </button>
        <button class="btn" @click="settingsOpen = true">设置</button>
        <button class="btn" @click="web3.ensureChain()">切链</button>
        <button class="btn primary" @click="web3.connectWallet()">
          {{ web3.account ? web3.account.slice(0, 6) + "…" + web3.account.slice(-4) : "连接钱包" }}
        </button>
      </div>
    </div>

    <div class="container">
      <RouterView />
    </div>

    <SettingsModal :open="settingsOpen" @close="settingsOpen = false" />
    <TxModal :open="txOpen" @close="txOpen = false" />
  </div>
</template>


