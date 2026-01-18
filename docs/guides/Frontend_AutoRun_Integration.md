# 前端集成指南：自动触发奖励结算

## 概述

本指南说明如何在前端集成自动触发奖励结算功能，让用户在执行交易时自动推进奖励计算和分发。

## 核心概念

### 自动触发机制

用户执行以下交易时，合约会自动触发昨天的奖励结算：

- ✅ 下单（createBond）
- ✅ 复投（reinvest）
- ✅ 领取本金/利息（claimPrincipal/claimInterest）
- ✅ 一键领取（claimAll*）
- ✅ 卖出（executeSellForWallet）

### Gas 消耗

- **主交易 gas**：200k - 500k（取决于交易类型）
- **结算 gas**：最多 5M（有限制，失败不影响主交易）
- **总计**：约 5.2M - 5.5M

## 前端实现

### 1. Gas 估算和提示

```typescript
import { ethers } from 'ethers';

interface TransactionEstimate {
  mainGas: bigint;
  settlementGas: bigint;
  totalGas: bigint;
  estimatedCost: string;
}

/**
 * 估算交易 gas（包含自动结算）
 */
async function estimateTransactionWithSettlement(
  contract: ethers.Contract,
  method: string,
  args: any[],
  gasPrice: bigint
): Promise<TransactionEstimate> {
  // 1. 估算主交易 gas
  const mainGas = await contract[method].estimateGas(...args);
  
  // 2. 结算 gas（固定 5M 上限）
  const settlementGas = 5_000_000n;
  
  // 3. 总 gas（留 20% 余量）
  const totalGas = (mainGas + settlementGas) * 120n / 100n;
  
  // 4. 估算成本
  const estimatedCost = ethers.formatEther(totalGas * gasPrice);
  
  return {
    mainGas,
    settlementGas,
    totalGas,
    estimatedCost
  };
}

/**
 * 显示交易确认对话框
 */
async function showTransactionConfirmation(
  action: string,
  estimate: TransactionEstimate
): Promise<boolean> {
  const message = `
    即将执行：${action}
    
    Gas 估算：
    - 主交易：${estimate.mainGas.toLocaleString()}
    - 奖励结算：最多 ${estimate.settlementGas.toLocaleString()}
    - 总计：约 ${estimate.totalGas.toLocaleString()}
    
    预估费用：${estimate.estimatedCost} BNB
    
    注意：此交易将自动处理昨天的奖励结算
    如果结算失败，主交易仍会成功
    
    是否继续？
  `;
  
  return confirm(message);
}
```

### 2. 下单示例

```typescript
/**
 * 创建债券（会自动触发昨天的奖励结算）
 */
async function createBond(
  bondCore: ethers.Contract,
  packageId: number,
  amountU: bigint
) {
  try {
    // 1. 获取当前 gas price
    const provider = bondCore.runner?.provider;
    if (!provider) throw new Error('No provider');
    
    const feeData = await provider.getFeeData();
    const gasPrice = feeData.gasPrice || 0n;
    
    // 2. 估算 gas
    const estimate = await estimateTransactionWithSettlement(
      bondCore,
      'createBond',
      [packageId, amountU],
      gasPrice
    );
    
    // 3. 显示确认对话框
    const confirmed = await showTransactionConfirmation(
      `下单 ${ethers.formatUnits(amountU, 18)} U`,
      estimate
    );
    
    if (!confirmed) {
      console.log('用户取消交易');
      return;
    }
    
    // 4. 执行交易
    console.log('正在下单...');
    const tx = await bondCore.createBond(packageId, amountU, {
      gasLimit: estimate.totalGas
    });
    
    console.log('交易已提交:', tx.hash);
    console.log('等待确认...');
    
    // 5. 等待确认
    const receipt = await tx.wait();
    
    console.log('交易成功!');
    console.log('- 下单完成');
    console.log('- 昨天的奖励已自动结算');
    console.log('- Gas 使用:', receipt.gasUsed.toString());
    
    return receipt;
    
  } catch (error: any) {
    console.error('交易失败:', error);
    
    // 解析错误
    if (error.code === 'ACTION_REJECTED') {
      console.log('用户拒绝交易');
    } else if (error.code === 'INSUFFICIENT_FUNDS') {
      console.log('余额不足');
    } else {
      console.log('错误信息:', error.message);
    }
    
    throw error;
  }
}
```

### 3. 复投示例

