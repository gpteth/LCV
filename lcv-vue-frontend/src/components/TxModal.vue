<script setup lang="ts">
import { computed } from "vue";
import { useTxStore } from "@/stores/tx";
import { useWeb3 } from "@/stores/web3";
import { shortAddr } from "@/lib/format";

const props = defineProps<{ open: boolean }>();
const emit = defineEmits<{ (e: "close"): void }>();

const txs = useTxStore();
const web3 = useWeb3();

const rpc = computed(() => web3.rpcUrl);

function fmtTime(ms: number) {
  const d = new Date(ms);
  return d.toLocaleString();
}

async function copy(text: string) {
  try {
    await navigator.clipboard.writeText(text);
  } catch {
    // ignore
  }
}
</script>

<template>
  <div v-if="open" style="position:fixed; inset:0; background:rgba(0,0,0,.55); z-index:60" @click.self="emit('close')">
    <div class="card" style="max-width:980px; margin:40px auto; padding:16px">
      <div style="display:flex; justify-content:space-between; align-items:center; gap:10px">
        <div class="title" style="margin:0">交易记录（Tx Hash）</div>
        <div style="display:flex; gap:10px; align-items:center">
          <button class="btn" @click="txs.clear()">清空</button>
          <button class="btn" @click="emit('close')">关闭</button>
        </div>
      </div>

      <div class="muted" style="margin-top:8px">
        RPC: {{ rpc }}
      </div>

      <div class="card" style="margin-top:12px" v-if="txs.items.length === 0">
        <div class="muted">暂无交易。你点击“注册/投资/领取/结算”等按钮后，这里会出现对应的 txHash。</div>
      </div>

      <table class="table" v-else style="margin-top:12px">
        <thead>
          <tr>
            <th>时间</th>
            <th>动作</th>
            <th>状态</th>
            <th>hash</th>
            <th>命令</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="t in txs.items" :key="t.hash">
            <td class="muted">{{ fmtTime(t.at) }}</td>
            <td style="font-weight:800">{{ t.label }}</td>
            <td>
              <span v-if="t.status==='pending'" class="muted">pending</span>
              <span v-else-if="t.status==='confirmed'" style="color:#22c55e">confirmed</span>
              <span v-else style="color:#ef4444">failed</span>
              <div v-if="t.error" class="muted" style="margin-top:4px; max-width:420px; word-break:break-word">
                {{ t.error }}
              </div>
            </td>
            <td style="font-family:ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace">
              {{ t.hash }}
              <div class="muted">({{ shortAddr(t.hash) }})</div>
              <div style="margin-top:6px; display:flex; gap:8px; flex-wrap:wrap">
                <button class="btn" @click="copy(t.hash)">复制 hash</button>
              </div>
            </td>
            <td style="font-family:ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace; font-size:12px">
              <div>
                cast receipt {{ t.hash }} --rpc-url {{ rpc }}
              </div>
              <div style="margin-top:6px">
                <button class="btn" @click="copy(`cast receipt ${t.hash} --rpc-url ${rpc}`)">复制命令</button>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </div>
</template>


