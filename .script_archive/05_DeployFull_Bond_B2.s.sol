// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";

import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";

import {BondPackages} from "../../src/bond/BondPackages.sol";
import {BondCore} from "../../src/bond/BondCore.sol";

import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

interface ILCVTokenDeploy5 {
    function setTaxExempt(address account, bool status) external;
    function setPair(address pair) external;
    function setTaxReceivers(address bigNode, address smallNode) external;
}

interface ILCVTokenPairView5 {
    function pair() external view returns (address);
}

/**
 * @notice A：一键部署“Bond + B2奖励 + 核心交互 + 撤LP兜底”
 *
 * 你目前选择：B2（全链上计算奖励）+ ①C ②A ③A
 *
 * 部署内容（按顺序）：
 * 1) InteractionContract
 * 2) RewardDistributor（并绑定到 InteractionContract.rewardReceiver）
 * 3) LiquidityManager（并绑定到 InteractionContract.liquidityManager）
 * 4) UserWallet implementation + UserWalletFactory
 * 5) AccountManager（绑定 walletFactory）
 * 6) BondPackages + BondCore（绑定 AccountManager/Oracle/InteractionContract）
 * 7) OnchainRewardsController（绑定 AccountManager）
 * 8) ReferralReward / PerformanceReward / BombPool（三个模块，B2模式）
 * 9) 绑定：RewardDistributor -> 3个模块；InteractionContract 授权 recorder（BondCore + 3个模块）
 *
 * 环境变量（必填）：
 * - PRIVATE_KEY：部署者私钥（建议同时也是 OWNER，方便脚本直接配置）
 * - OWNER：系统 owner（InteractionContract / RewardDistributor / LiquidityManager / BondCore / BondPackages / Controller / Modules）
 * - TREASURY_ADDRESS：国库固定地址（EOA/多签）
 * - EPH_TOKEN：EPH token 地址
 * - LCV_TOKEN：LCV token 地址
 * - PRICE_ORACLE：PriceOracle 地址
 * - LCV_EPH_PAIR：Pancake v2 Pair 地址（也是 LP token）
 *
 * 环境变量（可选）：
 * - PANCAKE_V2_ROUTER：Router 地址（BSC 默认 0x10ED...）
 * - SLIPPAGE_BPS：撤LP滑点保护（默认 300=3%）
 * - BIG_NODE_RECEIVER / SMALL_NODE_RECEIVER：LCVToken 税收接收（如果尚未设置，可用脚本补）
 *
 * 注意：
 * - 如果 OWNER 不是当前广播地址，owner-only 的 setXXX 调用会 revert；本脚本默认你先用单签 EOA 作为 owner。
 * - B 步（已有 BondCore/AccountManager 仅补接 B2 模块）你已经有 `04_DeployInteractionRewardsLiquidity.s.sol` 了。
 */
