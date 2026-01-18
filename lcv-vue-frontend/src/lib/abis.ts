// 最小 ABI（前端直接用）

export const ERC20_ABI = [
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function balanceOf(address) view returns (uint256)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function approve(address spender, uint256 amount) returns (bool)"
];

export const ACCOUNT_MANAGER_ABI = [
  "function isRegistered(address) view returns (bool)",
  "function register(address referrer) returns (address wallet)",
  "function getWallet(address) view returns (address)",
  "function getLevel(address) view returns (uint8)",
  // admin
  "function owner() view returns (address)",
  "function updateAccount(address oldUser, address newUser) returns (address newWallet)",
  "function queueHistoricalSync(uint256 eta)",
  "function cancelHistoricalSync()",
  "function lockHistoricalSync()",
  "function syncHistoricalAccounts(address[] users, address[] referrers)",
  "function setNodeManager(address nodeManager)"
];

export const ONCHAIN_REWARDS_CONTROLLER_ABI = [
  "function smallAreaU(address user) view returns (uint256)"
];

export const BOND_PACKAGES_ABI = [
  "function getPackage(uint8) view returns (tuple(uint8 durationDays,uint256 dailyRateWad,bool isCompound,uint256 minAmountU))",
  "function launchTime() view returns (uint256)",
  "function bondCore() view returns (address)"
];

export const BOND_CORE_ABI = [
  "function activeTotalU(address) view returns (uint256)",
  "function getCooldownRemaining(address user) view returns (uint256)",
  "function canCreateBond(address user, uint256 amountU) view returns (bool ok, string reason)",
  "function createBond(uint8 packageId, uint256 amountU, bool useInternal) returns (uint256 bondId)",
  "function getActiveBonds(address user) view returns (uint256[] ids)",
  "function bonds(uint256) view returns (tuple(address owner,uint8 packageId,uint256 principalU,uint256 startTime,uint256 dailyRateWad,uint256 claimedPrincipalU,uint256 claimedInterestU))",
  "function getClaimable(uint256 bondId) view returns (uint256 principalU, uint256 interestU)",
  // ✅ 未领取余额（用于 useInternal=true）：可领取本金+可领取利息（扣款先本金后利息）
  "function getInternalBalanceU(address user) view returns (uint256 principalU, uint256 interestU, uint256 totalU)",
  "function claimPrincipal(uint256 bondId)",
  "function claimInterest(uint256 bondId)",
  // ✅ batch claim：一次交易领取该用户所有订单的可领取本金/利息
  "function claimAllPrincipal() returns (uint256 totalClaimU, uint256 totalEphAmount)",
  "function claimAllInterest() returns (uint256 totalClaimU, uint256 totalEphAmount)",
  // ✅ 把“可领取利息(U)”转入 UserWallet.internalInterestU（用于 useInternal=true）
  "function reserveAllInterestToInternal() returns (uint256 totalReservedU)",
  // ✅ 单按钮：一次交易领取“所有订单可领取本金+利息”
  "function claimAll() returns (uint256 totalPrincipalU, uint256 totalInterestU, uint256 totalEphAmount)",
  "function canReinvest(uint256 bondId) view returns (bool ok, uint256 reinvestU, uint256 stage)",
  "function reinvest(uint256 bondId, bool useInternal)",
  // ✅ batch：一次交易复投多个订单（同一套餐 30/60）
  "function batchReinvestByPackage(uint8 packageId, uint256[] bondIds, bool useInternal) returns (uint256 processed, uint256 totalReinvestU, uint256 totalEphAmount)",
  // ✅ 批量获取用户所有债券完整信息（1次RPC调用替代循环）
  "function getUserBondsFullInfo(address user) view returns (uint256[], tuple(address,uint8,uint256,uint256,uint256,uint256,uint256)[], uint256[], uint256[], bool[], uint256[], uint256[])"
];

export const ORACLE_ABI = [
  "function getEPHAmountForU(uint256 amountU) view returns (uint256)",
  "function getEPHPriceUSDT() view returns (uint256)",
  "function getLCVPriceUSDT() view returns (uint256)"
];

export const INTERACTION_CONTRACT_ABI = [
  "function currentDay() view returns (uint256)",
  "function dailyReinvestU(uint256 day) view returns (uint256)",
  "function redeemed(uint256 day) view returns (bool)",
  // ✅ A方案：permissionless 懒结算入口（默认处理 dayNow-1）
  "function autoRun(uint256 maxOps)",
  "function autoRunForDay(uint256 day, uint256 maxOps)"
];

