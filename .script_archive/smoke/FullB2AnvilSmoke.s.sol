// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {MockERC20} from "../../test/mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";
import {MockPancakeV2PairFull} from "../../test/mocks/MockPancakeV2PairFull.sol";
import {MockPancakeV2Router} from "../../test/mocks/MockPancakeV2Router.sol";

import {MockLCVTokenForIC} from "../../src/mocks/MockLCVTokenForIC.sol";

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

/**
 * @notice Anvil 本地 Mock 一键演示：
 * createBond -> (warp) -> reinvest -> (warp T+1) -> triggerDailyRedemption
 * -> RewardDistributor.finalizeDay -> 模块 compute -> claim
 *
 * 用法：
 * 1) 终端A：anvil
 * 2) 终端B：
 *    FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/smoke/FullB2AnvilSmoke.s.sol:FullB2AnvilSmoke \
 *      --rpc-url http://127.0.0.1:8545 --broadcast -vv
 */
contract FullB2AnvilSmoke is Script {
    struct Ctx {
        address owner;
        address treasury;
        address alice;
        address bob;
        uint256 day0;

        // mocks
        MockERC20 eph;
        MockLCVTokenForIC lcv;
        MockOracleLCVUSDT oracle;
        MockPancakeV2PairFull pair;
        MockPancakeV2Router router;

        // core
        InteractionContract ic;
        RewardDistributor rd;
        LiquidityManager lm;

        // account
        UserWallet impl;
        UserWalletFactory wf;
        AccountManager am;

        // bond
        BondPackages bpkg;
        BondCore bc;

        // b2 rewards
        OnchainRewardsController oc;
        ReferralReward rr;
        PerformanceReward pr;
        BombPool bomb;

        // user wallets
        address wAlice;
        address wBob;
    }

    uint256 private _lastTs;

    /// @notice 同时推进“本地模拟时间”和“Anvil 节点下一块时间戳”
    /// @dev 不从 RPC 读取 latest（避免 JSON 解析差异），而是保证“本脚本内设置的时间戳”单调递增。
    ///      注意：如果你的 Anvil 不是新启动的（链上时间很大），仍可能出现“回拨时间”错误；
    ///      最稳做法是重启 Anvil，并用 `anvil --timestamp 0`。
    function _setNextTimestamp(uint256 ts) internal {
        if (ts <= _lastTs) ts = _lastTs + 1;
        _lastTs = ts;
        vm.warp(ts);
        vm.rpc("evm_setNextBlockTimestamp", string.concat("[", vm.toString(ts), "]"));
        // 关键：先挖出“带新时间戳”的区块，让后续 eth_estimateGas 使用最新 timestamp，不会误判为“太早”
        vm.rpc("evm_mine", "[]");
    }

    function run() external {
        // 默认使用 Anvil 内置私钥，避免你本地没 export PRIVATE_KEY 就跑不起来
        // 同时也支持你 export 覆盖：
        // - PRIVATE_KEY（owner）
        // - ALICE_PRIVATE_KEY
        // - BOB_PRIVATE_KEY
        uint256 ownerPk = vm.envOr(
            "PRIVATE_KEY",
            uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80)
        );
        uint256 alicePk = vm.envOr(
            "ALICE_PRIVATE_KEY",
            uint256(0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d)
        );
        uint256 bobPk = vm.envOr(
            "BOB_PRIVATE_KEY",
            uint256(0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a)
        );
        Ctx memory c;
        c.owner = vm.addr(ownerPk);
        c.treasury = c.owner;

        // 两个用户：bob 有推荐人 alice（用于演示 referral/team）
        c.alice = vm.addr(alicePk);
        c.bob = vm.addr(bobPk);

        // 1) owner 部署全套（广播）
        vm.startBroadcast(ownerPk);

        console.log("=== FullB2AnvilSmoke (B2 on-chain rewards) ===");
        console.log("owner:", c.owner);
        console.log("treasury:", c.treasury);
        console.log("alice:", c.alice);
        console.log("bob:", c.bob);

        c = _deployMocks(c);

        c = _deployCoreAndB2(c);

        vm.stopBroadcast();

        // 2) alice 注册（广播）
        vm.startBroadcast(alicePk);
        c.am.register(address(0));
        vm.stopBroadcast();

        // 3) bob 注册（广播）
        vm.startBroadcast(bobPk);
        c.am.register(c.alice); // bob 的推荐人是 alice
        vm.stopBroadcast();

        c.wAlice = c.am.getWallet(c.alice);
        c.wBob = c.am.getWallet(c.bob);
        console.log("alice wallet:", c.wAlice);
        console.log("bob wallet:", c.wBob);

        // 4) owner 给 bob 铸 EPH（广播）
        vm.startBroadcast(ownerPk);
        c.eph.mint(c.bob, 10_000e18);
        // 业绩奖励的等级加成口径：V0 要求 “自己 activeTotalU > 0”
        // 为了在 smoke 里演示 PR 能正常 compute/claim，这里也给 alice 铸一点 EPH，让她创建一个最小订单（V0）。
        c.eph.mint(c.alice, 1_000e18);
        vm.stopBroadcast();

        // 5) bob approve + createBond + reinvest（广播）
        vm.startBroadcast(bobPk);
        c.eph.approve(address(c.bc), type(uint256).max);

        // 设置时间：day0 早上
        c.day0 = 10;
        uint256 startTs = c.day0 * 1 days + 9 hours;
        _setNextTimestamp(startTs);

        // 先让 alice 创建一个最小订单（确保 activeTotalU[alice] > 0，从而 PR 的 bonusBps 不为 0）
        vm.stopBroadcast();
        vm.startBroadcast(alicePk);
        c.eph.approve(address(c.bc), type(uint256).max);
        _setNextTimestamp(startTs);
        c.bc.createBond(0, 300e18, false);
        vm.stopBroadcast();

        // 回到 bob：创建订单（bob 的推荐人是 alice，会给 alice 增加 teamPerformanceU）
        vm.startBroadcast(bobPk);
        _setNextTimestamp(startTs + 2); // 给 bob 一个稍后的时间戳（避免与 alice 同块时间戳纠缠）

        // createBond：pkg1(30天), 300U, useInternal=false（会把 EPH 打到 InteractionContract）
        // 记录下单时间点：BondCore 的 canReinvest 是按 startTime 算“整天数”，差几小时就可能少 1 天
        uint256 bondId = c.bc.createBond(1, 300e18, false);
        (,,, uint256 bondStart,,,) = c.bc.bonds(bondId);
        console.log("bondId:", bondId);
        console.log("IC EPH after createBond:", c.eph.balanceOf(address(c.ic)));

        // 跳到“下单时间点 + 10天 + 1小时”后可复投（注意：这里必须同时推进 anvil 链时间）
        uint256 reinvestTs = bondStart + 10 days + 1 hours;
        _setNextTimestamp(reinvestTs);
        uint256 dayReinvest = reinvestTs / 1 days;

        c.bc.reinvest(bondId, false);
        vm.stopBroadcast();

        console.log("dayReinvest:", dayReinvest);
        console.log("IC dailyReinvestU:", c.ic.dailyReinvestU(dayReinvest));
        console.log("IC EPH after reinvest:", c.eph.balanceOf(address(c.ic)));

        // ------------------------
        // 6) T+1 redemption -> RD finalize -> modules compute -> claim
        // ------------------------
        // 兑付要求：timestamp >= (day+1)*1days
        _setNextTimestamp((dayReinvest + 1) * 1 days + 1);

        // triggerDailyRedemption（把 requiredLCV 转给 RewardDistributor 并 notify）
        // 6) T+1 兑付 + finalize + compute（owner 广播）
        vm.startBroadcast(ownerPk);
        c.ic.triggerDailyRedemption(dayReinvest);
        console.log("RD dayAvailable after notify:", c.rd.dayAvailable(dayReinvest));
        console.log("RD balance LCV:", c.lcv.balanceOf(address(c.rd)));

        // finalizeDay：拆分并把推荐/业绩/炸弹池份额转到模块 + notifyDay
        c.rd.finalizeDay(dayReinvest);
        console.log("RR available:", c.rr.dayAvailable(dayReinvest));
        console.log("PR available:", c.pr.dayAvailable(dayReinvest));
        uint256 payoutDay = dayReinvest + 1;
        console.log("Bomb payoutDay:", payoutDay);
        console.log("Bomb available (payoutDay):", c.bomb.dayAvailable(payoutDay));

        // compute：为省 gas，这里都一次性算完（maxUsers 给大一点）
        c.rr.computeDay(dayReinvest, 100);
        c.pr.computeWeights(dayReinvest, 100);
        c.pr.distributePending(dayReinvest, 100);
        vm.stopBroadcast();

        // ------------------------
        // 7) BombPool（严格规则）：在 payoutDay 内产生下单记录，并按 14/18/24 结算
        // ------------------------
        // 让 bob 在 payoutDay 下单一笔 1000U（用于“最后10单权重”+“1000U时间片”）
        _setNextTimestamp(payoutDay * 1 days + 10 hours);
        vm.startBroadcast(bobPk);
        c.bc.createBond(1, 1000e18, false);
        vm.stopBroadcast();

        vm.startBroadcast(ownerPk);
        _setNextTimestamp(payoutDay * 1 days + 14 hours);
        c.bomb.settleAt14(payoutDay);
        _setNextTimestamp(payoutDay * 1 days + 18 hours);
        c.bomb.settleAt18(payoutDay);
        _setNextTimestamp(payoutDay * 1 days + 24 hours);
        c.bomb.settleMinute(payoutDay);
        vm.stopBroadcast();

        // claim：alice 领直推(kind=2) + 团队；bob 领炸弹池（payoutDay）
        vm.startBroadcast(alicePk);
        c.rr.claim(dayReinvest, 2, c.wAlice);
        c.pr.claim(dayReinvest, c.wAlice);
        vm.stopBroadcast();

        vm.startBroadcast(bobPk);
        c.bomb.claim(payoutDay, c.wBob);
        vm.stopBroadcast();

        console.log("Alice wallet LCV:", c.lcv.balanceOf(c.wAlice));
        console.log("Bob wallet LCV:", c.lcv.balanceOf(c.wBob));

        console.log("=== DONE ===");
    }

    function _deployMocks(Ctx memory c) internal returns (Ctx memory) {
        // 0) Mocks: EPH / LCV / Oracle / Pair / Router
        c.eph = new MockERC20("EPH", "EPH");
        c.lcv = new MockLCVTokenForIC(c.owner);
        c.oracle = new MockOracleLCVUSDT();

        // 价格口径（简单好算）：
        // - 1 EPH = 1 U
        // - 1 LCV = 1 U
        c.oracle.setEPHPriceUSDT(1e18);
        c.oracle.setLCVPriceUSDT(1e18);

        // Pair：token0=EPH, token1=LCV
        c.pair = new MockPancakeV2PairFull(address(c.eph), address(c.lcv));
        c.router = new MockPancakeV2Router(address(c.pair));

        // 配置 LCV 的 pair/税接收（InteractionContract 会读取）
        c.lcv.setPair(address(c.pair));
        c.lcv.setTaxReceivers(c.owner, c.owner); // 演示用：节点税都给 owner

        // 给 Pair 注入流动性（很大，保证 swap 输出稳定）
        c.eph.mint(address(c.pair), 100_000e18);
        c.lcv.mint(address(c.pair), 100_000e18);
        c.pair.sync();

        return c;
    }

    function _deployCoreAndB2(Ctx memory c) internal returns (Ctx memory) {
        // 1) Core: Interaction / RewardDistributor / LiquidityManager
        c.ic = new InteractionContract();
        c.ic.initialize(c.owner, address(c.eph), address(c.lcv), address(c.oracle), c.treasury, c.owner);
        c.rd = new RewardDistributor();
        c.rd.initialize(c.owner, address(c.lcv), address(c.ic));
        c.rd.setLPReceiver(c.owner);
        c.rd.setDynamicTaxReceiver(c.owner);
        c.ic.setRewardReceiver(address(c.rd));

        c.lm = new LiquidityManager();
        c.lm.initialize(c.owner, address(c.lcv), address(c.eph), c.treasury, address(c.ic), address(c.router), address(c.pair));
        c.ic.setLiquidityManager(address(c.lm));

        // 给 InteractionContract 一点 LCV 备用（防止 swap 输出略小于 requiredLCV 造成不足）
        c.lcv.mint(address(c.ic), 100e18);

        // 2) Account: UserWalletFactory / AccountManager
        c.impl = new UserWallet();
        c.wf = new UserWalletFactory();
        c.wf.initialize(c.owner, address(c.impl), address(c.eph), address(c.lcv), address(c.ic));
        c.wf.transferOwnership(c.owner);
        c.am = new AccountManager();
        c.am.initialize(c.owner, address(c.wf));
        c.am.transferOwnership(c.owner);

        // 3) Bond: Packages / Core
        c.bpkg = new BondPackages();
        c.bpkg.initialize(c.owner);
        c.bc = new BondCore();
        c.bc.initialize(c.owner, address(c.am), address(c.bpkg), address(c.oracle), address(c.eph), address(c.ic));

        // Interaction: 允许 BondCore 兑付 + 记 dailyReinvestU
        c.ic.setBondCore(address(c.bc));
        c.ic.setAuthorizedRecorder(address(c.bc), true);

        // 4) B2: Controller + 3 Modules
        c.oc = new OnchainRewardsController();
        c.oc.initialize(c.owner, address(c.am));
        c.oc.setBondCore(address(c.bc));
        c.bc.setRewardsController(address(c.oc));

        c.rr = new ReferralReward();
        c.rr.initialize(c.owner, address(c.lcv), address(c.rd), address(c.am), address(c.oc));
        c.pr = new PerformanceReward();
        c.pr.initialize(c.owner, address(c.lcv), address(c.rd), address(c.am), address(c.oc), address(c.bc));
        c.bomb = new BombPool();
        c.bomb.initialize(c.owner, address(c.lcv), address(c.rd), address(c.am), address(c.oc));

        c.rd.setReferralReward(address(c.rr));
        c.rd.setPerformanceReward(address(c.pr));
        c.rd.setBombPool(address(c.bomb));

        // BombPool：让 BondCore 可以记录订单（严格爆破规则用）
        c.bc.setBombPool(address(c.bomb));
        c.bomb.setOrderRecorder(address(c.bc), true);

        // 允许模块给 UserWallet 记 DAPP 成本
        c.ic.setRewardRecorder(address(c.rr), true);
        c.ic.setRewardRecorder(address(c.pr), true);
        c.ic.setRewardRecorder(address(c.bomb), true);

        return c;
    }
}


