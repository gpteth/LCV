# AccountManager 合约 API 文档

> 中心化后端调用指南 - 账号注册与推荐关系管理

---

## 📋 目录

1. [合约信息](#合约信息)
2. [写入接口（后端常用）](#写入接口后端常用)
   - [batchRegister - 批量注册用户](#1-batchregister---批量注册用户)
   - [setReferrer - 修改推荐人](#2-setreferrer---修改推荐人)
   - [setLevel - 设置用户等级](#3-setlevel---设置用户等级)
   - [updateAccount - 账号迁移](#4-updateaccount---账号迁移)
3. [查询接口](#查询接口)
   - [isRegistered - 是否已注册](#1-isregistered---是否已注册)
   - [getReferrer - 获取推荐人](#2-getreferrer---获取推荐人)
   - [getWallet - 获取用户钱包](#3-getwallet---获取用户钱包)
   - [getLevel - 获取用户等级](#4-getlevel---获取用户等级)
   - [getDirectReferrals - 获取直推列表](#5-getdirectreferrals---获取直推列表)
   - [accounts - 获取完整账号信息](#6-accounts---获取完整账号信息)
   - [totalUsers - 总用户数](#7-totalusers---总用户数)
   - [getUsers - 分页获取用户列表](#8-getusers---分页获取用户列表)
4. [事件（Events）](#事件events)
5. [错误码](#错误码)
6. [调用示例（JavaScript）](#调用示例javascript)
7. [注意事项](#注意事项)

---

## 合约信息

| 项目 | 值 |
|------|------|
| **合约名称** | AccountManager |
| **网络** | BSC 测试网 |
| **合约地址** | `见 deployed-addresses.json` |
| **ABI 文件** | `exports/abis.ts` 或 `out/AccountManager.sol/AccountManager.json` |

---

## 写入接口（后端常用）

### 1. batchRegister - 批量注册用户

**⭐ 中心化后台专用，无时间锁，支持智能排序**

#### 函数签名

```solidity
function batchRegister(
    address[] calldata users,
    address[] calldata referrers
) external onlyBackendCaller
```

#### 入参

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `users` | `address[]` | ✅ | 用户地址数组 |
| `referrers` | `address[]` | ✅ | 对应的推荐人地址数组（无推荐人填 `0x0000000000000000000000000000000000000000`） |

#### 返回值

无返回值（交易成功即表示注册成功）

#### 事件

每个用户注册成功后触发：
```solidity
event Registered(address indexed user, address indexed referrer, address indexed wallet);
```

全部注册完成后触发：
```solidity
event BatchRegistered(uint256 count);
```

#### 特性说明

| 特性 | 说明 |
|------|------|
| ✅ **无时间锁** | 直接调用，无需等待 |
| ✅ **智能排序** | 自动处理依赖关系，推荐人自动先注册 |
| ✅ **一次搞定** | 同一批次内 A→B→C 关系自动处理，无需分批 |
| ✅ **幂等** | 已注册的用户自动跳过，不会报错 |
| ⚠️ 每次最多 | **200 个用户** |
| 🔐 权限 | `backendCaller` 或 `owner` |

#### 调用示例

```javascript
// 假设推荐关系：A(无上级) ← B ← C
// 顺序随意，合约会自动按依赖关系处理

const users = [
    "0xCCC...",  // C 用户
    "0xBBB...",  // B 用户
    "0xAAA..."   // A 用户（根用户）
];

const referrers = [
    "0xBBB...",  // C 的推荐人是 B
    "0xAAA...",  // B 的推荐人是 A
    "0x0000000000000000000000000000000000000000"  // A 无推荐人
];

const tx = await accountManager.batchRegister(users, referrers);
await tx.wait();
console.log("批量注册成功！");
```

---

### 2. setReferrer - 修改推荐人

**管理员修复推荐关系**

#### 函数签名

```solidity
function setReferrer(address user, address newReferrer) external onlyOwner
```

#### 入参

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `user` | `address` | ✅ | 用户地址 |
| `newReferrer` | `address` | ✅ | 新推荐人地址（0x0 表示无推荐人） |

#### 返回值

无

#### 事件

```solidity
event ReferrerUpdated(address indexed user, address indexed oldReferrer, address indexed newReferrer);
```

#### 权限

`backendCaller` 或 `owner`

---

### 3. setLevel - 设置用户等级

#### 函数签名

```solidity
function setLevel(address user, uint8 newLevel) external onlyOwner
```

#### 入参

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `user` | `address` | ✅ | 用户地址 |
| `newLevel` | `uint8` | ✅ | 新等级（0=V0, 1=V1, ... 6=V6） |

#### 返回值

无

#### 事件

```solidity
event LevelUpdated(address indexed user, uint8 oldLevel, uint8 newLevel, string reason);
```

#### 注意

- 如果用户有节点，等级不会低于 V1

---

### 4. updateAccount - 账号迁移

**将旧账号迁移到新账号（推荐关系 + 节点）**

#### 函数签名

```solidity
function updateAccount(address oldUser, address newUser) external onlyOwner returns (address newWallet)
```

#### 入参

| 参数 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `oldUser` | `address` | ✅ | 旧用户地址 |
| `newUser` | `address` | ✅ | 新用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| `newWallet` | `address` | 新用户的钱包地址 |

#### 迁移内容

| 内容 | 是否迁移 |
|------|----------|
| 推荐人 | ✅ |
| 直推列表 | ✅ |
| 节点份额 | ✅ |
| 等级 | ✅ |
| 钱包资产 | ❌（需用户自行处理） |

#### 权限

`backendCaller` 或 `owner`

---

## 查询接口

### 1. isRegistered - 是否已注册

```solidity
function isRegistered(address user) external view returns (bool)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `bool` | `true` = 已注册, `false` = 未注册 |

#### 示例

```javascript
const registered = await accountManager.isRegistered("0x123...");
console.log(registered ? "已注册" : "未注册");
```

---

### 2. getReferrer - 获取推荐人

```solidity
function getReferrer(address user) external view returns (address)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `address` | 推荐人地址（无推荐人返回 `0x0`） |

#### 注意

- 如果 `user` 未注册，返回 `0x0`
- 如果 `user` 无推荐人，也返回 `0x0`
- 建议先调用 `isRegistered` 判断用户是否存在

---

### 3. getWallet - 获取用户钱包

```solidity
function getWallet(address user) external view returns (address)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `address` | 用户的 UserWallet 合约地址 |

---

### 4. getLevel - 获取用户等级

```solidity
function getLevel(address user) external view returns (uint8)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `uint8` | 等级（0=V0, 1=V1, ... 6=V6） |

---

### 5. getDirectReferrals - 获取直推列表

```solidity
function getDirectReferrals(address user) external view returns (address[] memory)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `address[]` | 该用户的直推用户地址数组 |

---

### 6. accounts - 获取完整账号信息

```solidity
function accounts(address user) external view returns (
    address referrer,
    address wallet,
    uint8 level,
    bool registered
)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `user` | `address` | 用户地址 |

#### 返回值

| 字段 | 类型 | 说明 |
|------|------|------|
| `referrer` | `address` | 推荐人地址 |
| `wallet` | `address` | UserWallet 地址 |
| `level` | `uint8` | 等级 |
| `registered` | `bool` | 是否已注册 |

#### 示例

```javascript
const info = await accountManager.accounts("0x123...");
console.log({
    推荐人: info.referrer,
    钱包: info.wallet,
    等级: info.level,
    已注册: info.registered
});
```

---

### 7. totalUsers - 总用户数

```solidity
function totalUsers() external view returns (uint256)
```

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| - | `uint256` | 总注册用户数量 |

---

### 8. getUsers - 分页获取用户列表

```solidity
function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory users)
```

#### 入参

| 参数 | 类型 | 说明 |
|------|------|------|
| `offset` | `uint256` | 起始索引（从 0 开始） |
| `limit` | `uint256` | 获取数量 |

#### 返回值

| 返回值 | 类型 | 说明 |
|--------|------|------|
| `users` | `address[]` | 用户地址数组 |

#### 示例

```javascript
// 获取第 0-99 个用户
const users = await accountManager.getUsers(0, 100);

// 获取第 100-199 个用户
const users2 = await accountManager.getUsers(100, 100);
```

---

## 事件（Events）

| 事件名 | 参数 | 触发时机 |
|--------|------|----------|
| `Registered` | `user`, `referrer`, `wallet` | 用户注册成功 |
| `BatchRegistered` | `count` | 批量注册完成 |
| `ReferrerUpdated` | `user`, `oldReferrer`, `newReferrer` | 推荐人修改 |
| `LevelUpdated` | `user`, `oldLevel`, `newLevel`, `reason` | 等级变更 |
| `AccountMigrated` | `oldUser`, `newUser`, `oldWallet`, `newWallet` | 账号迁移 |
| `BackendCallerSet` | `caller` | 后台调用者设置 |

---

## 错误码

| 错误信息 | 原因 | 解决方案 |
|----------|------|----------|
| `AM: not backend` | 调用者不是 backendCaller 或 owner | 用正确的后台钱包调用 |
| `AM: empty` | 用户数组为空 | 至少传入 1 个用户 |
| `AM: length mismatch` | users 和 referrers 长度不一致 | 确保两个数组长度相同 |
| `AM: too many` | 超过 200 个用户 | 分批调用，每批 ≤200 |
| `AM: self ref` | 用户推荐自己 | 推荐人不能是用户本人 |
| `AM: already registered` | 用户已注册 | 无需处理（幂等） |
| `AM: not registered` | 用户未注册 | 先注册用户 |
| `AM: referrer not registered` | 推荐人未注册 | 确保推荐人在同一批次或已注册 |
| `AM: unresolved dependency` | 推荐人不在批次中且未注册 | 将推荐人也加入批次 |

---

## 调用示例（JavaScript）

### 环境准备

```javascript
const { ethers } = require("ethers");

// BSC 测试网 RPC
const provider = new ethers.JsonRpcProvider("https://data-seed-prebsc-1-s1.bnbchain.org:8545");

// 后台钱包私钥（⚠️ 生产环境请使用安全的密钥管理方案）
const wallet = new ethers.Wallet("你的私钥", provider);

// 合约地址
const ACCOUNT_MANAGER_ADDRESS = "0x..."; // 从 deployed-addresses.json 获取

// ABI（只需要用到的函数）
const ABI = [
    "function batchRegister(address[] calldata users, address[] calldata referrers) external",
    "function isRegistered(address user) external view returns (bool)",
    "function getReferrer(address user) external view returns (address)",
    "function accounts(address user) external view returns (address referrer, address wallet, uint8 level, bool registered)",
    "function getDirectReferrals(address user) external view returns (address[])",
    "function totalUsers() external view returns (uint256)",
    "function getUsers(uint256 offset, uint256 limit) external view returns (address[])",
    "event Registered(address indexed user, address indexed referrer, address indexed wallet)",
    "event BatchRegistered(uint256 count)"
];

const accountManager = new ethers.Contract(ACCOUNT_MANAGER_ADDRESS, ABI, wallet);
```

### 批量注册示例

```javascript
async function batchRegisterUsers() {
    // 推荐关系：A(无上级) ← B ← C ← D
    const users = [
        "0xDDD0000000000000000000000000000000000001", // D
        "0xCCC0000000000000000000000000000000000001", // C
        "0xBBB0000000000000000000000000000000000001", // B
        "0xAAA0000000000000000000000000000000000001"  // A
    ];
    
    const referrers = [
        "0xCCC0000000000000000000000000000000000001", // D 的推荐人是 C
        "0xBBB0000000000000000000000000000000000001", // C 的推荐人是 B
        "0xAAA0000000000000000000000000000000000001", // B 的推荐人是 A
        "0x0000000000000000000000000000000000000000"  // A 无推荐人
    ];
    
    try {
        console.log("开始批量注册...");
        const tx = await accountManager.batchRegister(users, referrers);
        console.log("交易已提交:", tx.hash);
        
        const receipt = await tx.wait();
        console.log("交易已确认，区块:", receipt.blockNumber);
        
        // 解析事件
        for (const log of receipt.logs) {
            try {
                const parsed = accountManager.interface.parseLog(log);
                if (parsed.name === "Registered") {
                    console.log(`✅ 注册成功: ${parsed.args.user} (推荐人: ${parsed.args.referrer})`);
                }
            } catch (e) {}
        }
    } catch (error) {
        console.error("注册失败:", error.message);
    }
}
```

### 查询用户信息示例

```javascript
async function queryUser(userAddress) {
    // 1. 检查是否注册
    const registered = await accountManager.isRegistered(userAddress);
    if (!registered) {
        console.log("用户未注册");
        return;
    }
    
    // 2. 获取完整信息
    const info = await accountManager.accounts(userAddress);
    console.log({
        用户: userAddress,
        推荐人: info.referrer,
        钱包: info.wallet,
        等级: `V${info.level}`,
        已注册: info.registered
    });
    
    // 3. 获取直推列表
    const directReferrals = await accountManager.getDirectReferrals(userAddress);
    console.log("直推列表:", directReferrals);
}
```

### 分页获取所有用户示例

```javascript
async function getAllUsers() {
    const total = await accountManager.totalUsers();
    console.log("总用户数:", total.toString());
    
    const allUsers = [];
    const pageSize = 100;
    
    for (let offset = 0; offset < total; offset += pageSize) {
        const users = await accountManager.getUsers(offset, pageSize);
        allUsers.push(...users);
        console.log(`已获取 ${allUsers.length}/${total} 个用户`);
    }
    
    return allUsers;
}
```

---

## 注意事项

### 1. 后台调用者设置

在使用 `batchRegister` 之前，需要由 **owner** 设置后台调用者地址：

```javascript
// 只有 owner 可以调用
await accountManager.setBackendCaller("后台钱包地址");
```

### 2. 批量注册顺序

虽然合约会自动处理依赖关系，但**推荐人必须在同一批次或已注册**：

```
✅ 正确：A、B、C 都在同一批次（合约自动排序）
✅ 正确：A 已注册，只传入 B、C
❌ 错误：只传入 C，但 B 未注册且不在批次中
```

### 3. Gas 费用估算

- 每注册一个用户约消耗 **~200,000 gas**（包含钱包创建）
- 批量 100 个用户约 **~20,000,000 gas**
- 建议每批 50-100 个用户

### 4. 大批量同步策略

```javascript
// 将 10000 个用户分成 100 批
const BATCH_SIZE = 100;
for (let i = 0; i < allUsers.length; i += BATCH_SIZE) {
    const batchUsers = allUsers.slice(i, i + BATCH_SIZE);
    const batchReferrers = allReferrers.slice(i, i + BATCH_SIZE);
    
    await accountManager.batchRegister(batchUsers, batchReferrers);
    console.log(`已完成 ${Math.min(i + BATCH_SIZE, allUsers.length)}/${allUsers.length}`);
    
    // 可选：等待几秒避免 nonce 冲突
    await new Promise(r => setTimeout(r, 2000));
}
```

---

## 更新日志

| 日期 | 版本 | 更新内容 |
|------|------|----------|
| 2026-01-06 | v1.0 | 新增 `batchRegister` 接口，无时间锁，支持智能排序 |

---

> 如有问题，请联系合约开发团队。