export const USER_WALLET_ABI = [
  // views
  "function user() view returns (address)",
  "function authorizedContracts(address) view returns (bool)",
  "function getInternalPrincipalUBalance() view returns (uint256)",
  "function getInternalInterestUBalance() view returns (uint256)",
  // ✅ 用户自助授权系统合约（BondCore 用于 useInternal=true）
  "function setAuthorizedSystemContract(address contractAddress, bool enabled)"
];

export const LCV_TOKEN_ABI = [
  // ownable
  "function owner() view returns (address)",
  // views
  "function buyEnabled() view returns (bool)",
  "function sellEnabled() view returns (bool)",
  "function taxExempt(address) view returns (bool)",
  "function whitelistAdmins(address) view returns (bool)",
  "function pair() view returns (address)",
  "function nodeManager() view returns (address)",
  "function autoDistributeNodeTax() view returns (bool)",
  // admin tx
  "function setBuyEnabled(bool enabled)",
  "function setSellEnabled(bool enabled)",
  "function setTaxExempt(address account, bool status)",
  "function setWhitelistAdmin(address admin, bool enabled)",
  "function setNodeManager(address nodeManager)",
  "function setAutoDistributeNodeTax(bool enabled)"
];

export const REWARD_DISTRIBUTOR_ABI = [
  "function owner() view returns (address)",
  "function finalized(uint256 day) view returns (bool)",
  "function finalizeDay(uint256 day)"
];

export const REFERRAL_REWARD_ABI = [
  "function pending(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function claimableNow(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function dayVestingStart(uint256 day) view returns (uint256)",
  // ✅ 锁仓订单列表（分页）
  "function walletDayCount(uint8 kind, address wallet) view returns (uint256)",
  "function getWalletDays(uint8 kind, address wallet, uint256 offset, uint256 limit) view returns (uint256[])",
  "function getLockOrder(uint256 day, uint8 kind, address wallet) view returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU)",
  // 兼容旧前端：claim 等价于 release（permissionless）
  "function claim(uint256 day, uint8 kind, address wallet)"
];

export const PERFORMANCE_REWARD_ABI = [
  // views（day 维度汇总信息）
  // 这些是 Solidity `public mapping` 自动生成的 getter，前端可以直接调用：
  // - performanceReward.dayTotalPool(day)
  // - performanceReward.dayAvailable(day)
  // - performanceReward.dayPriceU(day)
  "function dayTotalPool(uint256 day) view returns (uint256)",
  "function dayAvailable(uint256 day) view returns (uint256)",
  "function dayPriceU(uint256 day) view returns (uint256)",
  "function dayTotalWeighted(uint256 day) view returns (uint256)",
  "function pending(uint256 day, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 day, address wallet) view returns (uint256)",
  "function claimableNow(uint256 day, address wallet) view returns (uint256)",
  "function dayVestingStart(uint256 day) view returns (uint256)",
  // ✅ 锁仓订单列表（分页）
  "function walletDayCount(address wallet) view returns (uint256)",
  "function getWalletDays(address wallet, uint256 offset, uint256 limit) view returns (uint256[])",
  "function getLockOrder(uint256 day, address wallet) view returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU, uint256 dayPoolLCV, uint256 dayTotalWeightedU)",
  // ✅ 解释字段（一次性拿齐红框 3 个值所需数据）
  "function getLockOrderExplain(uint256 day, address userEOA) view returns (address userWallet, uint256 smallAreaU, uint256 bonusBps, uint256 personalBoostedSmallAreaU, uint256 dayTotalWeightedU, uint256 rewardU, uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU, uint256 dayPoolLCV)",
  // 兼容旧前端：claim 等价于 release（permissionless）
  "function claim(uint256 day, address wallet)"
];

export const NODE_MANAGER_ABI = [
  // ownable
  "function owner() view returns (address)",
  // 查询待领取奖励（新增：区分大小节点）
  "function getPendingRewards(address user) view returns (uint256 smallPending, uint256 bigPending, uint256 totalPending)",
  "function pendingSmallRewards(address user) view returns (uint256)",
  "function pendingBigRewards(address user) view returns (uint256)",
  "function pendingRewards(address user) view returns (uint256)",
  // 领取分红
  "function claimRewards()",
  // 查询用户节点份数
  "function userNodes(address user) view returns (uint256 smallShares, uint256 bigShares)",
  // admin/system
  "function taxCaller() view returns (address)",
  "function setTaxCaller(address newCaller)",
  "function setPurchaseCaller(address caller, bool enabled)",
  "function setNodeConfig(uint8 nodeType, uint256 maxSupply, uint256 rewardWeight)",
  "function hasNode(address user) view returns (bool)"
];

