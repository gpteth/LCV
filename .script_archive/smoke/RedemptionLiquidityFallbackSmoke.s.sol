// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {EPHToken} from "../../src/tokens/EPHToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";

import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";
import {MockPancakeV2Router} from "../../test/mocks/MockPancakeV2Router.sol";
import {MockPancakeV2PairFull} from "../../test/mocks/MockPancakeV2PairFull.sol";

/**
 * @notice 演示级冒烟脚本：LCV 不够 -> LiquidityManager 用 Router 撤 LP 补足 -> 兑付成功
 *
 * 运行方式（本地 anvil）：
 * FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/smoke/RedemptionLiquidityFallbackSmoke.s.sol:RedemptionLiquidityFallbackSmoke \
 *   --rpc-url http://127.0.0.1:8545 --broadcast -vv
 *
 * 演示点：
 * - InteractionContract.triggerDailyRedemption(day) 里，若自身 LCV 不够，会调用 LiquidityManager.withdrawLCVForRewards()
 * - LiquidityManager 在 LCV 不够时会：
 *   1) 计算需要撤多少 LP
 *   2) 调 Pancake v2 Router.removeLiquidity（带滑点保护）
 *   3) 把 EPH 全部打到 Treasury，把 LCV 转给 InteractionContract 用于补发
 */
contract RedemptionLiquidityFallbackSmoke is Script {
    uint256 internal constant PK0 =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    address internal constant A0 = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;

    uint256 internal constant ONE = 1e18;

    function run() external {
        console.log("=== Redemption + LiquidityManager Fallback Smoke (anvil) ===");

        vm.startBroadcast(PK0);

        address treasury = makeAddr("treasury");

        // 1) 部署代币
        EPHToken eph = new EPHToken();
        eph.initialize(A0, A0);
        LCVToken lcv = new LCVToken();
        lcv.initialize(A0, A0);
        lcv.setInteractionContract(A0);

        // 2) mock oracle（1U=1EPH，1U=1LCV）
        MockOracleLCVUSDT oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(ONE);
        oracle.setLCVPriceUSDT(ONE);

        // 3) 部署 InteractionContract + RewardDistributor
        InteractionContract ic = new InteractionContract();
        ic.initialize(A0, address(eph), address(lcv), address(oracle), treasury, A0);
        RewardDistributor rd = new RewardDistributor();
        rd.initialize(A0, address(lcv), address(ic));
        rd.setLPReceiver(makeAddr("lpReceiver"));
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));
        ic.setRewardReceiver(address(rd));

        // 4) 部署全功能 Pair（同时支持 swap + burn）+ Router
        MockPancakeV2PairFull pair = new MockPancakeV2PairFull(address(eph), address(lcv)); // token0=EPH token1=LCV
        MockPancakeV2Router router = new MockPancakeV2Router(address(pair));

        // 5) 配置 LCVToken（pair + 免税）
        // 注意：给 pair 预置 LCV 必须在 setPair 之前，否则会被当成卖出扣税
        lcv.transfer(address(pair), 10_000 * ONE);
        // EPH 给 pair（EPH 初始铸造给 ephMgmt=A0，所以由 A0 转）
        eph.transfer(address(pair), 10_000 * ONE);
        pair.sync();

        lcv.setPair(address(pair));
        lcv.setTaxReceivers(makeAddr("bigNode"), makeAddr("smallNode"));
        lcv.setTaxExempt(address(ic), true);
        lcv.setTaxExempt(A0, true); // liquidityReceiver 免税，避免初始化过程被当卖出扣税
        lcv.setBuyEnabled(true);

        // 6) 部署 LiquidityManager（Router 撤LP版），并把 LP token 给它（模拟项目方持有 LP）
        LiquidityManager lm = new LiquidityManager();
        lm.initialize(A0, address(lcv), address(eph), treasury, address(ic), address(router), address(pair));
        lm.setSlippageBps(300); // 3%
        ic.setLiquidityManager(address(lm));

        // 关键：撤LP时 Pair -> LiquidityManager 的 LCV 转账不应被当成“买入”扣税
        // 否则会出现：LM 实际收到的 LCV < 预估值，导致 IC 最后检查余额不足而 revert。
        lcv.setTaxExempt(address(lm), true);

        // 给 LiquidityManager 一些 LP（代表可撤LP的头寸）
        // 这里直接 mint LP（mock 简化）；真实环境是 addLiquidity 得到
        pair.mintLP(address(lm), 100 * ONE);

        console.log("EPH:", address(eph));
        console.log("LCV:", address(lcv));
        console.log("Oracle:", address(oracle));
        console.log("IC:", address(ic));
        console.log("RD:", address(rd));
        console.log("Pair:", address(pair));
        console.log("Router:", address(router));
        console.log("LM:", address(lm));
        console.log("Treasury:", treasury);

        // 7) 选择一个“已经到 T+1”的 day，避免脚本里用 vm.warp（broadcast 时 warp 不会改变链上时间）
        // currentDay = floor(now / 1 days)
        // 取 day = currentDay - 1，则 now >= (day + 1) * 1 days 恒成立
        uint256 cur = ic.currentDay();
        require(cur > 0, "day=0");
        uint256 day = cur - 1;
        uint256 amountU = 2_000 * ONE; // 需要 2000 LCV

        ic.recordDailyReinvestU(day, amountU);

        // 给 IC 足够 EPH 让它去买（但会被 priceImpact 限制，买到的 LCV 可能不够）
        eph.transfer(address(ic), 2_000 * ONE);
        // 给 IC 预存一点点 LCV（明显不够）
        lcv.transfer(address(ic), 10 * ONE);

        console.log("Before redeem:");
        console.log("  IC EPH:", eph.balanceOf(address(ic)));
        console.log("  IC LCV:", lcv.balanceOf(address(ic)));
        console.log("  LM LP:", pair.balanceOf(address(lm)));
        console.log("  Treasury EPH:", eph.balanceOf(treasury));

        ic.triggerDailyRedemption(day);

        console.log("After redeem:");
        console.log("  RD dayAvailable:", rd.dayAvailable(day));
        console.log("  IC redeemed:", ic.redeemed(day));
        console.log("  Treasury EPH:", eph.balanceOf(treasury));
        console.log("  LM LP:", pair.balanceOf(address(lm)));

        vm.stopBroadcast();

        console.log("=== Smoke End ===");
    }
}


