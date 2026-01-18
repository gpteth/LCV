export const WAD = 10n ** 18n;

export function shortAddr(a?: string, left = 6, right = 4) {
  if (!a) return "-";
  if (a.length <= left + right + 2) return a;
  return `${a.slice(0, left + 2)}…${a.slice(-right)}`;
}

export function toBigInt18(input: string): bigint {
  const s = input.trim();
  if (!s) return 0n;
  const [i, d = ""] = s.split(".");
  const di = d.slice(0, 18).padEnd(18, "0");
  const sign = i.startsWith("-") ? -1n : 1n;
  const ii = BigInt(i || "0");
  const v = (ii * WAD) + BigInt(di);
  return v * sign;
}

export function fromBigInt18(v: bigint, decimals = 2): string {
  const sign = v < 0n ? "-" : "";
  const x = v < 0n ? -v : v;
  const i = x / WAD;
  const d = x % WAD;
  const ds = d.toString().padStart(18, "0").slice(0, decimals);
  return `${sign}${i.toString()}${decimals > 0 ? "." + ds : ""}`;
}

export function secondsToHHMMSS(sec: number) {
  const s = Math.max(0, Math.floor(sec));
  const hh = String(Math.floor(s / 3600)).padStart(2, "0");
  const mm = String(Math.floor((s % 3600) / 60)).padStart(2, "0");
  const ss = String(s % 60).padStart(2, "0");
  return `${hh}:${mm}:${ss}`;
}

export function dayStartTs(day: bigint, daySeconds: bigint = 86400n) {
  // daySeconds：主网=86400；测试网可加速（例如 60）
  return day * daySeconds;
}

export function dayToBeijing(day: bigint, daySeconds: bigint = 86400n) {
  // day 的定义：floor(block.timestamp / daySeconds)
  // 为了展示给用户，把该 day 的“开始时间戳”转为北京时间
  const ms = Number(dayStartTs(day, daySeconds) * 1000n);
  const d = new Date(ms);
  const fmt = new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false
  });
  return fmt.format(d) + "（北京）";
}

export function tsSecToBeijing(tsSec: bigint) {
  const ms = Number(tsSec * 1000n);
  const d = new Date(ms);
  const fmt = new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false
  });
  return fmt.format(d) + "（北京）";
}


