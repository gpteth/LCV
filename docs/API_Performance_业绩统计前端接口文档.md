# 业绩统计前端接口文档

## 概述

| 项目 | 说明 |
|------|------|
| **网络** | BSC Testnet (Chain ID: 97) |
| **更新日期** | 2026-01-06 |

## 合约地址

| 合约名称 | 地址 |
|---------|------|
| **BondCore** | `0x21a2956ef20e86aaC12FE2258ED3f6fa8c8872D1` |
| **OnchainRewardsController** | `0xddFd8b4d2562e7574c106b551367efe8D5426206` |
| **PerformanceReward** | `0x3D4716687a3D41409830D7F04BD5960957CdB8c2` |
| **AccountManager** | `0xE031103E02644757B7b1215Ab7e92f2eB06CAD83` |

---

## 业绩数据说明

| 字段 | 说明 |
|------|------|
| **个人业绩** | 用户自己当前持有的未到期订单本金（USDT） |
| **小区业绩** | 用户所有下级业绩总和 - 最大那条腿的业绩（即除大区外的业绩） |
| **小区加成业绩** | 小区业绩 × 等级加成比例 |
| **全网小区加成业绩** | 全网所有用户的小区加成业绩总和（按天统计） |

---

## 接口详情

### 1. 个人业绩

**合约**: `BondCore`

**函数签名**:
```solidity
function activeTotalU(address user) external view returns (uint256)
```

**参数**:
| 参数 | 类型 | 说明 |
|------|------|------|
| user | address | 用户地址 |

**返回值**:
| 类型 | 说明 |
|------|------|
| uint256 | 个人业绩，单位 USDT，精度 1e18 |

**前端调用示例**:
```typescript
import { ethers } from 'ethers';

const BOND_CORE_ADDRESS = '0x21a2956ef20e86aaC12FE2258ED3f6fa8c8872D1';

const BOND_CORE_ABI = [
  'function activeTotalU(address user) view returns (uint256)'
];

async function getPersonalPerformance(userAddress: string): Promise<string> {
  const provider = new ethers.BrowserProvider(window.ethereum);
  const contract = new ethers.Contract(BOND_CORE_ADDRESS, BOND_CORE_ABI, provider);
  
  const result = await contract.activeTotalU(userAddress);
  // 转换为可读格式 (除以 1e18)
  return ethers.formatUnits(result, 18);
}

// 使用示例
const personalPerf = await getPersonalPerformance('0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E');
console.log('个人业绩:', personalPerf, 'U'); // 例如: "3000.0 U"
```

---

### 2. 小区业绩

**合约**: `OnchainRewardsController`

**函数签名**:
```solidity
function smallAreaU(address user) external view returns (uint256)
```

**参数**:
| 参数 | 类型 | 说明 |
|------|------|------|
| user | address | 用户地址 |

**返回值**:
| 类型 | 说明 |
|------|------|
| uint256 | 小区业绩，单位 USDT，精度 1e18 |

**相关函数** (可选):
```solidity
// 大区业绩（最大腿）
function bigAreaU(address user) external view returns (uint256)

// 团队总业绩（所有下级）
function teamPerformanceU(address user) external view returns (uint256)

// 某条腿的业绩
function legPerformanceU(address upline, address legRoot) external view returns (uint256)

// 所有腿业绩总和
function totalLegPerformanceU(address user) external view returns (uint256)
```

