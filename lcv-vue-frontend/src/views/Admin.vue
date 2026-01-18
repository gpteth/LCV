<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import { useTxStore } from "@/stores/tx";
import type { Address } from "@/lib/types";
import { shortAddr, toBigInt18, fromBigInt18 } from "@/lib/format";
import {
  LCV_TOKEN_ABI,
  ACCOUNT_MANAGER_ABI,
  NODE_MANAGER_ABI,
  BUY_NODE_ABI,
  THREE_BUY_NODE_ABI,
  ERC20_ABI,
  BOND_CORE_ABI,
  INTERACTION_CONTRACT_ABI
} from "@/lib/abis";

const web3 = useWeb3();
const txs = useTxStore();
const err = ref<string | null>(null);
const loading = ref(false);

type Tab = "token" | "account" | "node" | "dev";
const tab = ref<Tab>("token");

// ---- Token settings ----
const buyEnabled = ref<boolean | null>(null);
const sellEnabled = ref<boolean | null>(null);
const autoDistribute = ref<boolean | null>(null);
const nodeManager = ref<Address | null>(null);

const wlAddr = ref<string>("");
const wlStatus = ref<boolean>(true);
const wlIsExempt = ref<boolean | null>(null);

// ---- Account settings ----
const referrerForRegister = ref<string>("");
const oldUser = ref<string>("");
const newUser = ref<string>("");
const histEta = ref<string>("");
const histUsers = ref<string>(""); // one address per line
const histRefs = ref<string>(""); // one address per line

// ---- Node settings ----
const taxCaller = ref<Address | null>(null);
const purchaseCaller = ref<string>("");
const purchaseEnabled = ref(true);
const nodeType = ref<1 | 2>(1);
const nodeMaxSupply = ref("0");
const nodeRewardWeight = ref("1");

const buyContract = ref<"BuyNode" | "ThreeBuyNode">("BuyNode");
const buyAmount = ref("1");
const usdtToApprove = ref<string>("0");

// ---- Dev tools (local anvil only) ----
const devErr = ref<string | null>(null);
const devLoading = ref(false);
const autoRunAfterWarp = ref(true);
const autoRunMaxOps = ref("20");
const customSeconds = ref("86460");
const devChainOk = computed(() => [31337, 31338].includes(web3.chainId));
// 允许 localhost/127.0.0.1 以及常见内网段（方便把页面发给同事测试）
function isPrivateRpc(url: string) {
  const u = url.trim();
  // localhost / 127.x
  if (/^http:\/\/(localhost|127(\.\d{1,3}){3}):\d+/.test(u)) return true;
  // 10.x
  if (/^http:\/\/10(\.\d{1,3}){3}:\d+/.test(u)) return true;
  // 192.168.x
  if (/^http:\/\/192\.168(\.\d{1,3}){2}:\d+/.test(u)) return true;
  // 172.16 - 172.31
  const m = u.match(/^http:\/\/172\.(\d{1,2})\.(\d{1,3})\.(\d{1,3}):(\d+)/);
  if (m) {
    const s = Number(m[1]);
    if (Number.isFinite(s) && s >= 16 && s <= 31) return true;
  }
  return false;
}
const devRpcOk = computed(() => isPrivateRpc(web3.rpcUrl));
const devEnabled = computed(() => devChainOk.value && devRpcOk.value);
const devInfo = ref<{ blockNumber: number; ts: number; dayNow: number } | null>(null);

const dep = computed(() => web3.deployments || {});
const addr = (k: string) => (dep.value[k] as Address | undefined) || null;

async function devRpc(method: string, params: any[] = []) {
  const url = web3.rpcUrl.trim();
  const res = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: Date.now(), method, params })
  });
  const json = await res.json();
  if (json?.error) throw new Error(json.error?.message || JSON.stringify(json.error));
  return json?.result;
}

async function refreshDevInfo() {
  devErr.value = null;
  try {
    const b = await web3.readProvider.getBlock("latest");
    if (!b) throw new Error("Failed to read latest block");
    const ts = Number(b.timestamp || 0);
    devInfo.value = {
      blockNumber: b.number,
      ts,
      dayNow: Math.floor(ts / 86400)
    };
  } catch (e: any) {
    devErr.value = e?.message || String(e);
  }
}