export const NODE_REWARD_ABI = [
  "function pending(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function claim(uint256 day, uint8 kind, address wallet)"
];

export const BUY_NODE_ABI = [
  // custom errors（可选，但强烈建议：否则前端只看到"execution reverted / require(false)"）
  "error VaultIsNull()",
  "error ParamError()",
  "error OrderExist(string msg)",
  "function owner() view returns (address)",
  "function getNodePrice() view returns (uint256 starNodePrice, uint256 galaxyNodePrice)",
  "function buyNode(uint8 nodeType, uint256 amount)",
  "function buyNodeDirect(uint8 nodeType, uint256 amount)", // 测试网专用：跳过 DEX 兑换
  "function router() view returns (address)"
];

export const THREE_BUY_NODE_ABI = [
  // custom errors（可选，但强烈建议：否则前端只看到“execution reverted / require(false)”）
  "error VaultIsNull()",
  "error ParamError()",
  "function owner() view returns (address)",
  "function getNodePrice() view returns (uint256 starNodePrice, uint256 galaxyNodePrice)",
  "function buyNode(uint8 nodeType, uint256 amount)",
  "function router() view returns (address)",
  "function deBoxShares() view returns (address)"
];

export const BOMB_POOL_ABI = [
  // views
  "function getDaySeconds() view returns (uint256)",
  "function currentDay() view returns (uint256)",
  "function dayTotalPool(uint256 day) view returns (uint256)",
  "function dayAvailable(uint256 day) view returns (uint256)",
  "function carryInLCV(uint256 day) view returns (uint256)",
  "function dayPriceU(uint256 day) view returns (uint256)",
  "function settled14(uint256 day) view returns (bool)",
  "function settled18(uint256 day) view returns (bool)",
  "function settledMinute(uint256 day) view returns (bool)",
  // ✅ unified status (one call)
  "function getSettlementStatus(uint256 payoutDay) view returns (bool dayNotified, bool isSettled14, bool isSettled18, bool isSettledMinute, bool allSettled)",
  // ✅ segment constants (avoid magic numbers in frontend)
  "function SEGMENT_14() view returns (uint8)",
  "function SEGMENT_18() view returns (uint8)",
  "function SEGMENT_MINUTE() view returns (uint8)",
  // ✅ red-box helper (one call): even if user is NOT in last10
  "function getUserReverseOrderInfo(uint256 payoutDay, address userEOA, uint8 segment) view returns (address userWallet, bool hasOrder, uint256 lastAmountU, uint256 reverseRankAll, bool inLast10, uint256 reverseRankInLast10, uint256 amountUInLast10, uint256 totalOrdersInSegment)",
  // ✅ 按 segment 查询用户奖金（即使不在 last10 榜单里也能查）
  "function getUserSegmentPrize(uint256 payoutDay, address userEOA, uint8 segment) view returns (uint256 prizeLCV)",
  "function entitlementAmount(uint256 day, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 day, address wallet) view returns (uint256)",
  "function claimableNow(uint256 day, address wallet) view returns (uint256)",
  "function getLast10Before14(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts)[])",
  "function getLast10Before18(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts)[])",
  "function getQualOrders(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts)[])",
  // ✅ views for UI (last10 + prize + winner)
  "function getLast10Before14WithPrize(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts,uint256 prizeLCV)[])",
  "function getSeg14Winner(uint256 day) view returns (address wallet,uint256 prizeLCV)",
  "function getLast10Before18WithPrize(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts,uint256 prizeLCV)[])",
  "function getSeg18Winner(uint256 day) view returns (address wallet,uint256 prizeLCV)",
  "function getLast10QualOrders(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts)[])",
  "function getLast10QualOrdersWithPrize(uint256 day) view returns (tuple(address wallet,uint256 amountU,uint256 ts,uint256 prizeLCV)[])",
  "function getSegMinuteWinner(uint256 day) view returns (address wallet,uint256 prizeLCV)",
  // user tx
  "function claim(uint256 day, address wallet)",
  // owner tx
  "function settleAt14(uint256 payoutDay)",
  "function settleAt18(uint256 payoutDay)",
  "function settleMinute(uint256 payoutDay)"
];