contract DeployFullBondB2 is Script {
    address internal constant PANCAKE_V2_ROUTER_BSC = 0x10ED43C718714eb63d5aA57B78B54704E256024E;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        Cfg memory c;
        c.owner = vm.envAddress("OWNER");
        c.treasury = vm.envAddress("TREASURY_ADDRESS");
        c.eph = vm.envAddress("EPH_TOKEN");
        c.lcv = vm.envAddress("LCV_TOKEN");
        c.oracle = vm.envAddress("PRICE_ORACLE");
        c.pair = vm.envAddress("LCV_EPH_PAIR");
        c.router = vm.envOr("PANCAKE_V2_ROUTER", PANCAKE_V2_ROUTER_BSC);
        c.slippageBps = vm.envOr("SLIPPAGE_BPS", uint256(300));
        c.bigNode = vm.envOr("BIG_NODE_RECEIVER", address(0));
        c.smallNode = vm.envOr("SMALL_NODE_RECEIVER", address(0));

        vm.startBroadcast(pk);
        _deploy(c);
        vm.stopBroadcast();
    }

    struct Cfg {
        address owner;
        address treasury;
        address eph;
        address lcv;
        address oracle;
        address pair;
        address router;
        uint256 slippageBps;
        address bigNode;
        address smallNode;
    }

    function _deploy(Cfg memory c) internal {
        console.log("=== Deploy Full: Bond + B2 Rewards + Interaction + LiquidityManager ===");
        console.log("owner:", c.owner);
        console.log("treasury:", c.treasury);
        console.log("eph:", c.eph);
        console.log("lcv:", c.lcv);
        console.log("oracle:", c.oracle);
        console.log("pair:", c.pair);
        console.log("router:", c.router);
        console.log("slippageBps:", c.slippageBps);

        InteractionContract ic = new InteractionContract();
        ic.initialize(c.owner, c.eph, c.lcv, c.oracle, c.treasury, c.owner);

        RewardDistributor rd = new RewardDistributor();
        rd.initialize(c.owner, c.lcv, address(ic));
        rd.setLPReceiver(c.owner);
        rd.setDynamicTaxReceiver(c.owner);
        ic.setRewardReceiver(address(rd));

        LiquidityManager lm = new LiquidityManager();
        lm.initialize(c.owner, c.lcv, c.eph, c.treasury, address(ic), c.router, c.pair);
        if (c.slippageBps != 300) lm.setSlippageBps(c.slippageBps);
        ic.setLiquidityManager(address(lm));

        UserWallet impl = new UserWallet();
        UserWalletFactory wf = new UserWalletFactory();
        wf.initialize(c.owner, address(impl), c.eph, c.lcv, address(ic));

        AccountManager am = new AccountManager();
        am.initialize(c.owner, address(wf));

        BondPackages bpkg = new BondPackages();
        bpkg.initialize(c.owner);
        BondCore bc = new BondCore();
        bc.initialize(c.owner, address(am), address(bpkg), c.oracle, c.eph, address(ic));
        // 绑定利率增长的“首笔入金上线时间”触发器
        try bpkg.setBondCore(address(bc)) {} catch {}

        OnchainRewardsController oc = new OnchainRewardsController();
        oc.initialize(c.owner, address(am));
        oc.setBondCore(address(bc));

        ReferralReward rr = new ReferralReward();
        rr.initialize(c.owner, c.lcv, address(rd), address(am), address(oc));
        PerformanceReward pr = new PerformanceReward();
        pr.initialize(c.owner, c.lcv, address(rd), address(am), address(oc), address(bc));
        BombPool bomb = new BombPool();
        bomb.initialize(c.owner, c.lcv, address(rd), address(am), address(oc));

        rd.setReferralReward(address(rr));
        rd.setPerformanceReward(address(pr));
        rd.setBombPool(address(bomb));

        bc.setRewardsController(address(oc));

        ic.setBondCore(address(bc));
        ic.setAuthorizedRecorder(address(bc), true);
        // ✅ 方案2：允许用户在自己的 UserWallet 里“自助授权”BondCore（用于 useInternal=true 的复投/下单扣 internalInterestU）
        ic.setWalletOperator(address(bc), true);
        ic.setRewardRecorder(address(rr), true);
        ic.setRewardRecorder(address(pr), true);
        ic.setRewardRecorder(address(bomb), true);

        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(ic), true) {} catch {}
        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(lm), true) {} catch {}
        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(rd), true) {} catch {}
        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(rr), true) {} catch {}
        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(pr), true) {} catch {}
        try ILCVTokenDeploy5(c.lcv).setTaxExempt(address(bomb), true) {} catch {}

        if (c.pair != address(0)) {
            // ✅ setPair 只能调用一次：如果已设置过就跳过（避免广播 tx revert 导致脚本整体失败）
            address cur = address(0);
            try ILCVTokenPairView5(c.lcv).pair() returns (address p) {
                cur = p;
            } catch {}
            if (cur == address(0)) {
                ILCVTokenDeploy5(c.lcv).setPair(c.pair);
            }
        }
        if (c.bigNode != address(0) && c.smallNode != address(0)) {
            try ILCVTokenDeploy5(c.lcv).setTaxReceivers(c.bigNode, c.smallNode) {} catch {}
        }

        console.log("InteractionContract:", address(ic));
        console.log("RewardDistributor:", address(rd));
        console.log("LiquidityManager:", address(lm));
        console.log("UserWalletImpl:", address(impl));
        console.log("UserWalletFactory:", address(wf));
        console.log("AccountManager:", address(am));
        console.log("BondPackages:", address(bpkg));
        console.log("BondCore:", address(bc));
        console.log("OnchainRewardsController:", address(oc));
        console.log("ReferralReward(B2):", address(rr));
        console.log("PerformanceReward(B2):", address(pr));
        console.log("BombPool(B2):", address(bomb));

        // 写入 json 方便后续 cast/call 验证绑定（本地/测试网都通用）
        // 注意：写文件是 forge script 的 cheatcode；不会影响链上状态
        string memory obj = "d";
        vm.serializeAddress(obj, "InteractionContract", address(ic));
        vm.serializeAddress(obj, "RewardDistributor", address(rd));
        vm.serializeAddress(obj, "LiquidityManager", address(lm));
        vm.serializeAddress(obj, "UserWalletImpl", address(impl));
        vm.serializeAddress(obj, "UserWalletFactory", address(wf));
        vm.serializeAddress(obj, "AccountManager", address(am));
        vm.serializeAddress(obj, "BondPackages", address(bpkg));
        vm.serializeAddress(obj, "BondCore", address(bc));
        vm.serializeAddress(obj, "OnchainRewardsController", address(oc));
        vm.serializeAddress(obj, "ReferralReward", address(rr));
        vm.serializeAddress(obj, "PerformanceReward", address(pr));
        string memory out = vm.serializeAddress(obj, "BombPool", address(bomb));
        vm.writeJson(out, "./testdata/deploy_full_bond_b2.json");
        console.log("Saved ./testdata/deploy_full_bond_b2.json");
    }
}


