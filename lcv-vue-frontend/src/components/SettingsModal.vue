<script setup lang="ts">
import { computed, ref, watch } from "vue";
import { useWeb3 } from "@/stores/web3";
import { shortAddr } from "@/lib/format";

const props = defineProps<{ open: boolean }>();
const emit = defineEmits<{ (e: "close"): void }>();

const web3 = useWeb3();

const rpcUrl = ref(web3.rpcUrl);
const chainId = ref(String(web3.chainId));
const deploymentsUrl = ref(web3.deploymentsUrl);
const err = ref<string | null>(null);
const loading = ref(false);

watch(
  () => props.open,
  (v) => {
    if (!v) return;
    rpcUrl.value = web3.rpcUrl;
    chainId.value = String(web3.chainId);
    deploymentsUrl.value = web3.deploymentsUrl;
    err.value = null;
  }
);

const deploymentsEntries = computed(() => Object.entries(web3.deployments || {}).sort((a, b) => a[0].localeCompare(b[0])));

async function save() {
  err.value = null;
  try {
    const cid = Number(chainId.value);
    if (!Number.isFinite(cid) || cid <= 0) throw new Error("CHAIN_ID 不合法");
    web3.setConfig({ rpcUrl: rpcUrl.value.trim(), chainId: cid, deploymentsUrl: deploymentsUrl.value.trim() });
    await web3.loadDeployments();
    await web3.refreshAccount();
    emit("close");
  } catch (e: any) {
    err.value = e?.message || String(e);
  }
}

async function reloadDeployments() {
  err.value = null;
  loading.value = true;
  try {
    await web3.loadDeployments();
    await web3.refreshAccount();
  } catch (e: any) {
    err.value = e?.message || String(e);
  } finally {
    loading.value = false;
  }
}
</script>

<template>
  <div v-if="open" style="position:fixed; inset:0; background:rgba(15,23,42,.45); z-index:50" @click.self="emit('close')">
    <div class="card" style="max-width:860px; margin:40px auto; padding:16px">
      <div style="display:flex; justify-content:space-between; align-items:center; gap:10px">
        <div class="title" style="margin:0">设置</div>
        <button class="btn" @click="emit('close')">关闭</button>
      </div>

      <div class="row" style="margin-top:12px">
        <div class="col">
          <div class="muted" style="margin-bottom:6px">RPC_URL</div>
          <input class="input" v-model="rpcUrl" />
        </div>
        <div class="col">
          <div class="muted" style="margin-bottom:6px">CHAIN_ID</div>
          <input class="input" v-model="chainId" />
        </div>
        <div class="col">
          <div class="muted" style="margin-bottom:6px">DEPLOYMENTS_URL</div>
          <input class="input" v-model="deploymentsUrl" />
        </div>
      </div>

      <div style="margin-top:12px; display:flex; gap:10px; flex-wrap:wrap">
        <button class="btn primary" @click="save">保存</button>
        <button class="btn" @click="reloadDeployments" :disabled="loading">重新加载 deployments</button>
        <button class="btn" @click="web3.ensureChain()">切链</button>
      </div>

      <div style="color:#b91c1c; margin-top:10px" v-if="err">{{ err }}</div>

      <div class="card" style="margin-top:12px">
        <div style="font-weight:800; margin-bottom:8px">当前账号</div>
        <div class="muted">account: {{ web3.account ?? "-" }}</div>
        <div class="muted">registered: {{ web3.isRegistered ? "yes" : "no" }}</div>
        <div class="muted">wallet: {{ web3.wallet ?? "-" }}</div>
        <div class="muted">level: {{ web3.level == null ? "-" : "V" + web3.level }}</div>
      </div>

      <div class="card" style="margin-top:12px">
        <div style="font-weight:800; margin-bottom:8px">deployments</div>
        <div class="muted" v-if="!web3.deployments">未加载</div>
        <table class="table" v-else>
          <thead>
            <tr>
              <th>key</th>
              <th>address</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="[k, v] in deploymentsEntries" :key="k">
              <td>{{ k }}</td>
              <td>{{ v }} <span class="muted">({{ shortAddr(v) }})</span></td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  </div>
</template>