async function maybeAutoRun() {
  if (!autoRunAfterWarp.value) return;
  if (!web3.deployments) throw new Error("deployments 未加载");
  if (!web3.account) throw new Error("请先连接钱包（右上角）");
  await web3.ensureChain();
  const icAddr = addr("InteractionContract");
  if (!icAddr) throw new Error("deployments 缺少 InteractionContract");
  const ic = await web3.contractWrite(icAddr, INTERACTION_CONTRACT_ABI);
  const maxOps = BigInt(autoRunMaxOps.value || "20");
  const tx = await ic.autoRun(maxOps);
  txs.addPending({ hash: tx.hash, label: `InteractionContract.autoRun(${maxOps.toString()})`, chainId: web3.connectedChainId, from: web3.account });
  await tx.wait();
  txs.markConfirmed(tx.hash);
}

async function warpSecondsTx(seconds: number) {
  devErr.value = null;
  if (!devEnabled.value) {
    throw new Error(`仅支持本地 Anvil：chainId=31337/31338 且 RPC 为 localhost/127.0.0.1\n当前 chainId=${web3.chainId}, rpcUrl=${web3.rpcUrl}`);
  }
  devLoading.value = true;
  try {
    const s = Math.max(0, Math.floor(seconds));
    await devRpc("evm_increaseTime", [s]);
    await devRpc("evm_mine", []);
    await refreshDevInfo();
    await maybeAutoRun();
  } catch (e: any) {
    devErr.value = e?.message || String(e);
  } finally {
    devLoading.value = false;
  }
}

async function warpDaysTx(days: number) {
  await warpSecondsTx(days * 86400 + 60); // +60s buffer
}

async function warpCustom() {
  const s = Number(customSeconds.value);
  if (!Number.isFinite(s)) throw new Error("请输入合法秒数");
  await warpSecondsTx(s);
}

async function warpToNext10dCheckpoint() {
  devErr.value = null;
  if (!devEnabled.value) throw new Error("仅支持本地 Anvil（31337/31338 + localhost RPC）");
  if (!web3.deployments) throw new Error("deployments 未加载");
  if (!web3.account) throw new Error("请先连接钱包（用于读取你的订单 startTime）");

  devLoading.value = true;
  try {
    const bcAddr = addr("BondCore");
    if (!bcAddr) throw new Error("deployments 缺少 BondCore");
    const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const ids = (await bc.getActiveBonds(web3.account)) as bigint[];
    if (!ids.length) throw new Error("你当前没有活跃订单");

    const b = await web3.readProvider.getBlock("latest");
    if (!b) throw new Error("Failed to read latest block");
    const nowTs = Number(b.timestamp || 0);
    let bestInc: number | null = null;

    for (const idBig of ids) {
      const id = Number(idBig);
      const bond = (await bc.bonds(idBig)) as any[];
      const pkg = Number(bond?.[1] ?? -1);
      const startTime = Number(bond?.[3] ?? 0);
      if (!startTime || startTime > nowTs) continue;
      if (pkg !== 1 && pkg !== 2) continue; // 仅 30/60 套餐
      const duration = pkg === 1 ? 30 : 60;
      const elapsedDays = Math.floor((nowTs - startTime) / 86400);
      const nextStage = (Math.floor(elapsedDays / 10) + 1) * 10;
      if (nextStage >= duration) continue; // 最后一轮不复投
      const targetTs = startTime + nextStage * 86400 + 120; // +buffer
      const inc = targetTs - nowTs;
      if (inc <= 0) {
        bestInc = 0;
        break;
      }
      if (bestInc == null || inc < bestInc) bestInc = inc;
    }

    if (bestInc == null) throw new Error("未找到可复投的下一次 10 天游标（可能都是10天套餐/已到最后阶段/无订单）");
    await warpSecondsTx(bestInc);
  } catch (e: any) {
    devErr.value = e?.message || String(e);
  } finally {
    devLoading.value = false;
  }
}

