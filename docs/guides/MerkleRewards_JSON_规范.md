## 2) 目标（⚠️已废弃：你已选择 B2 全链上计算）
这份文档最初用来约定：**后端离线计算奖励 → 输出 Merkle JSON → 前端/脚本把 JSON 喂给链上合约** 的标准格式。

✅ 但你已明确选择：**B2，所有奖励都改成链上计算**，因此现在系统的推荐/业绩/炸弹池不再依赖 JSON/Merkle：
- `ReferralReward.sol`：链上用 `OnchainRewardsController` 记录当日活动，再由 owner 批量 `computeDay()` 生成 `pending`，用户按天 `claim(day)` 领取
- `PerformanceReward.sol`：链上用 `teamPerformanceU` + `activeTotalU`（等级加成）批量计算 `pending`，用户按天领取
- `BombPool.sol`：链上批量计算 `entitlementAmount`，再按 14:00/18:00/24:00 三段解锁领取（不再需要 proof）

> 本文档保留为历史参考；等你确认“彻底不再使用 Merkle/JSON”后，我可以再把脚本与相关章节一起清理。

当前链上合约（历史两种模式；B2 已替代模式B的 Merkle 领取）：
- **模式A（单合约）**：`RewardDistributor.sol` 保存每日各 bucket 的 `root`，用户用 proof 自助领取
- **模式B（模块化，当前已支持）**：
  - `ReferralReward.sol`：kind=2/3（RefDirect/RefIndirect）
  - `PerformanceReward.sol`：kind=4（Team/业绩）
  - `BombPool.sol`：kind=5（Bomb）
  - `RewardDistributor.sol`：仍可用于 kind=0/1（NodeSmall/NodeBig）以及 LP/动态税拆分

> 注意：`BombPool`（kind=5）现在实现为 **B2 entitlement + 解锁曲线**，不再需要 Merkle proof。

---

## 2) 必须对齐的核心规则（最容易踩坑）

### **2.1 leaf（叶子）规则**
链上使用：

- **leaf** = `keccak256(abi.encodePacked(kind, wallet, amountLCV))`

其中：
- **kind**：奖励类别（uint8）
- **wallet**：用户的 `UserWallet` 地址（不是用户 EOA）
- **amountLCV**：该 wallet 在该 kind 下可领取的 LCV 数量（uint256，18 位精度）

### **2.2 哈希配对规则（hashPair）**
链上 `MerkleProof` 使用“可交换哈希”（commutative hashing），核心是：

- `hashPair(a,b) = keccak256(abi.encodePacked(min(a,b), max(a,b)))`

也就是 **每一步都先排序再哈希**。

### **2.3 奇数节点处理**
当某一层节点数量为奇数时：
- 最后一个节点 **复制自己** 与自己配对（常见做法）

---

## 3) kind（奖励类别枚举）
合约里是：

- `0` = NodeSmall（小节点，5%）
- `1` = NodeBig（大节点，3%）
- `2` = RefDirect（直推，5%）
- `3` = RefIndirect（间推，10%）
- `4` = Team（团队，50% + rounding 尾差）
- `5` = Bomb（炸弹池，5%）

---

## 4) JSON 输出建议格式（示例）
说明：
- 这里的 `proof` 是 bytes32 数组（每个元素是 `0x` 开头的 32 字节 hex）
- `amount` 推荐用字符串存（避免 JS number 精度问题）

```json
{
  "day": 21,
  "kind": 4,
  "root": "0xabc...def",
  "claims": [
    {
      "user": "0xUserEOA...",
      "wallet": "0xUserWallet...",
      "amount": "100000000000000000000",
      "proof": [
        "0x111...222",
        "0x333...444"
      ]
    }
  ]
}
```

---

## 5) 前端/脚本喂给链上合约的顺序（推荐）
1. owner 在**对应合约**设置 root：
   - kind=2/3 → `ReferralReward.setKindRoot(day, kind, root)`
   - kind=4 → `PerformanceReward.setRoot(day, root)`
   - kind=5 → `BombPool.setRoot(day, root)`
   - kind=0/1（若仍使用 RewardDistributor）→ `RewardDistributor.setKindRoot(day, kind, root)`
2. 用户本人（EOA）调用对应合约的 `claim(...)`
3. 合约会把 LCV 转给 `wallet`，并调用 `wallet.recordDappLCV(amount, dayPriceU)`

---

## 6) 建议你做的自检（强烈推荐）
后端生成 JSON 后，至少做一次本地验证：
- 用同一份 leaf/hashPair 规则，随机抽 1~5 个用户，验证 `MerkleProof.verify(proof, root, leaf)` 为 true

---

## 7) 本仓库的 TypeScript 生成脚本（推荐）

你现在已经确认后端字段是：
- `day, kind, wallet, amountLCV`（可选 `user` 仅用于展示）

仓库提供了脚本：`scripts/merkle/genRewardsMerkle.ts`  
它会把输入列表按 `day+kind` 分组，输出每组一个 JSON 文件：
- `day-<day>-kind-<kind>.json`

### 7.1 安装依赖

```bash
npm install
```

### 7.2 生成 JSON

```bash
npm run merkle:gen -- --in ./testdata/rewards-input.sample.json --out ./testdata/merkle_out
```

输出示例（每个文件都包含 root + claims[].proof）：
- `testdata/merkle_out/day-21-kind-4.json`


