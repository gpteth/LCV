<script setup lang="ts">
import { computed, ref, watchEffect } from "vue";
import { useWeb3 } from "@/stores/web3";
import { useTxStore } from "@/stores/tx";
import type { Address } from "@/lib/types";
import { tsSecToBeijing, fromBigInt18, toBigInt18 } from "@/lib/format";
import { ACCOUNT_MANAGER_ABI, BOND_CORE_ABI, BOND_PACKAGES_ABI, ORACLE_ABI, ERC20_ABI, USER_WALLET_ABI } from "@/lib/abis";

const web3 = useWeb3();
const txs = useTxStore();
const err = ref<string | null>(null);
const loading = ref(false);

const referrerInput = ref<string>("");

const packageId = ref<0 | 1 | 2>(0);
const amountUInput = ref("300");
const bonds = ref<number[]>([]);
const bondDetails = ref<Record<number, any>>({});
const claimables = ref<Record<number, { principalU: bigint; interestU: bigint }>>({});

const pkgLabels = [
  "10天，AI流动性债券",
  "30天，BOOST流动性债券",
  "60天，ALPHA流动性债券"
];

// 支付来源：钱包 EPH 或 “未领取余额(U)”（当前可领取本金+利息；先扣本金，不够再扣利息）
const paySource = ref<"wallet" | "internal">("wallet");
const internalBalanceU = ref<bigint>(0n);

const amountU = computed(() => toBigInt18(amountUInput.value));

// ---- 全网利率增长显示（上线时间 + 每60天增长一次，最多2次）----
const pkgRateWad = ref<[bigint, bigint, bigint]>([0n, 0n, 0n]);
const launchTime = ref<bigint>(0n);
const chainNowTs = ref<bigint>(0n);
const growthPeriod = 60n * 24n * 60n * 60n; // 60 days
const maxSteps = 2n;

const growthSteps = computed(() => {
  if (launchTime.value === 0n || chainNowTs.value <= launchTime.value) return 0n;
  const s = (chainNowTs.value - launchTime.value) / growthPeriod;
  return s > maxSteps ? maxSteps : s;
});
const nextGrowthTs = computed(() => {
  if (launchTime.value === 0n) return 0n;
  const s = growthSteps.value;
  if (s >= maxSteps) return 0n;
  return launchTime.value + (s + 1n) * growthPeriod;
});
const launchBeijing = computed(() => (launchTime.value === 0n ? "-" : tsSecToBeijing(launchTime.value)));
const nextGrowthBeijing = computed(() => (nextGrowthTs.value === 0n ? "-" : tsSecToBeijing(nextGrowthTs.value)));
const ratePct = (wad: bigint) => (Number(wad) / 1e18 * 100).toFixed(2) + "%/天";
const bondRatePct = (wadLike: any) => ratePct(BigInt(wadLike ?? 0n));