```typescript
/**
 * 复投（会自动触发昨天的奖励结算）
 */
async function reinvest(
  bondCore: ethers.Contract,
  bondId: number,
  stage: number,
  useInternal: boolean = false
) {
  try {
    const provider = bondCore.runner?.provider;
    if (!provider) throw new Error('No provider');
    
    const feeData = await provider.getFeeData();
    const gasPrice = feeData.gasPrice || 0n;
    
    const estimate = await estimateTransactionWithSettlement(
      bondCore,
      'reinvest',
      [bondId, stage, useInternal],
      gasPrice
    );
    
    const confirmed = await showTransactionConfirmation(
      `复投债券 #${bondId} 阶段 ${stage}`,
      estimate
    );
    
    if (!confirmed) return;
    
    console.log('正在复投...');
    const tx = await bondCore.reinvest(bondId, stage, useInternal, {
      gasLimit: estimate.totalGas
    });
    
    console.log('交易已提交:', tx.hash);
    const receipt = await tx.wait();
    
    console.log('复投成功!');
    console.log('- 昨天的奖励已自动结算');
    
    return receipt;
    
  } catch (error) {
    console.error('复投失败:', error);
    throw error;
  }
}
```

### 4. 卖出示例

```typescript
/**
 * 卖出 LCV（会自动触发最近 3 天的奖励结算）
 */
async function sellLCV(
  interactionContract: ethers.Contract,
  userWallet: string,
  sellAmount: bigint,
  otherUsed: bigint,
  dappUsed: bigint
) {
  try {
    const provider = interactionContract.runner?.provider;
    if (!provider) throw new Error('No provider');
    
    const feeData = await provider.getFeeData();
    const gasPrice = feeData.gasPrice || 0n;
    
    // 注意：卖出会触发 autoRun(3)，处理最近 3 天
    const estimate = await estimateTransactionWithSettlement(
      interactionContract,
      'executeSellForWallet',
      [userWallet, sellAmount, otherUsed, dappUsed],
      gasPrice
    );
    
    const confirmed = await showTransactionConfirmation(
      `卖出 ${ethers.formatUnits(sellAmount, 18)} LCV`,
      estimate
    );
    
    if (!confirmed) return;
    
    console.log('正在卖出...');
    const tx = await interactionContract.executeSellForWallet(
      userWallet,
      sellAmount,
      otherUsed,
      dappUsed,
      {
        gasLimit: estimate.totalGas
      }
    );
    
    console.log('交易已提交:', tx.hash);
    const receipt = await tx.wait();
    
    console.log('卖出成功!');
    console.log('- 最近 3 天的奖励已自动结算');
    
    return receipt;
    
  } catch (error) {
    console.error('卖出失败:', error);
    throw error;
  }
}
```

### 5. 手动触发结算

```typescript
/**
 * 手动触发某天的奖励结算（可选功能）
 */
async function manualSettlement(
  interactionContract: ethers.Contract,
  day: number
) {
  try {
    console.log(`正在结算 day ${day}...`);
    
    const tx = await interactionContract.autoRunForDay(day, 30, {
      gasLimit: 6_000_000  // 给足够的 gas
    });
    
    console.log('交易已提交:', tx.hash);
    const receipt = await tx.wait();
    
    console.log(`Day ${day} 结算完成!`);
    console.log('Gas 使用:', receipt.gasUsed.toString());
    
    return receipt;
    
  } catch (error) {
    console.error('结算失败:', error);
    throw error;
  }
}

/**
 * 检查某天是否需要结算
 */
async function checkSettlementStatus(
  interactionContract: ethers.Contract,
  day: number
): Promise<{
  needsSettlement: boolean;
  reinvestU: bigint;
  redeemed: boolean;
}> {
  const reinvestU = await interactionContract.dailyReinvestU(day);
  const redeemed = await interactionContract.redeemed(day);
  
  return {
    needsSettlement: reinvestU > 0n && !redeemed,
    reinvestU,
    redeemed
  };
}
```

## UI 组件示例

### 交易确认对话框

```tsx
import React from 'react';

interface TransactionConfirmDialogProps {
  action: string;
  estimate: TransactionEstimate;
  onConfirm: () => void;
  onCancel: () => void;
}

export function TransactionConfirmDialog({
  action,
  estimate,
  onConfirm,
  onCancel
}: TransactionConfirmDialogProps) {
  return (
    <div className="dialog">
      <h2>确认交易</h2>
      
      <div className="action">
        <strong>操作：</strong> {action}
      </div>
      
      <div className="gas-estimate">
        <h3>Gas 估算</h3>
        <table>
          <tbody>
            <tr>
              <td>主交易：</td>
              <td>{estimate.mainGas.toLocaleString()}</td>
            </tr>
            <tr>
              <td>奖励结算：</td>
              <td>最多 {estimate.settlementGas.toLocaleString()}</td>
            </tr>
            <tr>
              <td><strong>总计：</strong></td>
              <td><strong>约 {estimate.totalGas.toLocaleString()}</strong></td>
            </tr>
          </tbody>
        </table>
        
        <div className="cost">
          预估费用：<strong>{estimate.estimatedCost} BNB</strong>
        </div>
      </div>
      
      <div className="notice">
        <p>💡 此交易将自动处理昨天的奖励结算</p>
        <p>✅ 如果结算失败，主交易仍会成功</p>
      </div>
      
      <div className="buttons">
        <button onClick={onCancel}>取消</button>
        <button onClick={onConfirm} className="primary">确认</button>
      </div>
    </div>
  );
}
```

### 手动结算按钮

```tsx
import React, { useState, useEffect } from 'react';