async function refresh() {
  err.value = null;
  if (!web3.deployments) return;
  loading.value = true;
  try {
    const lcvAddr = addr("LCVToken");
    const amAddr = addr("AccountManager");
    const nmAddr = addr("NodeManager");

    if (lcvAddr) {
      const lcv = web3.contractRead(lcvAddr, LCV_TOKEN_ABI);
      buyEnabled.value = (await lcv.buyEnabled()) as boolean;
      sellEnabled.value = (await lcv.sellEnabled()) as boolean;
      autoDistribute.value = (await lcv.autoDistributeNodeTax()) as boolean;
      nodeManager.value = (await lcv.nodeManager()) as Address;
    }
    if (nmAddr) {
      const nm = web3.contractRead(nmAddr, NODE_MANAGER_ABI);
      taxCaller.value = (await nm.taxCaller()) as Address;
    }
    if (wlAddr.value && lcvAddr) {
      const lcv = web3.contractRead(lcvAddr, LCV_TOKEN_ABI);
      wlIsExempt.value = (await lcv.taxExempt(wlAddr.value.trim())) as boolean;
    }
  } catch (e: any) {
    err.value = e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setBuy(flag: boolean) {
  err.value = null;
  await web3.ensureChain();
  const lcvAddr = addr("LCVToken");
  if (!lcvAddr) return (err.value = "deployments.json 缺少 LCVToken");
  loading.value = true;
  try {
    const lcv = await web3.contractWrite(lcvAddr, LCV_TOKEN_ABI);
    const tx = await lcv.setBuyEnabled(flag);
    txs.addPending({ hash: tx.hash, label: `LCVToken.setBuyEnabled(${flag})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setSell(flag: boolean) {
  err.value = null;
  await web3.ensureChain();
  const lcvAddr = addr("LCVToken");
  if (!lcvAddr) return (err.value = "deployments.json 缺少 LCVToken");
  loading.value = true;
  try {
    const lcv = await web3.contractWrite(lcvAddr, LCV_TOKEN_ABI);
    const tx = await lcv.setSellEnabled(flag);
    txs.addPending({ hash: tx.hash, label: `LCVToken.setSellEnabled(${flag})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setAuto(flag: boolean) {
  err.value = null;
  await web3.ensureChain();
  const lcvAddr = addr("LCVToken");
  if (!lcvAddr) return (err.value = "deployments.json 缺少 LCVToken");
  loading.value = true;
  try {
    const lcv = await web3.contractWrite(lcvAddr, LCV_TOKEN_ABI);
    const tx = await lcv.setAutoDistributeNodeTax(flag);
    txs.addPending({ hash: tx.hash, label: `LCVToken.setAutoDistributeNodeTax(${flag})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setWhitelist() {
  err.value = null;
  await web3.ensureChain();
  const lcvAddr = addr("LCVToken");
  if (!lcvAddr) return (err.value = "deployments.json 缺少 LCVToken");
  const a = wlAddr.value.trim();
  if (!a) return (err.value = "请输入地址");
  loading.value = true;
  try {
    const lcv = await web3.contractWrite(lcvAddr, LCV_TOKEN_ABI);
    const tx = await lcv.setTaxExempt(a, wlStatus.value);
    txs.addPending({ hash: tx.hash, label: `LCVToken.setTaxExempt(${shortAddr(a)}, ${wlStatus.value})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function migrateAccount() {
  err.value = null;
  await web3.ensureChain();
  const amAddr = addr("AccountManager");
  if (!amAddr) return (err.value = "deployments.json 缺少 AccountManager");
  const o = oldUser.value.trim();
  const n = newUser.value.trim();
  if (!o || !n) return (err.value = "请输入 oldUser/newUser");
  loading.value = true;
  try {
    const am = await web3.contractWrite(amAddr, ACCOUNT_MANAGER_ABI);
    const tx = await am.updateAccount(o, n);
    txs.addPending({ hash: tx.hash, label: `AccountManager.updateAccount(${shortAddr(o)}, ${shortAddr(n)})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function queueHist() {
  err.value = null;
  await web3.ensureChain();
  const amAddr = addr("AccountManager");
  if (!amAddr) return (err.value = "deployments.json 缺少 AccountManager");
  const eta = Number(histEta.value);
  if (!Number.isFinite(eta) || eta <= 0) return (err.value = "eta 请输入 unix timestamp");
  loading.value = true;
  try {
    const am = await web3.contractWrite(amAddr, ACCOUNT_MANAGER_ABI);
    const tx = await am.queueHistoricalSync(BigInt(eta));
    txs.addPending({ hash: tx.hash, label: `AccountManager.queueHistoricalSync(${eta})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function syncHist() {
  err.value = null;
  await web3.ensureChain();
  const amAddr = addr("AccountManager");
  if (!amAddr) return (err.value = "deployments.json 缺少 AccountManager");
  const users = histUsers.value.split("\n").map((x) => x.trim()).filter(Boolean);
  const refs = histRefs.value.split("\n").map((x) => x.trim()).filter(Boolean);
  if (users.length === 0) return (err.value = "users 不能为空");
  if (users.length !== refs.length) return (err.value = "users/referrers 行数必须一致");
  loading.value = true;
  try {
    const am = await web3.contractWrite(amAddr, ACCOUNT_MANAGER_ABI);
    const tx = await am.syncHistoricalAccounts(users, refs);
    txs.addPending({ hash: tx.hash, label: `AccountManager.syncHistoricalAccounts(n=${users.length})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setNodeConfig() {
  err.value = null;
  await web3.ensureChain();
  const nmAddr = addr("NodeManager");
  if (!nmAddr) return (err.value = "deployments.json 缺少 NodeManager");
  loading.value = true;
  try {
    const nm = await web3.contractWrite(nmAddr, NODE_MANAGER_ABI);
    const tx = await nm.setNodeConfig(nodeType.value, BigInt(nodeMaxSupply.value || "0"), BigInt(nodeRewardWeight.value || "1"));
    txs.addPending({ hash: tx.hash, label: `NodeManager.setNodeConfig(type=${nodeType.value})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setTaxCallerTx() {
  err.value = null;
  await web3.ensureChain();
  const nmAddr = addr("NodeManager");
  if (!nmAddr) return (err.value = "deployments.json 缺少 NodeManager");
  loading.value = true;
  try {
    const nm = await web3.contractWrite(nmAddr, NODE_MANAGER_ABI);
    const tx = await nm.setTaxCaller(purchaseCaller.value.trim());
    txs.addPending({ hash: tx.hash, label: `NodeManager.setTaxCaller(${shortAddr(purchaseCaller.value.trim())})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function setPurchaseCallerTx() {
  err.value = null;
  await web3.ensureChain();
  const nmAddr = addr("NodeManager");
  if (!nmAddr) return (err.value = "deployments.json 缺少 NodeManager");
  const c = purchaseCaller.value.trim();
  if (!c) return (err.value = "请输入 purchaseCaller 地址");
  loading.value = true;
  try {
    const nm = await web3.contractWrite(nmAddr, NODE_MANAGER_ABI);
    const tx = await nm.setPurchaseCaller(c, purchaseEnabled.value);
    txs.addPending({ hash: tx.hash, label: `NodeManager.setPurchaseCaller(${shortAddr(c)}, ${purchaseEnabled.value})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refresh();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function buyNode() {
  err.value = null;
  await web3.ensureChain();
  const key = buyContract.value;
  const buyAddr = addr(key);
  const usdtAddr = addr("USDT");
  if (!buyAddr) return (err.value = `deployments.json 缺少 ${key}`);
  if (!usdtAddr) return (err.value = "deployments.json 缺少 USDT（买节点用）");
  const amount = BigInt(buyAmount.value || "1");
  loading.value = true;
  try {
    // 先 approve USDT
    const approveAmt = toBigInt18(usdtToApprove.value || "0");
    if (approveAmt > 0n) {
      const usdt = await web3.contractWrite(usdtAddr, ERC20_ABI);
      const tx1 = await usdt.approve(buyAddr, approveAmt);
      txs.addPending({ hash: tx1.hash, label: `USDT.approve(${buyContract.value})`, chainId: web3.connectedChainId, from: web3.account });
      await tx1.wait();
      txs.markConfirmed(tx1.hash);
    }
    const abi = key === "BuyNode" ? BUY_NODE_ABI : THREE_BUY_NODE_ABI;
    const bn = await web3.contractWrite(buyAddr, abi);
    const tx2 = await bn.buyNode(nodeType.value, amount);
    txs.addPending({ hash: tx2.hash, label: `${buyContract.value}.buyNode(type=${nodeType.value}, amount=${amount.toString()})`, chainId: web3.connectedChainId, from: web3.account });
    await tx2.wait();
    txs.markConfirmed(tx2.hash);
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

watchEffect(() => {
  void refresh();
  void refreshDevInfo();
});
</script>

<template>
  <div class="card">
    <div class="title">管理设置（owner/管理员用）</div>

    <div class="tabs" style="margin-bottom:12px">
      <button class="tab" :class="{ active: tab === 'token' }" @click="tab = 'token'">代币限制</button>
      <button class="tab" :class="{ active: tab === 'account' }" @click="tab = 'account'">账号与节点处理</button>
      <button class="tab" :class="{ active: tab === 'node' }" @click="tab = 'node'">节点购买/配置</button>
      <button class="tab" :class="{ active: tab === 'dev' }" @click="tab = 'dev'">开发工具</button>
    </div>

    <div class="card" style="margin-bottom:12px">
      <div class="muted">提示：这些操作大多是 onlyOwner，若当前账号不是 owner 会直接 revert。</div>
      <div style="margin-top:10px; display:flex; gap:10px; flex-wrap:wrap">
        <button class="btn" @click="web3.connectWallet()">连接钱包</button>
        <button class="btn" @click="web3.ensureChain()">切链</button>
        <button class="btn" @click="web3.loadDeployments()">重载 deployments</button>
        <button class="btn" @click="refresh" :disabled="loading">刷新</button>
      </div>
      <div style="color:#b91c1c; margin-top:10px" v-if="err">{{ err }}</div>
    </div>

    <!-- Token -->
    <div class="card" v-if="tab === 'token'">
      <div style="font-weight:800; margin-bottom:10px">LCV 交易开关 + 白名单</div>
      <div class="row">
        <div class="col">
          <div class="muted">buyEnabled（默认应为 false）</div>
          <div class="v">{{ buyEnabled == null ? "-" : String(buyEnabled) }}</div>
          <button class="btn" style="margin-top:8px" @click="setBuy(true)" :disabled="loading">开启买</button>
          <button class="btn" style="margin-top:8px; margin-left:8px" @click="setBuy(false)" :disabled="loading">关闭买</button>
        </div>
        <div class="col">
          <div class="muted">sellEnabled（默认应为 true）</div>
          <div class="v">{{ sellEnabled == null ? "-" : String(sellEnabled) }}</div>
          <button class="btn" style="margin-top:8px" @click="setSell(true)" :disabled="loading">开启卖</button>
          <button class="btn" style="margin-top:8px; margin-left:8px" @click="setSell(false)" :disabled="loading">关闭卖</button>
        </div>
        <div class="col">
          <div class="muted">autoDistributeNodeTax</div>
          <div class="v">{{ autoDistribute == null ? "-" : String(autoDistribute) }}</div>
          <button class="btn" style="margin-top:8px" @click="setAuto(true)" :disabled="loading">开启自动分配</button>
          <button class="btn" style="margin-top:8px; margin-left:8px" @click="setAuto(false)" :disabled="loading">关闭自动分配</button>
        </div>
        <div class="col">
          <div class="muted">LCV.nodeManager</div>
          <div style="font-weight:800">{{ nodeManager ?? "-" }}</div>
        </div>
      </div>

      <div class="card" style="margin-top:12px">
        <div style="font-weight:800; margin-bottom:8px">白名单（taxExempt）</div>
        <div class="row" style="align-items:center">
          <div class="col">
            <input class="input" v-model="wlAddr" placeholder="地址" />
            <div class="muted" style="margin-top:6px">当前：{{ wlIsExempt == null ? "-" : String(wlIsExempt) }}</div>
          </div>
          <div class="col">
            <label style="display:flex; gap:10px; align-items:center">
              <input type="checkbox" v-model="wlStatus" />
              <span>设置为免税/可买（勾选=true；取消=false）</span>
            </label>
            <div style="margin-top:10px">
              <button class="btn primary" @click="setWhitelist" :disabled="loading">提交</button>
            </div>
          </div>
        </div>
      </div>
    </div>

    <!-- Account -->
    <div class="card" v-if="tab === 'account'">
      <div style="font-weight:800; margin-bottom:10px">账号同步 / 账号迁移（合约改号）</div>

      <div class="card" style="margin-bottom:12px">
        <div style="font-weight:800; margin-bottom:6px">账号迁移（updateAccount）</div>
        <div class="row">
          <div class="col">
            <div class="muted">oldUser</div>
            <input class="input" v-model="oldUser" placeholder="0x..." />
          </div>
          <div class="col">
            <div class="muted">newUser</div>
            <input class="input" v-model="newUser" placeholder="0x..." />
          </div>
          <div class="col" style="display:flex; align-items:end">
            <button class="btn primary" @click="migrateAccount" :disabled="loading">执行迁移</button>
          </div>
        </div>
        <div class="muted" style="margin-top:8px">
          说明：这是合约侧“改号/迁移推荐关系+节点”的入口（资产不自动搬运）。
        </div>
      </div>

      <div class="card">
        <div style="font-weight:800; margin-bottom:6px">历史账号同步（queue/sync）</div>
        <div class="row">
          <div class="col">
            <div class="muted">eta（unix timestamp，至少延后1小时）</div>
            <input class="input" v-model="histEta" placeholder="例如 1760000000" />
            <div style="margin-top:10px; display:flex; gap:10px; flex-wrap:wrap">
              <button class="btn" @click="queueHist" :disabled="loading">queue</button>
              <button class="btn" @click="syncHist" :disabled="loading">sync</button>
            </div>
          </div>
          <div class="col">
            <div class="muted">users（每行一个）</div>
            <textarea class="input" style="min-height:120px" v-model="histUsers"></textarea>
          </div>
          <div class="col">
            <div class="muted">referrers（每行一个，对应 users）</div>
            <textarea class="input" style="min-height:120px" v-model="histRefs"></textarea>
          </div>
        </div>
      </div>
    </div>

    <!-- Node -->
    <div class="card" v-if="tab === 'node'">
      <div style="font-weight:800; margin-bottom:10px">节点配置 + 买节点（两个入口合约）</div>

      <div class="card" style="margin-bottom:12px">
        <div style="font-weight:800; margin-bottom:6px">NodeManager 配置</div>
        <div class="row">
          <div class="col">
            <div class="muted">taxCaller（当前）</div>
            <div style="font-weight:800">{{ taxCaller ?? "-" }}</div>
          </div>
          <div class="col">
            <div class="muted">purchaseCaller 地址</div>
            <input class="input" v-model="purchaseCaller" placeholder="BuyNode/ThreeBuyNode 地址" />
            <label style="display:flex; gap:10px; align-items:center; margin-top:8px">
              <input type="checkbox" v-model="purchaseEnabled" />
              <span>enabled</span>
            </label>
            <div style="margin-top:10px; display:flex; gap:10px; flex-wrap:wrap">
              <button class="btn" @click="setPurchaseCallerTx" :disabled="loading">setPurchaseCaller</button>
              <button class="btn" @click="setTaxCallerTx" :disabled="loading">setTaxCaller</button>
            </div>
          </div>
        </div>
      </div>

      <div class="card" style="margin-bottom:12px">
        <div style="font-weight:800; margin-bottom:6px">节点类型配置（setNodeConfig）</div>
        <div class="row">
          <div class="col">
            <div class="muted">nodeType</div>
            <select class="input" v-model="nodeType">
              <option :value="1">小节点(1)</option>
              <option :value="2">大节点(2)</option>
            </select>
          </div>
          <div class="col">
            <div class="muted">maxSupply</div>
            <input class="input" v-model="nodeMaxSupply" />
          </div>
          <div class="col">
            <div class="muted">rewardWeight</div>
            <input class="input" v-model="nodeRewardWeight" />
          </div>
          <div class="col" style="display:flex; align-items:end">
            <button class="btn primary" @click="setNodeConfig" :disabled="loading">提交</button>
          </div>
        </div>
      </div>

      <div class="card">
        <div style="font-weight:800; margin-bottom:6px">买节点（BuyNode / ThreeBuyNode）</div>
        <div class="row">
          <div class="col">
            <div class="muted">入口合约</div>
            <select class="input" v-model="buyContract">
              <option value="BuyNode">BuyNode</option>
              <option value="ThreeBuyNode">ThreeBuyNode</option>
            </select>
            <div class="muted" style="margin-top:6px">
              address: {{ addr(buyContract) ?? "-" }}
            </div>
          </div>
          <div class="col">
            <div class="muted">购买份数 amount</div>
            <input class="input" v-model="buyAmount" />
            <div class="muted" style="margin-top:6px">nodeType 1=小节点，2=大节点</div>
          </div>
          <div class="col">
            <div class="muted">USDT approve 数量（U，18位；填0则跳过approve）</div>
            <input class="input" v-model="usdtToApprove" placeholder="例如 1000" />
            <div style="margin-top:10px">
              <button class="btn primary" @click="buyNode" :disabled="loading">购买节点</button>
            </div>
          </div>
        </div>
        <div class="muted" style="margin-top:8px">
          说明：你的“中心化收款/拉起钱包扣款/记录份数”逻辑在合约侧由 BuyNode/ThreeBuyNode + NodeManager 完成；前端只负责 approve + buyNode 调用。
        </div>
      </div>
    </div>

    <!-- Dev (local only) -->
    <div class="card" v-if="tab === 'dev'">
      <div style="font-weight:800; margin-bottom:10px">开发工具（仅本地 Anvil：31337/31338）</div>

      <div class="card" style="margin-bottom:12px">
        <div class="muted">仅当 chainId=31337/31338 且 Settings 里的 RPC_URL 是 localhost/127.0.0.1 时可用（调用 evm_increaseTime/evm_mine）。</div>
        <div class="muted" style="margin-top:6px">当前：chainId={{ web3.chainId }} / rpc={{ web3.rpcUrl }}</div>
        <div class="muted" style="margin-top:6px" v-if="devInfo">
          latest block={{ devInfo.blockNumber.toString() }} / ts={{ devInfo.ts }} / dayNow={{ devInfo.dayNow }}
        </div>
        <div style="color:#b91c1c; margin-top:10px" v-if="devErr">{{ devErr }}</div>
        <div class="row" style="margin-top:10px; gap:10px; flex-wrap:wrap">
          <button class="btn" @click="refreshDevInfo" :disabled="devLoading">刷新时间</button>
          <button class="btn" @click="warpDaysTx(1)" :disabled="devLoading || !devEnabled">+1天</button>
          <button class="btn" @click="warpDaysTx(10)" :disabled="devLoading || !devEnabled">+10天</button>
          <button class="btn" @click="warpDaysTx(30)" :disabled="devLoading || !devEnabled">+30天</button>
          <button class="btn" @click="warpDaysTx(60)" :disabled="devLoading || !devEnabled">+60天</button>
          <button class="btn primary" @click="warpToNext10dCheckpoint" :disabled="devLoading || !devEnabled">
            快进到下一次 10 天游标复投点
          </button>
        </div>
      </div>

      <div class="card">
        <div style="font-weight:800; margin-bottom:6px">可选：快进后自动触发 autoRun</div>
        <label style="display:flex; gap:10px; align-items:center">
          <input type="checkbox" v-model="autoRunAfterWarp" />
          <span>快进后自动调用 InteractionContract.autoRun(maxOps)（会弹钱包确认）</span>
        </label>
        <div class="row" style="margin-top:10px; align-items:end">
          <div class="col">
            <div class="muted">maxOps</div>
            <input class="input" v-model="autoRunMaxOps" />
          </div>
          <div class="col">
            <div class="muted">自定义快进秒数</div>
            <input class="input" v-model="customSeconds" />
          </div>
          <div class="col" style="display:flex; align-items:end; gap:10px">
            <button class="btn" @click="warpCustom" :disabled="devLoading || !devEnabled">按秒快进</button>
          </div>
        </div>

        <div class="muted" style="margin-top:10px">
          说明：生产链不会支持 evm_* 方法；本工具只在本地链显示/可用，避免误用。
        </div>
      </div>
    </div>
  </div>
</template>