async function refreshList() {
  err.value = null;
  if (!web3.deployments || !web3.account) return;
  const bcAddr = web3.deployments["BondCore"] as Address;
  if (!bcAddr) return;
  loading.value = true;
  try {
    const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const ids = (await bc.getActiveBonds(web3.account)) as bigint[];
    bonds.value = ids.map((x) => Number(x));
    const reads = await Promise.all(
      bonds.value.map(async (id) => {
        const b = await bc.bonds(id);
        const c = await bc.getClaimable(id);
        return { id, b, c };
      })
    );
    const bd: Record<number, any> = {};
    const cl: Record<number, { principalU: bigint; interestU: bigint }> = {};
    for (const r of reads) {
      bd[r.id] = r.b;
      cl[r.id] = { principalU: r.c[0] as bigint, interestU: r.c[1] as bigint };
    }
    bondDetails.value = bd;
    claimables.value = cl;

    // 同步内部余额显示（可选）
    await refreshInternalBalance();
  } catch (e: any) {
    err.value = e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function refreshInternalBalance() {
  if (!web3.deployments || !web3.account) return;
  try {
    const bcAddr = web3.deployments["BondCore"] as Address;
    if (!bcAddr) return;
    const bc = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const [, , totalU] = (await bc.getInternalBalanceU(web3.account)) as [bigint, bigint, bigint];
    internalBalanceU.value = totalU ?? 0n;
  } catch {
    // ignore（旧合约/地址不匹配时不阻塞页面）
    internalBalanceU.value = 0n;
  }
}

async function ensureWalletAuthorizedForBondCore(bcAddr: Address) {
  if (!web3.account) throw new Error("请先连接钱包");
  if (!web3.wallet) throw new Error("未获取到 UserWallet（请先注册并刷新）");
  const walletAddr = web3.wallet as Address;
  await web3.assertDeployed(walletAddr, "UserWallet");
  const wRead = web3.contractRead(walletAddr, USER_WALLET_ABI);
  const ok = (await wRead.authorizedContracts(bcAddr)) as boolean;
  if (ok) return;
  const wWrite = await web3.contractWrite(walletAddr, USER_WALLET_ABI);
  const tx = await wWrite.setAuthorizedSystemContract(bcAddr, true);
  txs.addPending({ hash: tx.hash, label: "UserWallet.setAuthorizedSystemContract(BondCore,true)", chainId: web3.connectedChainId, from: web3.account });
  await tx.wait();
  txs.markConfirmed(tx.hash);
}

async function createBond() {
  err.value = null;
  if (!web3.account) {
    err.value = "请先连接钱包（右上角“连接钱包”）";
    return;
  }
  if (!web3.deployments) {
    err.value =
      "deployments 未加载：请点右上角“设置”→确认 DEPLOYMENTS_URL（例如 31337 用 /deployments.json；31338 用 /deployments-8559.json）→点“重新加载 deployments”。";
    return;
  }
  if (!web3.isRegistered) {
    err.value = "请先注册账号（AccountManager.register）";
    return;
  }
  loading.value = true;
  try {
    await web3.ensureChain();
    const bcAddr = web3.deployments["BondCore"] as Address;
    const oracleAddr = web3.deployments["PriceOracle"] as Address;
    const ephAddr = web3.deployments["EPHToken"] as Address;
    if (!bcAddr || !oracleAddr || !ephAddr) throw new Error("deployments.json 缺少 BondCore/PriceOracle/EPHToken");

    const bcWrite = await web3.contractWrite(bcAddr, BOND_CORE_ABI);
    const useInternal = paySource.value === "internal";
    if (useInternal) {
      // ✅ 未领取余额支付（合约钱包模型）：需要先授权 BondCore 操作 UserWallet（只需一次）
      await ensureWalletAuthorizedForBondCore(bcAddr);
      const tx = await bcWrite.createBond(packageId.value, amountU.value, true);
      txs.addPending({ hash: tx.hash, label: `createBond(useInternal=true, pkg=${packageId.value}, U=${amountUInput.value})`, chainId: web3.connectedChainId, from: web3.account });
      await tx.wait();
      txs.markConfirmed(tx.hash);
    } else {
      // ✅ 钱包 EPH 支付：需要 approve
      const oracle = web3.contractRead(oracleAddr, ORACLE_ABI);
      const ephNeeded = (await oracle.getEPHAmountForU(amountU.value)) as bigint;
      await ensureEphAllowance(ephAddr, bcAddr, ephNeeded);
      const tx = await bcWrite.createBond(packageId.value, amountU.value, false);
      txs.addPending({ hash: tx.hash, label: `createBond(useInternal=false, pkg=${packageId.value}, U=${amountUInput.value})`, chainId: web3.connectedChainId, from: web3.account });
      await tx.wait();
      txs.markConfirmed(tx.hash);
    }

    await refreshList();
  } catch (e: any) {
    // 尝试把最近一条 pending 标记为 failed（如果用户想看错误）
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

// =============== 复投辅助：检查 allowance，不够就先 approve ===============
async function ensureEphAllowance(ephAddr: Address, spender: Address, needed: bigint) {
  if (!web3.account) throw new Error("请先连接钱包");
  const ephRead = web3.contractRead(ephAddr, ERC20_ABI);
  const cur = (await ephRead.allowance(web3.account, spender)) as bigint;
  if (cur >= needed) return;
  const ephWrite = await web3.contractWrite(ephAddr, ERC20_ABI);
  const tx = await ephWrite.approve(spender, needed);
  txs.addPending({ hash: tx.hash, label: "EPH approve(BondCore)", chainId: web3.connectedChainId, from: web3.account });
  await tx.wait();
  txs.markConfirmed(tx.hash);
}

async function claimPrincipal(id: number) {
  err.value = null;
  if (!web3.deployments) return;
  await web3.ensureChain();
  loading.value = true;
  try {
    const bcAddr = web3.deployments["BondCore"] as Address;
    const bc = await web3.contractWrite(bcAddr, BOND_CORE_ABI);
    const tx = await bc.claimPrincipal(id);
    txs.addPending({ hash: tx.hash, label: `claimPrincipal(bondId=${id})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refreshList();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function claimInterest(id: number) {
  err.value = null;
  if (!web3.deployments) return;
  await web3.ensureChain();
  loading.value = true;
  try {
    const bcAddr = web3.deployments["BondCore"] as Address;
    const bc = await web3.contractWrite(bcAddr, BOND_CORE_ABI);
    const tx = await bc.claimInterest(id);
    txs.addPending({ hash: tx.hash, label: `claimInterest(bondId=${id})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refreshList();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function reinvest(id: number) {
  err.value = null;
  loading.value = true;
  try {
    if (!web3.account) throw new Error("请先连接钱包（右上角“连接钱包”）");
    if (!web3.deployments) throw new Error("deployments 未加载：请先在“设置”里重新加载 deployments.json");
    if (!web3.isRegistered) throw new Error("请先注册账号（AccountManager.register）");
    await web3.ensureChain();

    const bcAddr = web3.deployments["BondCore"] as Address;
    const oracleAddr = web3.deployments["PriceOracle"] as Address;
    const ephAddr = web3.deployments["EPHToken"] as Address;
    if (!bcAddr || !oracleAddr || !ephAddr) throw new Error("deployments.json 缺少 BondCore/PriceOracle/EPHToken");

    // 1) 先判断当前订单是否“到可复投阶段”
    const bcRead = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const [ok, reinvestU, stage] = (await bcRead.canReinvest(id)) as [boolean, bigint, bigint];
    if (!ok || reinvestU <= 0n) {
      throw new Error(`当前不可复投：bondId=${id}（提示：需满10天一个阶段，且不是最后阶段；也不能重复复投） stage=${stage.toString()}`);
    }

    const useInternal = paySource.value === "internal";
    if (useInternal) {
      await ensureWalletAuthorizedForBondCore(bcAddr);
    }
    if (!useInternal) {
      // 2) 计算需要支付的 EPH（reinvestU 是 U，需通过 Oracle 换算成 EPH）
      const oracle = web3.contractRead(oracleAddr, ORACLE_ABI);
      const ephNeeded = (await oracle.getEPHAmountForU(reinvestU)) as bigint;
      if (ephNeeded <= 0n) throw new Error("ephNeeded=0：Oracle 返回异常");

      // 3) 复投本质是 BondCore 从你的钱包 transferFrom EPH，所以需要 approve BondCore
      await ensureEphAllowance(ephAddr, bcAddr, ephNeeded);
    }

    // 4) 发起复投交易（useInternal=true 会从“未领取余额(U)”扣款）
    const bcWrite = await web3.contractWrite(bcAddr, BOND_CORE_ABI);
    const tx = await bcWrite.reinvest(id, useInternal);
    txs.addPending({ hash: tx.hash, label: `reinvest(bondId=${id}, stage=${stage.toString()})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await refreshList();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

// 一键复投：按套餐分组，30天/60天各最多 1 笔交易（若选择钱包支付，可能还需 approve）
async function reinvestAll() {
  err.value = null;
  loading.value = true;
  try {
    if (!web3.account) throw new Error("请先连接钱包（右上角“连接钱包”）");
    if (!web3.deployments) throw new Error("deployments 未加载：请先在“设置”里重新加载 deployments.json");
    if (!web3.isRegistered) throw new Error("请先注册账号（AccountManager.register）");
    await web3.ensureChain();

    const bcAddr = web3.deployments["BondCore"] as Address;
    const oracleAddr = web3.deployments["PriceOracle"] as Address;
    const ephAddr = web3.deployments["EPHToken"] as Address;
    if (!bcAddr || !oracleAddr || !ephAddr) throw new Error("deployments.json 缺少 BondCore/PriceOracle/EPHToken");

    const bcRead = web3.contractRead(bcAddr, BOND_CORE_ABI);
    const oracle = web3.contractRead(oracleAddr, ORACLE_ABI);
    const useInternal = paySource.value === "internal";
    if (useInternal) {
      await ensureWalletAuthorizedForBondCore(bcAddr);
    }

    // 逐个读取 canReinvest，并按套餐分组（30天=1，60天=2）
    const idsPkg1: number[] = [];
    const idsPkg2: number[] = [];
    let ephNeedPkg1 = 0n;
    let ephNeedPkg2 = 0n;
    let totalReinvestU1 = 0n;
    let totalReinvestU2 = 0n;

    await Promise.all(
      bonds.value.map(async (id) => {
        const pkg = Number(bondDetails.value?.[id]?.[1] ?? -1);
        if (pkg !== 1 && pkg !== 2) return; // 10天套餐不可复投
        const [ok, reinvestU] = (await bcRead.canReinvest(id)) as [boolean, bigint, bigint];
        if (!ok || reinvestU <= 0n) return;
        if (pkg === 1) {
          idsPkg1.push(id);
          totalReinvestU1 += reinvestU;
        } else {
          idsPkg2.push(id);
          totalReinvestU2 += reinvestU;
        }
        if (!useInternal) {
          const ephNeeded = (await oracle.getEPHAmountForU(reinvestU)) as bigint;
          if (ephNeeded <= 0n) return;
          if (pkg === 1) ephNeedPkg1 += ephNeeded;
          else ephNeedPkg2 += ephNeeded;
        }
      })
    );

    if (idsPkg1.length === 0 && idsPkg2.length === 0) {
      throw new Error("当前没有“可复投”的订单（需满10天一个阶段，且不是最后阶段；仅30/60天套餐有复投）");
    }

    // ✅ 用合约 batch 接口：每个套餐最多 1 笔交易（如果你同时有 30 和 60，会最多弹 2 次确认）
    // 注意：你当前链上合约如果还没重新部署（不含 batch 方法），这里会报错；需要重新部署并同步 deployments.json
    const bcWrite = await web3.contractWrite(bcAddr, BOND_CORE_ABI);

    if (idsPkg1.length > 0) {
      if (!useInternal) await ensureEphAllowance(ephAddr, bcAddr, ephNeedPkg1);
      const tx = await bcWrite.batchReinvestByPackage(1, idsPkg1, useInternal);
      txs.addPending({ hash: tx.hash, label: `batchReinvest(pkg=30d, n=${idsPkg1.length}, internal=${useInternal})`, chainId: web3.connectedChainId, from: web3.account });
      await tx.wait();
      txs.markConfirmed(tx.hash);
    }
    if (idsPkg2.length > 0) {
      if (!useInternal) await ensureEphAllowance(ephAddr, bcAddr, ephNeedPkg2);
      const tx = await bcWrite.batchReinvestByPackage(2, idsPkg2, useInternal);
      txs.addPending({ hash: tx.hash, label: `batchReinvest(pkg=60d, n=${idsPkg2.length}, internal=${useInternal})`, chainId: web3.connectedChainId, from: web3.account });
      await tx.wait();
      txs.markConfirmed(tx.hash);
    }

    await refreshList();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function register() {
  err.value = null;
  if (!web3.account) {
    err.value = "请先连接钱包（右上角“连接钱包”）";
    return;
  }
  if (!web3.deployments) {
    err.value =
      "deployments 未加载：请点右上角“设置”→确认 DEPLOYMENTS_URL（例如 31337 用 /deployments.json；31338 用 /deployments-8559.json）→点“重新加载 deployments”。";
    return;
  }
  loading.value = true;
  try {
    await web3.ensureChain();
    const amAddr = web3.deployments["AccountManager"] as Address;
    if (!amAddr) throw new Error("deployments.json 缺少 AccountManager");
    const referrer = (referrerInput.value?.trim() || "0x0000000000000000000000000000000000000000") as Address;
    const am = await web3.contractWrite(amAddr, ACCOUNT_MANAGER_ABI);
    // 手动设置 gasLimit 避免 gas estimation 失败
    const tx = await am.register(referrer, { gasLimit: 500000 });
    txs.addPending({ hash: tx.hash, label: `register(ref=${referrerInput.value?.trim() || "0x0"})`, chainId: web3.connectedChainId, from: web3.account });
    await tx.wait();
    txs.markConfirmed(tx.hash);
    await web3.refreshAccount();
    await refreshList();
  } catch (e: any) {
    err.value = e?.shortMessage || e?.message || String(e);
  } finally {
    loading.value = false;
  }
}

async function refreshRates() {
  if (!web3.deployments) return;
  const bpkgAddr = web3.deployments["BondPackages"] as Address;
  if (!bpkgAddr) return;
  try {
    const bpkg = web3.contractRead(bpkgAddr, BOND_PACKAGES_ABI);
    const [p0, p1, p2, lt] = await Promise.all([
      bpkg.getPackage(0),
      bpkg.getPackage(1),
      bpkg.getPackage(2),
      bpkg.launchTime()
    ]);
    pkgRateWad.value = [p0.dailyRateWad as bigint, p1.dailyRateWad as bigint, p2.dailyRateWad as bigint];
    launchTime.value = lt as bigint;

    // 读链上最新区块时间（用于计算增长档位/倒计时）
    const b = await web3.readProvider.getBlock("latest");
    chainNowTs.value = BigInt((b?.timestamp as number) || 0);
  } catch {
    // ignore
  }
}

watchEffect(() => {
  void refreshList();
  void refreshRates();
});
</script>

<template>
  <div class="card">
    <div class="title">债券理财套餐</div>

    <div class="card" style="margin-bottom:12px">
      <div style="font-weight:800; margin-bottom:8px">全网利率增长（只影响新下单）</div>
      <div class="row">
        <div class="col">
          <div class="muted">上线时间（首笔入金触发）</div>
          <div class="v" style="font-size:16px">{{ launchTime === 0n ? "未开始" : launchTime.toString() }}</div>
          <div class="muted" style="margin-top:6px">北京时间：{{ launchTime === 0n ? "-" : launchBeijing }}</div>
        </div>
        <div class="col">
          <div class="muted">当前增长次数</div>
          <div class="v" style="font-size:16px">{{ growthSteps.toString() }} / 2</div>
          <div class="muted" style="margin-top:6px">规则：每60天涨一次，最多2次</div>
        </div>
        <div class="col">
          <div class="muted">下次增长</div>
          <div class="v" style="font-size:16px">{{ nextGrowthTs === 0n ? "已封顶/未开始" : nextGrowthTs.toString() }}</div>
          <div class="muted" style="margin-top:6px">北京时间：{{ nextGrowthTs === 0n ? "-" : nextGrowthBeijing }}</div>
        </div>
      </div>
      <div class="row" style="margin-top:10px">
        <div class="col">
          <div class="muted">10天：不增长</div>
          <div style="font-weight:800">{{ ratePct(pkgRateWad[0]) }}</div>
        </div>
        <div class="col">
          <div class="muted">30天：1.2% → 1.3% → 1.4%</div>
          <div style="font-weight:800">{{ ratePct(pkgRateWad[1]) }}</div>
        </div>
        <div class="col">
          <div class="muted">60天：1.4% → 1.5% → 1.6%</div>
          <div style="font-weight:800">{{ ratePct(pkgRateWad[2]) }}</div>
        </div>
      </div>
    </div>

    <div class="card" style="margin-bottom:12px" v-if="web3.account">
      <div style="display:flex; justify-content:space-between; gap:10px; flex-wrap:wrap; align-items:center">
        <div>
          <div style="font-weight:800">账号状态</div>
          <div class="muted">registered: {{ web3.isRegistered ? "yes" : "no" }}</div>
          <div class="muted">wallet: {{ web3.wallet ?? "-" }}</div>
          <div class="muted">level: {{ web3.level == null ? "-" : "V" + web3.level }}</div>
        </div>
        <div v-if="!web3.isRegistered" style="display:flex; gap:10px; align-items:center; flex-wrap:wrap">
          <input class="input" style="min-width:320px" v-model="referrerInput" placeholder="推荐人地址（可空，默认为0）" />
          <button class="btn primary" @click="register" :disabled="loading || !web3.deployments">注册</button>
        </div>
      </div>
      <!-- 把错误提示放到注册区域附近：避免“点了没反应”的错觉 -->
      <div style="color:#b91c1c; margin-top:10px" v-if="err">{{ err }}</div>
    </div>

    <div class="card" style="margin-bottom:12px">
      <div class="row" style="align-items:center">
        <div class="col">
          <div class="muted" style="margin-bottom:6px">选择套餐</div>
          <div style="display:flex; flex-direction:column; gap:10px">
            <label v-for="(t, idx) in pkgLabels" :key="idx" style="display:flex; gap:10px; align-items:center">
              <input type="radio" :value="idx" v-model="packageId" />
              <span>{{ t }}</span>
            </label>
          </div>
        </div>
        <div class="col">
          <div class="muted" style="margin-bottom:6px">输入投资金额（U）</div>
          <input class="input" v-model="amountUInput" placeholder="例如 300" />
          <div class="muted" style="margin-top:8px">投资范围：300U - 1000U</div>
          <div class="card" style="margin-top:10px">
            <div class="muted" style="margin-bottom:6px">支付方式</div>
            <label style="display:flex; gap:10px; align-items:center; margin-bottom:6px">
              <input type="radio" value="wallet" v-model="paySource" />
              <span>钱包支付（EPH）</span>
            </label>
            <label style="display:flex; gap:10px; align-items:center">
              <input type="radio" value="internal" v-model="paySource" />
              <span>使用未领取余额（可领取本金+可领取利息，U）</span>
            </label>
            <div class="muted" style="margin-top:6px">
              未领取余额：{{ fromBigInt18(internalBalanceU) }} U（扣款顺序：先本金，不够再利息）
            </div>
          </div>
          <div class="muted" style="margin-top:6px" v-if="web3.account && !web3.isRegistered">
            你还未注册：请先在上方完成注册
          </div>
          <div style="margin-top:12px; display:flex; gap:10px; flex-wrap:wrap">
            <button class="btn primary" @click="createBond" :disabled="loading">投资</button>
            <button class="btn" @click="refreshList" :disabled="loading">刷新列表</button>
          </div>
        </div>
      </div>
    </div>

    <div class="title" style="font-size:18px">投资列表</div>
    <div class="card" v-if="bonds.length > 0" style="margin-bottom:12px">
      <div style="display:flex; justify-content:space-between; gap:10px; flex-wrap:wrap; align-items:center">
        <div class="muted">提示：只有 30/60 天套餐会出现复投；每 10 天一个阶段；最后阶段不复投。</div>
        <button class="btn primary" @click="reinvestAll" :disabled="loading">一键复投全部可复投</button>
      </div>
    </div>
    <div class="card" v-if="bonds.length === 0">
      <div class="muted">暂无订单</div>
    </div>

    <div class="card" v-for="id in bonds" :key="id" style="margin-bottom:12px">
      <div style="display:flex; justify-content:space-between; gap:10px; flex-wrap:wrap">
        <div>
          <div style="font-weight:800">Bond #{{ id }}</div>
          <div class="muted">
            套餐：{{ pkgLabels[Number(bondDetails[id]?.[1] ?? 0)] }}
          </div>
        </div>
        <div style="display:flex; gap:8px; flex-wrap:wrap">
          <button class="btn" @click="reinvest(id)" :disabled="loading">一键复投</button>
          <button class="btn" @click="claimInterest(id)" :disabled="loading">领取收益</button>
          <button class="btn" @click="claimPrincipal(id)" :disabled="loading">领取本金</button>
        </div>
      </div>

      <div class="row" style="margin-top:10px">
        <div class="col">
          <div class="muted">投资本金</div>
          <div style="font-weight:800">{{ fromBigInt18(BigInt(bondDetails[id]?.[2] ?? 0n)) }} U</div>
          <div class="muted" style="margin-top:6px">锁定日利率：{{ bondRatePct(bondDetails[id]?.[4]) }}</div>
          <div class="muted" style="margin-top:6px">下单时间：{{ tsSecToBeijing(BigInt(bondDetails[id]?.[3] ?? 0n)) }}</div>
        </div>
        <div class="col">
          <div class="muted">可领取收益</div>
          <div style="font-weight:800">{{ fromBigInt18(claimables[id]?.interestU ?? 0n) }} U</div>
        </div>
        <div class="col">
          <div class="muted">可领取本金</div>
          <div style="font-weight:800">{{ fromBigInt18(claimables[id]?.principalU ?? 0n) }} U</div>
        </div>
      </div>
    </div>
  </div>
</template>