**前端调用示例**:
```typescript
const REWARDS_CONTROLLER_ADDRESS = '0xddFd8b4d2562e7574c106b551367efe8D5426206';

const REWARDS_CONTROLLER_ABI = [
  'function smallAreaU(address user) view returns (uint256)',
  'function bigAreaU(address user) view returns (uint256)',
  'function teamPerformanceU(address user) view returns (uint256)',
  'function totalLegPerformanceU(address user) view returns (uint256)'
];

async function getSmallAreaPerformance(userAddress: string): Promise<string> {
  const provider = new ethers.BrowserProvider(window.ethereum);
  const contract = new ethers.Contract(REWARDS_CONTROLLER_ADDRESS, REWARDS_CONTROLLER_ABI, provider);
  
  const result = await contract.smallAreaU(userAddress);
  return ethers.formatUnits(result, 18);
}

// 获取完整业绩信息
async function getFullPerformanceInfo(userAddress: string) {
  const provider = new ethers.BrowserProvider(window.ethereum);
  const contract = new ethers.Contract(REWARDS_CONTROLLER_ADDRESS, REWARDS_CONTROLLER_ABI, provider);
  
  const [smallArea, bigArea, teamPerf, totalLeg] = await Promise.all([
    contract.smallAreaU(userAddress),
    contract.bigAreaU(userAddress),
    contract.teamPerformanceU(userAddress),
    contract.totalLegPerformanceU(userAddress)
  ]);
  
  return {
    smallArea: ethers.formatUnits(smallArea, 18),   // 小区业绩
    bigArea: ethers.formatUnits(bigArea, 18),       // 大区业绩
    teamPerf: ethers.formatUnits(teamPerf, 18),     // 团队总业绩
    totalLeg: ethers.formatUnits(totalLeg, 18)      // 所有腿业绩总和
  };
}
```

---

### 3. 小区加成业绩

**说明**: 此值需要前端计算，公式为：

```
小区加成业绩 = 小区业绩 × 等级加成 ÷ 10000
```

**需要的合约接口**:

| 合约 | 函数 | 说明 |
|------|------|------|
| AccountManager | `getLevel(address)` | 获取用户等级 (0-5) |
| AccountManager | `levelBonusBps(uint256)` | 获取等级对应的加成比例 (万分比) |

**等级加成配置**:

| 等级 | 加成 (BPS) | 加成比例 |
|------|-----------|---------|
| V0 | 10000 | 100% |
| V1 | 11000 | 110% |
| V2 | 12000 | 120% |
| V3 | 13000 | 130% |
| V4 | 14000 | 140% |
| V5 | 15000 | 150% |

**前端调用示例**:
```typescript
const ACCOUNT_MANAGER_ADDRESS = '0xE031103E02644757B7b1215Ab7e92f2eB06CAD83';

const ACCOUNT_MANAGER_ABI = [
  'function getLevel(address user) view returns (uint8)',
  'function levelBonusBps(uint256 level) view returns (uint256)'
];

async function getBoostedSmallAreaPerformance(userAddress: string): Promise<{
  smallArea: string;
  level: number;
  bonusBps: number;
  boostedSmallArea: string;
}> {
  const provider = new ethers.BrowserProvider(window.ethereum);
  
  const rewardsCtrl = new ethers.Contract(
    REWARDS_CONTROLLER_ADDRESS, 
    REWARDS_CONTROLLER_ABI, 
    provider
  );
  const accountMgr = new ethers.Contract(
    ACCOUNT_MANAGER_ADDRESS, 
    ACCOUNT_MANAGER_ABI, 
    provider
  );
  
  // 并行获取数据
  const [smallAreaRaw, level] = await Promise.all([
    rewardsCtrl.smallAreaU(userAddress),
    accountMgr.getLevel(userAddress)
  ]);
  
  // 获取等级对应的加成
  const bonusBps = await accountMgr.levelBonusBps(level);
  
  // 计算加成后的小区业绩
  const boostedSmallArea = (smallAreaRaw * bonusBps) / 10000n;
  
  return {
    smallArea: ethers.formatUnits(smallAreaRaw, 18),
    level: Number(level),
    bonusBps: Number(bonusBps),
    boostedSmallArea: ethers.formatUnits(boostedSmallArea, 18)
  };
}

// 使用示例
const result = await getBoostedSmallAreaPerformance('0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E');
console.log('小区业绩:', result.smallArea, 'U');
console.log('等级: V' + result.level);
console.log('加成:', result.bonusBps / 100, '%');
console.log('小区加成业绩:', result.boostedSmallArea, 'U');
```

