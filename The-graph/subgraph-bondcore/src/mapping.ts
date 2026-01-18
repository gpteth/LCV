import { BondCreated as BondCreatedEvent } from "../generated/BondCore/BondCore";
import { Registered as RegisteredEvent } from "../generated/AccountManager/AccountManager";
import { Account, BondOrder } from "../generated/schema";

export function handleBondCreated(event: BondCreatedEvent): void {
  // 用 txHash + logIndex 做唯一键，天然去重
  const id = event.transaction.hash.toHexString() + "-" + event.logIndex.toString();
  const o = new BondOrder(id);

  o.bondId = event.params.bondId;
  o.user = event.params.user;
  // packageId(uint8) 在当前 graph-cli 生成的类型里直接是 i32（不是 BigInt），所以无需 toI32()
  o.packageId = event.params.packageId;
  o.amountU = event.params.amountU;
  o.useInternal = event.params.useInternal;

  o.txHash = event.transaction.hash;
  o.blockNumber = event.block.number;
  o.timestamp = event.block.timestamp;

  o.save();
}

/**
 * @notice 账号注册：后端输入 EOA -> 查询是否注册 + 上级 referrer
 * @dev 约定：Account.id = userEOA（小写 0x...）
 */
export function handleRegistered(event: RegisteredEvent): void {
  const id = event.params.user.toHexString().toLowerCase();
  const a = new Account(id);

  a.referrer = event.params.referrer;
  a.wallet = event.params.wallet;
  a.txHash = event.transaction.hash;
  a.blockNumber = event.block.number;
  a.timestamp = event.block.timestamp;

  a.save();
}


