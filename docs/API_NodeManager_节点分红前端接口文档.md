# NodeManager 节点分红前端接口文档

## 合约信息

| 项目 | 值 |
|------|------|
| **合约名称** | NodeManager |
| **合约地址** | `0x58fF3eA63ce0543c2fc16FEa64ee2f6266c52EdA` |
| **网络** | BSC 测试网 (chainId: 97) |

---

## 一、查询接口（Read）

### 1. 查询待领取奖励（区分大小节点）⭐ 推荐使用

```javascript
// 函数签名
function getPendingRewards(address user) external view returns (
    uint256 smallPending,   // 小节点待领取奖励
    uint256 bigPending,     // 大节点待领取奖励
    uint256 totalPending    // 总待领取奖励
)
```

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | address | 用户 EOA 地址 |

| 返回值 | 类型 | 说明 |
|--------|------|------|
| `smallPending` | uint256 | 小节点待领取奖励（LCV，18位小数） |
| `bigPending` | uint256 | 大节点待领取奖励（LCV，18位小数） |
| `totalPending` | uint256 | 总待领取奖励（LCV，18位小数） |

**前端调用示例：**

```javascript
const [smallPending, bigPending, totalPending] = await nodeManager.getPendingRewards(userAddress);

// 格式化显示
console.log("小节点可领取:", ethers.formatEther(smallPending), "LCV");
console.log("大节点可领取:", ethers.formatEther(bigPending), "LCV");
console.log("总可领取:", ethers.formatEther(totalPending), "LCV");
```

---

### 2. 单独查询待领取奖励

```javascript
// 小节点待领取
function pendingSmallRewards(address user) view returns (uint256)

// 大节点待领取
function pendingBigRewards(address user) view returns (uint256)

// 总待领取
function pendingRewards(address user) view returns (uint256)
```

---

### 3. 查询用户节点份数

```javascript
function userNodes(address user) view returns (
    uint256 smallShares,  // 小节点份数
    uint256 bigShares     // 大节点份数
)
```

**前端调用示例：**

```javascript
const [smallShares, bigShares] = await nodeManager.userNodes(userAddress);
console.log("小节点份数:", smallShares.toString());
console.log("大节点份数:", bigShares.toString());
```

---

### 4. 查询是否持有节点

```javascript
function hasNode(address user) view returns (bool)
```

---

### 5. 查询节点配置（全网信息）

```javascript
// nodeType: 0 = 小节点, 1 = 大节点
function nodeConfigs(uint8 nodeType) view returns (
    uint256 maxSupply,    // 最大供应量（0=不限制）
    uint256 totalSold,    // 已售出份数
    uint256 rewardWeight  // 分红权重
)
```

---

## 二、写入接口（Write）

### 领取所有节点分红

```javascript
function claimRewards() external
```

| 说明 |
|------|
| 一次性领取所有待领取的 LCV（大节点+小节点） |
| 分红会发送到用户的 UserWallet 地址 |

**前端调用示例：**

```javascript
const tx = await nodeManager.claimRewards();
await tx.wait();
console.log("领取成功！交易hash:", tx.hash);
```

---

## 三、完整 ABI

```javascript
const NODE_MANAGER_ABI = [
  // ⭐ 查询待领取奖励（区分大小节点）- 推荐使用
  "function getPendingRewards(address user) view returns (uint256 smallPending, uint256 bigPending, uint256 totalPending)",
  
  // 单独查询
  "function pendingSmallRewards(address) view returns (uint256)",
  "function pendingBigRewards(address) view returns (uint256)",
  "function pendingRewards(address) view returns (uint256)",
  
  // 查询用户节点份数
  "function userNodes(address) view returns (uint256 smallShares, uint256 bigShares)",
  
  // 查询是否持有节点
  "function hasNode(address) view returns (bool)",
  
  // 查询节点配置
  "function nodeConfigs(uint8 nodeType) view returns (uint256 maxSupply, uint256 totalSold, uint256 rewardWeight)",
  
  // 领取分红
  "function claimRewards() external",
  
  // 事件
  "event RewardsClaimed(address indexed user, address indexed wallet, uint256 amountLCV)"
];
```

---

## 四、前端完整示例

```javascript
import { ethers } from "ethers";

const NODE_MANAGER_ADDRESS = "0x58fF3eA63ce0543c2fc16FEa64ee2f6266c52EdA";

const NODE_MANAGER_ABI = [
  "function getPendingRewards(address) view returns (uint256, uint256, uint256)",
  "function userNodes(address) view returns (uint256, uint256)",
  "function hasNode(address) view returns (bool)",
  "function claimRewards() external"
];

/**
 * 查询节点分红信息（区分大小节点）
 */
async function getNodeRewards(userAddress, provider) {
  const contract = new ethers.Contract(NODE_MANAGER_ADDRESS, NODE_MANAGER_ABI, provider);
  
  // 使用新接口：一次查询获取大小节点分开的奖励
  const [smallPending, bigPending, totalPending] = await contract.getPendingRewards(userAddress);
  
  // 查询用户节点份数
  const [smallShares, bigShares] = await contract.userNodes(userAddress);
  
  return {
    // 小节点
    smallNodeShares: smallShares.toString(),
    smallNodeRewards: ethers.formatEther(smallPending),  // 小节点当前可领收益
    
    // 大节点
    bigNodeShares: bigShares.toString(),
    bigNodeRewards: ethers.formatEther(bigPending),      // 大节点当前可领收益
    
    // 总计
    totalRewards: ethers.formatEther(totalPending)
  };
}

/**
 * 领取分红
 */
async function claimNodeRewards(signer) {
  const contract = new ethers.Contract(NODE_MANAGER_ADDRESS, NODE_MANAGER_ABI, signer);
  
  const tx = await contract.claimRewards();
  await tx.wait();
  
  return tx.hash;
}

// 使用示例
async function main() {
  const provider = new ethers.JsonRpcProvider("https://data-seed-prebsc-1-s1.bnbchain.org:8545");
  const userAddress = "0x你的用户地址";
  
  const rewards = await getNodeRewards(userAddress, provider);
  
  console.log("小节点份数:", rewards.smallNodeShares);
  console.log("小节点当前可领收益:", rewards.smallNodeRewards, "LCV");
  console.log("大节点份数:", rewards.bigNodeShares);
  console.log("大节点当前可领收益:", rewards.bigNodeRewards, "LCV");
  console.log("总可领收益:", rewards.totalRewards, "LCV");
}
```

