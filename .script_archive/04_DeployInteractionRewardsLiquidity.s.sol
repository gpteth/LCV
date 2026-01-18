// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";
import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

interface ILCVTokenDeploy4 {
    function setTaxExempt(address account, bool status) external;
    function setPair(address pair) external;
    function setTaxReceivers(address bigNode, address smallNode) external;
}

/**
 * @notice 一键部署/绑定：InteractionContract + RewardDistributor + LiquidityManager（Router 撤LP版）
 *
 * ✅ 国库按你要求：使用固定地址（EOA/多签），不部署 Treasury 合约。
 *
 * 环境变量（必填）：
 * - PRIVATE_KEY：部署者私钥
 * - OWNER：InteractionContract/RewardDistributor/LiquidityManager 的 owner（建议多签/Timelock）
 * - EPH_TOKEN：EPH token 地址
 * - LCV_TOKEN：LCV token 地址
 * - PRICE_ORACLE：PriceOracle 地址
 * - TREASURY_ADDRESS：国库固定地址（EOA/多签）
 * - LCV_EPH_PAIR：Pancake v2 Pair 地址（也是 LP token 地址）
 * - BIG_NODE_RECEIVER / SMALL_NODE_RECEIVER：LCVToken 税收接收（若已设置可留空但脚本会 try）
 *
 * B2（全链上计算奖励，可选但强烈建议配置）：
 * - ACCOUNT_MANAGER：AccountManager 地址（用于推荐关系、UserWallet 映射、全用户列表）
 * - BOND_CORE：BondCore 地址（用于 activeTotalU 等级加成；并配置 rewardsController 上报）
 *
 * 环境变量（可选）：
 * - PANCAKE_V2_ROUTER：Router 地址（BSC 默认 0x10ED...）
 * - SLIPPAGE_BPS：撤LP滑点保护（默认 300=3%）
 *
 * 说明：
 * - 这个脚本会尽量帮你“把能绑的都绑上”，但很多动作可能需要 owner 权限；
 *   如果你把 owner 配成多签，脚本里部分 try/catch 会静默失败，你再用多签补执行即可。
 */
contract DeployInteractionRewardsLiquidity is Script {
    address internal constant PANCAKE_V2_ROUTER_BSC = 0x10ED43C718714eb63d5aA57B78B54704E256024E;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        Cfg memory c;
        c.owner = vm.envAddress("OWNER");
        c.eph = vm.envAddress("EPH_TOKEN");
        c.lcv = vm.envAddress("LCV_TOKEN");
        c.oracle = vm.envAddress("PRICE_ORACLE");
        c.treasury = vm.envAddress("TREASURY_ADDRESS");
        c.pair = vm.envAddress("LCV_EPH_PAIR");

        c.router = vm.envOr("PANCAKE_V2_ROUTER", PANCAKE_V2_ROUTER_BSC);
        c.slippageBps = vm.envOr("SLIPPAGE_BPS", uint256(300));

        c.bigNode = vm.envOr("BIG_NODE_RECEIVER", address(0));
        c.smallNode = vm.envOr("SMALL_NODE_RECEIVER", address(0));

        c.accountManager = vm.envOr("ACCOUNT_MANAGER", address(0));
        c.bondCore = vm.envOr("BOND_CORE", address(0));

        vm.startBroadcast(pk);
        _deploy(c);
        vm.stopBroadcast();
    }

    struct Cfg {
        address owner;
        address eph;
        address lcv;
        address oracle;
        address treasury;
        address pair;
        address router;
        uint256 slippageBps;
        address bigNode;
        address smallNode;
        address accountManager;
        address bondCore;
    }

    function _deploy(Cfg memory c) internal {
        console.log("=== Deploy Interaction + Rewards + LiquidityManager ===");
        console.log("owner:", c.owner);
        console.log("treasury:", c.treasury);
        console.log("eph:", c.eph);
        console.log("lcv:", c.lcv);
        console.log("oracle:", c.oracle);
        console.log("pair:", c.pair);
        console.log("router:", c.router);
        console.log("slippageBps:", c.slippageBps);
        console.log("accountManager(B2):", c.accountManager);
        console.log("bondCore(B2):", c.bondCore);

        InteractionContract ic = new InteractionContract();
        ic.initialize(c.owner, c.eph, c.lcv, c.oracle, c.treasury, c.owner);
        RewardDistributor rd = new RewardDistributor();
        rd.initialize(c.owner, c.lcv, address(ic));
        rd.setLPReceiver(c.owner);
        rd.setDynamicTaxReceiver(c.owner);
        ic.setRewardReceiver(address(rd));

        if (c.accountManager != address(0) && c.bondCore != address(0)) {
            OnchainRewardsController oc = new OnchainRewardsController();
            oc.initialize(c.owner, c.accountManager);
            ReferralReward rr = new ReferralReward();
            rr.initialize(c.owner, c.lcv, address(rd), c.accountManager, address(oc));
            PerformanceReward pr = new PerformanceReward();
            pr.initialize(c.owner, c.lcv, address(rd), c.accountManager, address(oc), c.bondCore);
            BombPool bp = new BombPool();
            bp.initialize(c.owner, c.lcv, address(rd), c.accountManager, address(oc));
            rd.setReferralReward(address(rr));
            rd.setPerformanceReward(address(pr));
            rd.setBombPool(address(bp));
            try oc.setBondCore(c.bondCore) {} catch {}
            (bool ok, ) = c.bondCore.call(abi.encodeWithSignature("setRewardsController(address)", address(oc)));
            ok;
            console.log("OnchainRewardsController(B2):", address(oc));
            console.log("ReferralReward(B2):", address(rr));
            console.log("PerformanceReward(B2):", address(pr));
            console.log("BombPool(B2):", address(bp));
        } else {
            console.log("B2 modules skipped: set ACCOUNT_MANAGER and BOND_CORE to enable on-chain reward calculation.");
        }

        LiquidityManager lm = new LiquidityManager();
        lm.initialize(c.owner, c.lcv, c.eph, c.treasury, address(ic), c.router, c.pair);
        if (c.slippageBps != 300) lm.setSlippageBps(c.slippageBps);
        ic.setLiquidityManager(address(lm));

        try ILCVTokenDeploy4(c.lcv).setTaxExempt(address(ic), true) {} catch {}
        try ILCVTokenDeploy4(c.lcv).setTaxExempt(address(lm), true) {} catch {}
        if (c.pair != address(0)) {
            try ILCVTokenDeploy4(c.lcv).setPair(c.pair) {} catch {}
        }
        if (c.bigNode != address(0) && c.smallNode != address(0)) {
            try ILCVTokenDeploy4(c.lcv).setTaxReceivers(c.bigNode, c.smallNode) {} catch {}
        }

        console.log("InteractionContract:", address(ic));
        console.log("RewardDistributor:", address(rd));
        console.log("LiquidityManager:", address(lm));
    }
}


