/**
 * 前端 ABI 定义 - 更新于 2025-12-31
 * 包含 NodeReward 新增的 walletDayCount, getWalletDays, getLockOrder 函数
 */

// ==================== Token ABIs ====================
export const ERC20_ABI = [
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function totalSupply() view returns (uint256)",
  "function balanceOf(address) view returns (uint256)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function transfer(address to, uint256 amount) returns (bool)",
  "function transferFrom(address from, address to, uint256 amount) returns (bool)"
];

// ==================== Account ABIs ====================
export const ACCOUNT_MANAGER_ABI = [
  "function isRegistered(address user) view returns (bool)",
  "function getWallet(address user) view returns (address)",
  "function getReferrer(address user) view returns (address)",
  "function register(address referrer)"
];

export const USER_WALLET_ABI = [
  "function user() view returns (address)",
  "function totalReceivedLCV() view returns (uint256)",
  "function totalCostBasisU() view returns (uint256)",
  "function withdraw(address token, uint256 amount)"
];

// ==================== Node ABIs ====================
export const NODE_MANAGER_ABI = [
  "function userNodes(address user) view returns (uint256 smallShares, uint256 bigShares)",
  "function hasNode(address user) view returns (bool)",
  "function nodeConfigs(uint8 nodeType) view returns (uint256 maxSupply, uint256 totalSold, uint256 rewardWeight)",
  "function holdersCount() view returns (uint256)"
];

export const BUY_NODE_ABI = [
  "function getNodePrice() view returns (uint256 starNodePrice, uint256 galaxyNodePrice)",
  "function buyNode(uint8 nodeType, uint256 amount)",
  "function buyNodeDirect(uint8 nodeType, uint256 amount)"  // 测试网用
];

export const THREE_BUY_NODE_ABI = [
  "function getNodePrice() view returns (uint256 starNodePrice, uint256 galaxyNodePrice)",
  "function buyNode(uint8 nodeType, uint256 amount)",
  "function buyNodeDirect(uint8 nodeType, uint256 amount)"
];

// ==================== Bond ABIs ====================
export const BOND_CORE_ABI = [
  // 查询
  "function bonds(uint256 bondId) view returns (address owner, uint8 packageId, uint256 principalU, uint256 claimedPrincipalU, uint256 claimedInterestU, uint256 startTime, uint256 reinvestCount)",
  "function userBonds(address user) view returns (uint256[])",
  "function activeBondCount(address user) view returns (uint256)",
  "function maxActiveBonds() view returns (uint256)",
  "function getClaimable(uint256 bondId) view returns (uint256 principalU, uint256 interestU)",
  "function canReinvest(uint256 bondId) view returns (bool ok, uint256 reinvestU, uint256 stage)",
  "function getUserBondsFullInfo(address user) view returns (uint256[], tuple(address,uint8,uint256,uint256,uint256,uint256,uint256)[], uint256[], uint256[], bool[], uint256[], uint256[])",
  
  // 操作
  "function createBond(uint8 packageId, uint256 amountU, bool useInternal)",
  "function reinvest(uint256 bondId, bool useInternal)",
  "function claimInterest(uint256 bondId)",
  "function claimPrincipal(uint256 bondId)",
  "function claimAll()"
];

export const BOND_PACKAGES_ABI = [
  "function getPackage(uint8 packageId) view returns (uint256 durationDays, uint256 dailyRateWad, bool compound, uint256 minAmountU)"
];

// ==================== Reward ABIs ====================

// 推荐奖励 (kind: 2=直推, 3=间推)
export const REFERRAL_REWARD_ABI = [
  "function walletDayCount(uint8 kind, address wallet) view returns (uint256)",
  "function getWalletDays(uint8 kind, address wallet, uint256 offset, uint256 limit) view returns (uint256[])",
  "function getLockOrder(uint256 day, uint8 kind, address wallet) view returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU)",
  "function claimableNow(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function release(uint256 day, uint8 kind, address wallet)",
  "function claim(uint256 day, uint8 kind, address wallet)"
];

// 节点奖励 (kind: 0=小节点, 1=大节点) ⭐ 新增
export const NODE_REWARD_ABI = [
  "function walletDayCount(uint8 kind, address wallet) view returns (uint256)",
  "function getWalletDays(uint8 kind, address wallet, uint256 offset, uint256 limit) view returns (uint256[])",
  "function getLockOrder(uint256 day, uint8 kind, address wallet) view returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 priceU)",
  "function pending(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 day, uint8 kind, address wallet) view returns (uint256)",
  "function release(uint256 day, uint8 kind, address wallet)",
  "function claim(uint256 day, uint8 kind, address wallet)"
];

// 业绩奖励
export const PERFORMANCE_REWARD_ABI = [
  "function walletDayCount(uint8 kind, address wallet) view returns (uint256)",
  "function getWalletDays(uint8 kind, address wallet, uint256 offset, uint256 limit) view returns (uint256[])",
  "function getLockOrder(uint256 day, uint8 kind, address wallet) view returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU)",
  "function release(uint256 day, uint8 kind, address wallet)"
];

// 爆破池
export const BOMB_POOL_ABI = [
  "function entitlementAmount(uint256 payoutDay, address wallet) view returns (uint256)",
  "function claimedAmount(uint256 payoutDay, address wallet) view returns (uint256)",
  "function claimableNow(uint256 payoutDay, address wallet) view returns (uint256)",
  "function release(uint256 payoutDay, address wallet)"
];

// ==================== Oracle ABI ====================
export const ORACLE_ABI = [
  "function getLCVPriceUSDT() view returns (uint256)",
  "function getEPHPriceUSDT() view returns (uint256)",
  "function getEPHAmountForU(uint256 amountU) view returns (uint256)"
];

// ==================== Time Config ABI ====================
export const TIME_CONFIG_ABI = [
  "function daySeconds() view returns (uint256)",
  "function isTestnet() view returns (bool)",
  "function getCurrentDay() view returns (uint256)"
];

// ==================== Interaction Contract ABI ====================
export const INTERACTION_CONTRACT_ABI = [
  "function currentDay() view returns (uint256)",
  "function treasury() view returns (address)",
  "function rewardReceiver() view returns (address)"
];

