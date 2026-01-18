import { defineStore } from "pinia";
import { markRaw } from "vue";
import { BrowserProvider, JsonRpcProvider, Contract } from "ethers";
import type { Address, Deployments } from "@/lib/types";

const DEFAULT_RPC_URL = (import.meta.env.VITE_RPC_URL as string) || "http://127.0.0.1:8558";
const DEFAULT_CHAIN_ID = Number(import.meta.env.VITE_CHAIN_ID || 31337);
const DEFAULT_DEPLOYMENTS_URL =
  (import.meta.env.VITE_DEPLOYMENTS_URL as string) || "/deployments.json";

const LS_RPC = "lcv.rpcUrl";
const LS_CHAIN = "lcv.chainId";
const LS_DEPLOY = "lcv.deploymentsUrl";

type Eth = {
  request: (args: { method: string; params?: any[] }) => Promise<any>;
  on?: (event: string, cb: (...args: any[]) => void) => void;
  removeListener?: (event: string, cb: (...args: any[]) => void) => void;
};

let autoSyncTimer: number | null = null;
let autoSyncInFlight = false;

function getEthereum(): Eth | null {
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const w = window as any;
  const eth = w?.ethereum;
  if (!eth) return null;
  
  // 只连接 MetaMask（小狐狸钱包）
  if (eth.providers && Array.isArray(eth.providers)) {
    // 多钱包环境：只找 MetaMask
    const metamask = eth.providers.find((p: any) => p.isMetaMask && !p.isRabby && !p.isBraveWallet && !p.isOkxWallet);
    return metamask ? (metamask as Eth) : null;
  }
  
  // 单钱包：必须是 MetaMask
  if (eth.isMetaMask && !eth.isRabby && !eth.isBraveWallet && !eth.isOkxWallet) {
    return eth as Eth;
  }
  
  // 不是 MetaMask，返回 null
  return null;
}

function parseHexChainId(cidHex: string): number {
  try {
    return parseInt(cidHex, 16);
  } catch {
    return NaN;
  }
}