---

### 4. 全网小区加成业绩

**合约**: `PerformanceReward`

**函数签名**:
```solidity
function dayTotalWeighted(uint256 day) external view returns (uint256)
```

**参数**:
| 参数 | 类型 | 说明 |
|------|------|------|
| day | uint256 | 天数编号 (**必须通过 `BombPool.currentDay()` 获取，不能传 0**) |

**返回值**:
| 类型 | 说明 |
|------|------|
| uint256 | 全网小区加成业绩总和，单位 USDT，精度 1e18 |

**⚠️ 重要注意事项**: 
1. `day` 参数是动态计算的天数编号，**不是从 0 开始**
2. 必须先调用 `BombPool.currentDay()` 获取当前 day 值
3. 此值需要在当天结算（调用 `computeWeights`）后才会有数据

**前端调用示例**:
```typescript
const BOMB_POOL_ADDRESS = '0x20C3b3E0A85c540dB4AF347eB7c2fE0EFf83dC2D';
const PERFORMANCE_REWARD_ADDRESS = '0x3D4716687a3D41409830D7F04BD5960957CdB8c2';

const BOMB_POOL_ABI = [
  'function currentDay() view returns (uint256)'
];

const PERFORMANCE_REWARD_ABI = [
  'function dayTotalWeighted(uint256 day) view returns (uint256)'
];

async function getGlobalBoostedPerformance(): Promise<string> {
  const provider = new ethers.BrowserProvider(window.ethereum);
  
  // 1. 先获取当前 day（不能传 0！）
  const bombPool = new ethers.Contract(BOMB_POOL_ADDRESS, BOMB_POOL_ABI, provider);
  const currentDay = await bombPool.currentDay();
  
  // 2. 用当前 day 查询全网业绩
  const perfReward = new ethers.Contract(
    PERFORMANCE_REWARD_ADDRESS, 
    PERFORMANCE_REWARD_ABI, 
    provider
  );
  
  const result = await perfReward.dayTotalWeighted(currentDay);
  return ethers.formatUnits(result, 18);
}
```

---

## 完整调用示例