---

## 五、前端显示对应关系

| 前端显示 | 接口 | 字段 |
|---------|------|------|
| **小节点当前可领收益** | `getPendingRewards(user)` | `smallPending` |
| **大节点当前可领收益** | `getPendingRewards(user)` | `bigPending` |
| **领取按钮** | `claimRewards()` | 领取所有 |

---

## 六、Vue3 组合式 API 示例

```vue
<script setup>
import { ref, onMounted } from 'vue';
import { ethers } from 'ethers';

const NODE_MANAGER_ADDRESS = "0x58fF3eA63ce0543c2fc16FEa64ee2f6266c52EdA";
const NODE_MANAGER_ABI = [
  "function getPendingRewards(address) view returns (uint256, uint256, uint256)",
  "function userNodes(address) view returns (uint256, uint256)",
  "function claimRewards() external"
];

const smallNodeRewards = ref('0');
const bigNodeRewards = ref('0');
const totalRewards = ref('0');
const smallShares = ref('0');
const bigShares = ref('0');
const loading = ref(false);

// 查询节点分红
async function fetchNodeRewards() {
  const provider = new ethers.BrowserProvider(window.ethereum);
  const signer = await provider.getSigner();
  const userAddress = await signer.getAddress();
  
  const contract = new ethers.Contract(NODE_MANAGER_ADDRESS, NODE_MANAGER_ABI, provider);
  
  // 查询待领取奖励
  const [small, big, total] = await contract.getPendingRewards(userAddress);
  smallNodeRewards.value = ethers.formatEther(small);
  bigNodeRewards.value = ethers.formatEther(big);
  totalRewards.value = ethers.formatEther(total);
  
  // 查询节点份数
  const [sShares, bShares] = await contract.userNodes(userAddress);
  smallShares.value = sShares.toString();
  bigShares.value = bShares.toString();
}

// 领取分红
async function claimRewards() {
  loading.value = true;
  try {
    const provider = new ethers.BrowserProvider(window.ethereum);
    const signer = await provider.getSigner();
    const contract = new ethers.Contract(NODE_MANAGER_ADDRESS, NODE_MANAGER_ABI, signer);
    
    const tx = await contract.claimRewards();
    await tx.wait();
    
    alert('领取成功！');
    await fetchNodeRewards(); // 刷新数据
  } catch (error) {
    console.error('领取失败:', error);
    alert('领取失败: ' + error.message);
  } finally {
    loading.value = false;
  }
}

onMounted(() => {
  fetchNodeRewards();
});
</script>

<template>
  <div class="node-rewards">
    <h3>滑点收益</h3>
    
    <div class="reward-item">
      <span>小节点当前可领收益：</span>
      <span>{{ smallNodeRewards }} LCV</span>
    </div>
    
    <div class="reward-item">
      <span>大节点当前可领收益：</span>
      <span>{{ bigNodeRewards }} LCV</span>
    </div>
    
    <button @click="claimRewards" :disabled="loading || totalRewards === '0'">
      {{ loading ? '领取中...' : '领取' }}
    </button>
  </div>
</template>
```

---

## 七、注意事项

| 注意项 | 说明 |
|--------|------|
| **分红到账地址** | LCV 会发到用户的 `UserWallet` 地址，不是 EOA |
| **分红来源** | LCV 买卖税的 8% 分给节点持有者（大节点3%，小节点5%） |
| **分红触发** | 每次有 LCV 买卖时自动触发分配 |
| **最低份数** | 持有 1 份节点即可参与分红 |
| **一次领取** | `claimRewards()` 会同时领取大节点和小节点的所有奖励 |

---

## 八、错误处理

| 错误信息 | 原因 | 解决方案 |
|---------|------|---------|
| `NM: not registered` | 用户未注册 | 需要先调用 AccountManager.register() |
| `NM: no rewards` | 没有待领取的奖励 | 等待有新的分红分配 |
| `NM: no wallet` | 用户没有 UserWallet | 需要先注册创建钱包 |

---

## 更新日志

| 日期 | 更新内容 |
|------|---------|
| 2026-01-06 | 新增 `getPendingRewards` 接口，支持区分大小节点可领取收益 |
| 2026-01-06 | 新增 `pendingSmallRewards` 和 `pendingBigRewards` 状态变量 |