export const useWeb3 = defineStore("web3", {
  state: () => ({
    rpcUrl: localStorage.getItem(LS_RPC) || DEFAULT_RPC_URL,
    chainId: Number(localStorage.getItem(LS_CHAIN) || DEFAULT_CHAIN_ID),
    deploymentsUrl: localStorage.getItem(LS_DEPLOY) || DEFAULT_DEPLOYMENTS_URL,
    deployments: null as Deployments | null,
    account: null as Address | null,
    wallet: null as Address | null,
    isRegistered: false,
    level: null as number | null,
    connectedChainId: null as number | null,
    // 注意：ethers v6 内部大量使用 JS private fields（#xxx），Vue/Pinia 的 reactive proxy 会破坏它们
    // 所以必须用 markRaw() 避免被响应式系统代理，否则会出现：
    // TypeError: Cannot access private method
    browserProvider: null as BrowserProvider | null,
    listenersAttached: false,
    autoSyncStarted: false,
    readProvider: markRaw(
      new JsonRpcProvider(localStorage.getItem(LS_RPC) || DEFAULT_RPC_URL)
    ) as JsonRpcProvider
  }),
  actions: {
    async assertDeployed(address: Address, label: string) {
      // eth_call 返回 0x（BAD_DATA）通常是“该地址没有合约代码”或“连错链/错RPC/错deployments”
      const code = await this.readProvider.getCode(address);
      if (!code || code === "0x") {
        const hint =
          `合约未部署或地址不匹配：${label}=${address}\n` +
          `当前前端读RPC：${this.rpcUrl}\n` +
          `常见原因：1) 你重启了 anvil（状态清空，旧地址失效） 2) deployments.json 没同步到最新 3) Settings 里 RPC/Deployments URL 指错\n` +
          `解决：重新部署并同步 deployments.json，然后刷新页面。`;
        throw new Error(hint);
      }
    },
    setConfig(next: { rpcUrl?: string; chainId?: number; deploymentsUrl?: string }) {
      if (next.rpcUrl && next.rpcUrl !== this.rpcUrl) {
        this.rpcUrl = next.rpcUrl;
        localStorage.setItem(LS_RPC, next.rpcUrl);
        this.readProvider = markRaw(new JsonRpcProvider(next.rpcUrl));
      }
      if (typeof next.chainId === "number" && next.chainId !== this.chainId) {
        this.chainId = next.chainId;
        localStorage.setItem(LS_CHAIN, String(next.chainId));
      }
      if (next.deploymentsUrl && next.deploymentsUrl !== this.deploymentsUrl) {
        this.deploymentsUrl = next.deploymentsUrl;
        localStorage.setItem(LS_DEPLOY, next.deploymentsUrl);
      }
    },
    async loadDeployments() {
      const res = await fetch(this.deploymentsUrl, { cache: "no-store" });
      if (!res.ok) throw new Error(`Failed to load deployments: ${res.status}`);
      const json = (await res.json()) as Deployments;
      this.deployments = json;
      return json;
    },
    async initWalletPassive() {
      // 不弹窗：仅在已有连接时读取当前账号/chain
      const eth = getEthereum();
      if (!eth) return;
      this.browserProvider = this.browserProvider || markRaw(new BrowserProvider(eth as any));
      const cidHex = (await eth.request({ method: "eth_chainId" })) as string;
      this.connectedChainId = parseHexChainId(cidHex);
      const accounts = (await eth.request({ method: "eth_accounts" })) as string[];
      this.account = (accounts?.[0] as Address) || null;
      this._attachWalletListeners();
      this.startAutoSync();
      await this.refreshAccount();
    },
    async connectWallet() {
      const eth = getEthereum();
      if (!eth) throw new Error("No wallet found (window.ethereum)");

      this.browserProvider = markRaw(new BrowserProvider(eth as any));
      const accounts = (await eth.request({ method: "eth_requestAccounts" })) as string[];
      this.account = (accounts?.[0] as Address) || null;
      const cidHex = (await eth.request({ method: "eth_chainId" })) as string;
      this.connectedChainId = parseInt(cidHex, 16);
      this._attachWalletListeners();
      this.startAutoSync();
      await this.refreshAccount();
      return this.account;
    },
    startAutoSync() {
      // 一些钱包环境（尤其移动端内置浏览器）accountsChanged 事件不稳定；用轻量轮询兜底
      if (this.autoSyncStarted) return;
      const eth = getEthereum();
      if (!eth) return;
      this.autoSyncStarted = true;

      const tick = async () => {
        if (autoSyncInFlight) return;
        autoSyncInFlight = true;
        try {
          const cidHex = (await eth.request({ method: "eth_chainId" })) as string;
          const cid = parseHexChainId(cidHex);
          if (Number.isFinite(cid) && cid !== this.connectedChainId) this.connectedChainId = cid;

          const accounts = (await eth.request({ method: "eth_accounts" })) as string[];
          const next = (accounts?.[0] as Address) || null;
          if (next !== this.account) {
            this.account = next;
            await this.refreshAccount();
          }
        } catch {
          // ignore
        } finally {
          autoSyncInFlight = false;
        }
      };

      // 先跑一次，避免用户切号后需要等很久才刷新
      void tick();
      autoSyncTimer = window.setInterval(() => void tick(), 800);
    },
    _attachWalletListeners() {
      const eth = getEthereum();
      if (!eth?.on || this.listenersAttached) return;
      // accountsChanged: 自动更新右上角地址 + 刷新注册状态
      eth.on("accountsChanged", (accounts: string[]) => {
        this.account = (accounts?.[0] as Address) || null;
        void this.refreshAccount();
      });
      // chainChanged: 更新 chainId（通常钱包会要求刷新；这里尽量保持 UI 状态正确）
      eth.on("chainChanged", (cidHex: string) => {
        this.connectedChainId = parseHexChainId(cidHex);
      });
      this.listenersAttached = true;
    },
    async refreshAccount() {
      this.wallet = null;
      this.isRegistered = false;
      this.level = null;
      if (!this.deployments || !this.account) return;
      const am = this.deployments["AccountManager"] as Address | undefined;
      if (!am || am === ("0x0000000000000000000000000000000000000000" as Address)) return;
      await this.assertDeployed(am, "AccountManager");
      const c = this.contractRead(am, [
        "function isRegistered(address) view returns (bool)",
        "function getWallet(address) view returns (address)",
        "function getLevel(address) view returns (uint8)"
      ]);
      const reg = (await c.isRegistered(this.account)) as boolean;
      this.isRegistered = reg;
      if (reg) {
        this.wallet = (await c.getWallet(this.account)) as Address;
        this.level = Number((await c.getLevel(this.account)) as bigint);
      }
    },
    async ensureChain() {
      const eth = getEthereum();
      if (!eth) throw new Error("No wallet found (window.ethereum)");
      const cidHex = (await eth.request({ method: "eth_chainId" })) as string;
      const cid = parseInt(cidHex, 16);
      this.connectedChainId = cid;
      if (cid === this.chainId) return;
      const chainIdHex = "0x" + this.chainId.toString(16);
      try {
        await eth.request({
          method: "wallet_switchEthereumChain",
          params: [{ chainId: chainIdHex }]
        });
      } catch (e: any) {
        // 4902: Unrecognized chain
        if (e?.code === 4902) {
          await eth.request({
            method: "wallet_addEthereumChain",
            params: [
              {
                chainId: chainIdHex,
                chainName: "Anvil Local",
                nativeCurrency: { name: "ETH", symbol: "ETH", decimals: 18 },
                rpcUrls: [this.rpcUrl]
              }
            ]
          });
        } else {
          throw e;
        }
      }
      const cidHex2 = (await eth.request({ method: "eth_chainId" })) as string;
      this.connectedChainId = parseInt(cidHex2, 16);
    },
    contractRead(address: Address, abi: string[]) {
      return new Contract(address, abi, this.readProvider);
    },
    contractWrite(address: Address, abi: string[]) {
      if (!this.browserProvider) throw new Error("Wallet not connected");
      return this.browserProvider.getSigner().then((s) => new Contract(address, abi, s));
    }
  }
});


