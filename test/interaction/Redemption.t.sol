// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {MockV2PairSwap} from "../mocks/MockV2PairSwap.sol";
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";

contract RedemptionTest is Test {
    address owner = makeAddr("owner");
    address ephMgmt = makeAddr("ephMgmt");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address initialInteraction = makeAddr("initialInteraction");
    address treasury = makeAddr("treasury");
    address rewardReceiver = makeAddr("rewardReceiver");

    EphyraToken eph;
    LCVToken lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    MockV2PairSwap pair;
    RewardDistributor rd;
    UserWalletFactory factory;
    address user1 = makeAddr("user1");
    address wallet1;

    function setUp() public {
        // deploy tokens
        eph = new EphyraToken("Ephyra Token", "EPH");
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        vm.prank(owner);
        lcv.setInteractionContract(initialInteraction);
        vm.prank(liquidityReceiver);
        lcv.transfer(initialInteraction, 1_000_000e18);

        // deploy oracle (mock)
        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18); // 1U per EPH
        oracle.setLCVPriceUSDT(1e18); // 1U per LCV  => requiredLCV = amountU

        // deploy IC
        ic = new InteractionContract();
        ic.initialize(owner, address(eph), address(lcv), address(oracle), treasury, rewardReceiver);

        // deploy RewardDistributor and set as IC.rewardReceiver
        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd.setLPReceiver(makeAddr("lpReceiver"));
        vm.prank(owner);
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));
        vm.prank(owner);
        ic.setRewardReceiver(address(rd));

        // deploy UserWalletFactory + create wallet for user1
        factory = new UserWalletFactory();
        factory.initialize(owner, address(new UserWallet()), address(eph), address(lcv), address(ic));
        vm.prank(owner);
        wallet1 = factory.createWallet(user1);

        // deploy pair (token0=EPH, token1=LCV)
        pair = new MockV2PairSwap(address(eph), address(lcv));

        // config LCV token
        vm.startPrank(owner);
        lcv.setPair(address(pair));
        lcv.setTaxReceivers(makeAddr("bigNode"), makeAddr("smallNode"));
        lcv.setTaxExempt(address(ic), true); // IC must be taxExempt for manual tax control
        // LP 初始化地址需要免税，否则给 pair 加初始流动性会被当作“卖出”扣 23%
        lcv.setTaxExempt(liquidityReceiver, true);
        vm.stopPrank();

        // seed liquidity to pair and sync reserves
        // 10_000 EPH / 10_000 LCV
        vm.prank(ephMgmt);
        eph.transfer(address(pair), 10_000e18);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(pair), 10_000e18);
        pair.sync();
    }

    function test_redemption_no_cap_uses_small_reserve_topup_if_needed() public {
        uint256 day = 1;
        uint256 amountU = 100e18; // need 100 LCV, need 100 EPH

        // record daily U
        vm.prank(owner);
        ic.recordDailyReinvestU(day, amountU);

        // fund IC with EPH for buying
        vm.prank(ephMgmt);
        eph.transfer(address(ic), 100e18);

        // pre-store 2 LCV in IC to cover potential shortfall (because swap out < 100)
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), 2e18);

        // move time to day+1
        vm.warp((day + 1) * 1 days);

        ic.triggerDailyRedemption(day);

        // 奖励应进入 RewardDistributor，并完成 notify（由 InteractionContract 自动调用）
        assertEq(rd.dayPriceU(day), 1e18, "RD should record day priceU");
        assertEq(rd.dayAvailable(day), 100e18, "RD should have day available");

        // 先 finalize，按比例拆分到各 bucket（团队 bucket 在这个用例里会占大头）
        vm.prank(owner);
        rd.finalizeDay(day);

        // 由 owner 直接分发到 user1 的 UserWallet，并让钱包记录 DAPP 来源
        address[] memory wallets = new address[](1);
        wallets[0] = wallet1;
        uint256[] memory amts = new uint256[](1);
        // 为了简单：这里分发“团队奖励”bucket 的全部（finalize 后 team 会吃尾差）
        uint256 teamAvail = rd.kindAvailable(day, RewardDistributor.RewardKind.Team);
        amts[0] = teamAvail;
        vm.prank(owner);
        rd.batchDistribute(day, RewardDistributor.RewardKind.Team, wallets, amts);

        assertEq(lcv.balanceOf(wallet1), teamAvail, "wallet should receive LCV");
        assertEq(UserWallet(payable(wallet1)).dappSourceLCVBalance(), teamAvail, "wallet should record dapp balance");
        assertEq(eph.balanceOf(treasury), 0, "no cap => no extra EPH to treasury");
        assertTrue(ic.redeemed(day), "day should be marked redeemed");
    }

    function test_redemption_cap_sends_excess_eph_and_lp_fallback_provides_lcv() public {
        uint256 day = 2;
        uint256 amountU = 1000e18; // requiredLCV=1000, ephNeeded=1000

        vm.prank(owner);
        ic.recordDailyReinvestU(day, amountU);

        // fund IC with enough EPH
        vm.prank(ephMgmt);
        eph.transfer(address(ic), 1000e18);

        // pre-store 50 LCV only (not enough)
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), 50e18);

        // setup real liquidity manager with enough LCV to fill the rest
        // Router/Pair 在此测试里不需要（我们只验证“LM 可以提供 LCV + EPH 进国库”的兜底路径）
        LiquidityManager lm = new LiquidityManager();
        lm.initialize(owner, address(lcv), address(eph), treasury, address(ic), address(0), address(0));
        vm.prank(owner);
        ic.setLiquidityManager(address(lm));

        // give lm some LCV for fallback and some EPH for treasury simulation
        vm.prank(liquidityReceiver);
        lcv.transfer(address(lm), 2000e18);
        vm.prank(ephMgmt);
        eph.transfer(address(lm), 10e18);

        vm.warp((day + 1) * 1 days);
        ic.triggerDailyRedemption(day);

        assertEq(rd.dayAvailable(day), 1000e18, "RD should have day available after redemption");
        vm.prank(owner);
        rd.finalizeDay(day);

        // cap triggered => treasury should receive some EPH (>0)
        assertGt(eph.balanceOf(treasury), 0, "treasury should get capped EPH + LP EPH");
        assertTrue(ic.redeemed(day));
    }
}


