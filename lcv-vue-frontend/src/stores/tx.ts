import { defineStore } from "pinia";
import type { Address } from "@/lib/types";

export type TxStatus = "pending" | "confirmed" | "failed";

export type TxRecord = {
  hash: string;
  label: string;
  at: number; // ms timestamp
  status: TxStatus;
  chainId?: number | null;
  from?: Address | null;
  error?: string | null;
};

const LS_TXS = "lcv.txHistory.v1";

function loadFromStorage(): TxRecord[] {
  try {
    const raw = localStorage.getItem(LS_TXS);
    if (!raw) return [];
    const arr = JSON.parse(raw) as TxRecord[];
    if (!Array.isArray(arr)) return [];
    // basic sanitize
    return arr
      .filter((x) => x && typeof x.hash === "string" && typeof x.label === "string")
      .slice(0, 50);
  } catch {
    return [];
  }
}

function saveToStorage(items: TxRecord[]) {
  try {
    localStorage.setItem(LS_TXS, JSON.stringify(items.slice(0, 50)));
  } catch {
    // ignore
  }
}

export const useTxStore = defineStore("tx", {
  state: () => ({
    // 持久化：刷新页面也能看到“交易哈希列表”（更贴近你图片工程）
    items: loadFromStorage() as TxRecord[]
  }),
  getters: {
    pendingCount: (s) => s.items.filter((x) => x.status === "pending").length
  },
  actions: {
    addPending(rec: Omit<TxRecord, "status" | "at"> & { at?: number }) {
      const at = rec.at ?? Date.now();
      // newest first
      this.items.unshift({ ...rec, at, status: "pending" });
      // keep last 50
      if (this.items.length > 50) this.items.length = 50;
      saveToStorage(this.items);
    },
    markConfirmed(hash: string) {
      const it = this.items.find((x) => x.hash === hash);
      if (it) it.status = "confirmed";
      saveToStorage(this.items);
    },
    markFailed(hash: string, error?: string) {
      const it = this.items.find((x) => x.hash === hash);
      if (it) {
        it.status = "failed";
        it.error = error || null;
      }
      saveToStorage(this.items);
    },
    clear() {
      this.items = [];
      saveToStorage(this.items);
    }
  }
});


