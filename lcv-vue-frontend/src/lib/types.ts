export type Address = `0x${string}`;

export type Deployments = Record<string, Address>;

export type BombOrder = {
  wallet: Address;
  amountU: bigint;
  ts: bigint;
  // 可选：合约结算后会返回该订单行对应的奖金（LCV, 1e18）
  // - 14/18 榜单：来自 BombPool.getLast10Before14WithPrize / getLast10Before18WithPrize
  // - 未结算时通常为 0（前端可用“预估”兜底展示）
  prizeLCV?: bigint;
};