interface ManualSettlementButtonProps {
  interactionContract: ethers.Contract;
}

export function ManualSettlementButton({
  interactionContract
}: ManualSettlementButtonProps) {
  const [currentDay, setCurrentDay] = useState<number>(0);
  const [pendingDays, setPendingDays] = useState<number[]>([]);
  const [loading, setLoading] = useState(false);
  
  useEffect(() => {
    loadPendingDays();
  }, []);
  
  async function loadPendingDays() {
    const day = await interactionContract.currentDay();
    setCurrentDay(Number(day));
    
    // 检查最近 7 天是否有未结算的
    const pending: number[] = [];
    for (let d = Number(day) - 7; d < Number(day); d++) {
      if (d < 0) continue;
      const status = await checkSettlementStatus(interactionContract, d);
      if (status.needsSettlement) {
        pending.push(d);
      }
    }
    setPendingDays(pending);
  }
  
  async function handleManualSettle(day: number) {
    setLoading(true);
    try {
      await manualSettlement(interactionContract, day);
      alert(`Day ${day} 结算成功!`);
      await loadPendingDays();
    } catch (error) {
      alert(`结算失败: ${error.message}`);
    } finally {
      setLoading(false);
    }
  }
  
  if (pendingDays.length === 0) {
    return (
      <div className="settlement-status">
        ✅ 所有奖励已结算
      </div>
    );
  }
  
  return (
    <div className="manual-settlement">
      <h3>⚠️ 有 {pendingDays.length} 天的奖励待结算</h3>
      <p>这些天数可能因为用户交易较少而未自动结算</p>
      
      <div className="pending-days">
        {pendingDays.map(day => (
          <button
            key={day}
            onClick={() => handleManualSettle(day)}
            disabled={loading}
          >
            结算 Day {day}
          </button>
        ))}
      </div>
      
      <p className="hint">
        💡 提示：用户的日常交易（下单、复投、领取、卖出）会自动触发结算
      </p>
    </div>
  );
}
```

## 最佳实践

### 1. Gas 优化

```typescript
// ✅ 推荐：使用动态 gas limit
const gasLimit = estimate.totalGas;

// ❌ 不推荐：固定 gas limit
const gasLimit = 6_000_000n;  // 可能不够或浪费
```

### 2. 错误处理

```typescript
try {
  const tx = await bondCore.createBond(packageId, amountU, {
    gasLimit: estimate.totalGas
  });
  await tx.wait();
  
} catch (error: any) {
  // 解析具体错误
  if (error.code === 'ACTION_REJECTED') {
    // 用户拒绝
  } else if (error.code === 'INSUFFICIENT_FUNDS') {
    // 余额不足
  } else if (error.message.includes('NoPackage')) {
    // 套餐不存在
  } else {
    // 其他错误
  }
}
```

### 3. 用户体验

```typescript
// ✅ 推荐：显示详细的交易状态
console.log('1/3 准备交易...');
console.log('2/3 等待确认...');
console.log('3/3 交易成功!');

// ✅ 推荐：显示结算信息
console.log('- 主交易完成');
console.log('- 昨天的奖励已自动结算');

// ✅ 推荐：提供手动结算选项
<ManualSettlementButton />
```

## 测试建议

### 1. 单元测试

```typescript
describe('Auto Settlement', () => {
  it('should estimate gas correctly', async () => {
    const estimate = await estimateTransactionWithSettlement(
      bondCore,
      'createBond',
      [1, ethers.parseUnits('100', 18)],
      ethers.parseUnits('5', 'gwei')
    );
    
    expect(estimate.mainGas).to.be.gt(0);
    expect(estimate.settlementGas).to.equal(5_000_000n);
    expect(estimate.totalGas).to.be.gt(estimate.mainGas);
  });
  
  it('should handle settlement failure gracefully', async () => {
    // 模拟结算失败
    // 验证主交易仍然成功
  });
});
```

### 2. 集成测试

```typescript
describe('Transaction Flow', () => {
  it('should create bond and trigger settlement', async () => {
    const tx = await createBond(bondCore, 1, ethers.parseUnits('100', 18));
    expect(tx).to.not.be.null;
    
    // 验证债券创建成功
    // 验证结算被触发（通过事件）
  });
});
```

## 总结

✅ 所有主要交易都会自动触发奖励结算  
✅ Gas 估算包含结算成本  
✅ 失败不影响主交易  
✅ 提供手动结算选项  
✅ 用户体验友好  

你的前端只需要正常调用合约方法，结算会自动在后台进行！