```typescript
import { ethers } from 'ethers';

// 合约地址
const CONTRACTS = {
  BOND_CORE: '0x21a2956ef20e86aaC12FE2258ED3f6fa8c8872D1',
  REWARDS_CONTROLLER: '0xddFd8b4d2562e7574c106b551367efe8D5426206',
  ACCOUNT_MANAGER: '0xE031103E02644757B7b1215Ab7e92f2eB06CAD83',
  PERFORMANCE_REWARD: '0x3D4716687a3D41409830D7F04BD5960957CdB8c2',
  BOMB_POOL: '0x20C3b3E0A85c540dB4AF347eB7c2fE0EFf83dC2D'  // 用于获取当前 day
};

// ABI
const ABIS = {
  BOND_CORE: ['function activeTotalU(address) view returns (uint256)'],
  REWARDS_CONTROLLER: [
    'function smallAreaU(address) view returns (uint256)',
    'function bigAreaU(address) view returns (uint256)'
  ],
  ACCOUNT_MANAGER: [
    'function getLevel(address) view returns (uint8)',
    'function levelBonusBps(uint256) view returns (uint256)'
  ],
  PERFORMANCE_REWARD: ['function dayTotalWeighted(uint256) view returns (uint256)'],
  BOMB_POOL: ['function currentDay() view returns (uint256)']
};

// 获取所有业绩数据
async function getAllPerformanceData(userAddress: string) {
  const provider = new ethers.BrowserProvider(window.ethereum);
  
  const bondCore = new ethers.Contract(CONTRACTS.BOND_CORE, ABIS.BOND_CORE, provider);
  const rewardsCtrl = new ethers.Contract(CONTRACTS.REWARDS_CONTROLLER, ABIS.REWARDS_CONTROLLER, provider);
  const accountMgr = new ethers.Contract(CONTRACTS.ACCOUNT_MANAGER, ABIS.ACCOUNT_MANAGER, provider);
  const perfReward = new ethers.Contract(CONTRACTS.PERFORMANCE_REWARD, ABIS.PERFORMANCE_REWARD, provider);
  const bombPool = new ethers.Contract(CONTRACTS.BOMB_POOL, ABIS.BOMB_POOL, provider);
  
  // ⚠️ 重要：先获取当前 day（不能传 0！）
  const currentDay = await bombPool.currentDay();
  
  // 并行获取所有数据
  const [
    personalPerf,
    smallArea,
    level,
    globalWeighted
  ] = await Promise.all([
    bondCore.activeTotalU(userAddress),
    rewardsCtrl.smallAreaU(userAddress),
    accountMgr.getLevel(userAddress),
    perfReward.dayTotalWeighted(currentDay)  // 使用动态获取的 day
  ]);
  
  // 获取等级加成
  const bonusBps = await accountMgr.levelBonusBps(level);
  
  // 计算小区加成业绩
  const boostedSmallArea = (smallArea * bonusBps) / 10000n;
  
  return {
    // 1. 个人业绩
    personalPerformance: ethers.formatUnits(personalPerf, 18),
    
    // 2. 小区业绩
    smallAreaPerformance: ethers.formatUnits(smallArea, 18),
    
    // 3. 小区加成业绩
    boostedSmallAreaPerformance: ethers.formatUnits(boostedSmallArea, 18),
    
    // 4. 全网小区加成业绩
    globalBoostedPerformance: ethers.formatUnits(globalWeighted, 18),
    
    // 额外信息
    level: Number(level),
    bonusPercent: Number(bonusBps) / 100,  // 百分比
    currentDay: currentDay.toString()       // 当前 day 值
  };
}

// 使用示例（注意：不需要传 day 参数，函数内部会自动获取）
const data = await getAllPerformanceData('0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E');

console.log('个人业绩:', data.personalPerformance, 'U');
console.log('小区业绩:', data.smallAreaPerformance, 'U');
console.log('小区加成业绩:', data.boostedSmallAreaPerformance, 'U');
console.log('全网小区加成业绩:', data.globalBoostedPerformance, 'U');
console.log('当前等级: V' + data.level, '(加成:', data.bonusPercent + '%)');
```

---

## UI 显示建议

```
┌─────────────────────────────────────────────────────────┐
│  债券社区                              我的等级: V2      │
├─────────────────────────────────────────────────────────┤
│                                                         │
│  ┌─────────────────┐    ┌─────────────────┐            │
│  │   个人业绩      │    │   小区业绩      │            │
│  │                 │    │                 │            │
│  │    3,000 U      │    │     300 U       │            │
│  └─────────────────┘    └─────────────────┘            │
│                                                         │
│  ┌─────────────────┐    ┌─────────────────┐            │
│  │ 小区加成业绩    │    │全网小区加成业绩 │            │
│  │                 │    │                 │            │
│  │     360 U       │    │   10,000 U      │            │
│  │  (300×120%)     │    │                 │            │
│  └─────────────────┘    └─────────────────┘            │
│                                                         │
└─────────────────────────────────────────────────────────┘
```

---

## 注意事项

1. **数值精度**: 所有返回值都是 `uint256`，精度为 `1e18`，需要除以 `1e18` 或使用 `ethers.formatUnits(value, 18)` 转换

2. **等级加成**: 
   - 加成值以万分比 (BPS) 表示
   - 10000 = 100%, 12000 = 120%
   - 实际显示时需要除以 100 得到百分比

3. **全网小区加成业绩**:
   - 需要在当天结算后才有数据
   - 如果显示为 0，可能是当天尚未结算

4. **数据更新时机**:
   - 个人业绩: 下单/订单到期时更新
   - 小区业绩: 下级用户下单/订单到期时更新
   - 全网业绩: 每天结算时更新

---

## 联系方式

如有问题请联系合约开发团队。

