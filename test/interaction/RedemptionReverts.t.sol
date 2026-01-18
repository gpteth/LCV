// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {MockV2PairSwap} from "../mocks/MockV2PairSwap.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

contract RedemptionRevertsTest is Test {
    address owner = makeAddr("owner");
    address ephMgmt = makeAddr("ephMgmt");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address initialInteraction = makeAddr("initialInteraction");
    address treasury = makeAddr("treasury");

    EphyraToken eph;
    LCVToken lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    MockV2PairSwap pair;
    RewardDistributor rd;
    address sink;
    address sink2;

    function setUp() public {
        eph = new EphyraToken("Ephyra Token", "EPH");
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        vm.prank(owner);
        lcv.setInteractionContract(initialInteraction);
        vm.prank(liquidityReceiver);
        lcv.transfer(initialInteraction, 1_000_000e18);

        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);

        ic = new InteractionContract();
        ic.initialize(owner, address(eph), address(lcv), address(oracle), treasury, makeAddr("tempReceiver"));

        // reward receiver
        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd.setLPReceiver(makeAddr("lpReceiver"));
        vm.prank(owner);
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));
        vm.prank(owner);
        ic.setRewardReceiver(address(rd));

        // pair
        pair = new MockV2PairSwap(address(eph), address(lcv));
        vm.startPrank(owner);
        lcv.setPair(address(pair));
        lcv.setTaxReceivers(makeAddr("bigNode"), makeAddr("smallNode"));
        lcv.setTaxExempt(address(ic), true);
        lcv.setTaxExempt(liquidityReceiver, true);
        vm.stopPrank();

        // seed liquidity 10k/10k
        vm.prank(ephMgmt);
        eph.transfer(address(pair), 10_000e18);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(pair), 10_000e18);
        pair.sync();

        // 预先生成 sink 地址（避免在 vm.prank 之后调用 makeAddr 消耗 prank）
        sink = makeAddr("sink");
        sink2 = makeAddr("sink2");
    }

    function test_redeem_no_reinvestU_reverts() public {
        uint256 day = 10;
        vm.warp((day + 1) * 1 days);
        vm.expectRevert(bytes("IC: no reinvest U"));
        ic.triggerDailyRedemption(day);
    }

    function test_redeem_too_early_reverts() public {
        uint256 day = 11;
        vm.prank(owner);
        ic.recordDailyReinvestU(day, 1e18);
        vm.warp(day * 1 days); // 还没到 day+1
        vm.expectRevert(bytes("IC: too early"));
        ic.triggerDailyRedemption(day);
    }

    function test_redeem_twice_reverts() public {
        uint256 day = 12;
        vm.prank(owner);
        ic.recordDailyReinvestU(day, 10e18);
        vm.prank(ephMgmt);
        eph.transfer(address(ic), 10e18);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), 1e18);
        vm.warp((day + 1) * 1 days);

        ic.triggerDailyRedemption(day);
        vm.expectRevert(bytes("IC: already redeemed"));
        ic.triggerDailyRedemption(day);
    }

    function test_redeem_zero_lcv_price_reverts() public {
        uint256 day = 13;
        vm.prank(owner);
        ic.recordDailyReinvestU(day, 10e18);
        oracle.setLCVPriceUSDT(0);
        vm.warp((day + 1) * 1 days);
        vm.expectRevert(bytes("IC: zero LCV price"));
        ic.triggerDailyRedemption(day);
    }

    function test_redeem_insufficient_eph_reverts() public {
        uint256 day = 14;
        vm.prank(owner);
        ic.recordDailyReinvestU(day, 100e18);
        // 不给 ic 转 EPH
        vm.warp((day + 1) * 1 days);
        vm.expectRevert(bytes("IC: insufficient EPH"));
        ic.triggerDailyRedemption(day);
    }

    function test_redeem_pair_no_liquidity_reverts() public {
        uint256 day = 15;
        vm.prank(owner);
        ic.recordDailyReinvestU(day, 1e18);
        vm.prank(ephMgmt);
        eph.transfer(address(ic), 1e18);

        // 关键：pair -> sink2 这笔 LCV 转账会被 LCVToken 识别成“买入”(from==pair)。
        // 默认 buyEnabled=false 会 revert，所以这里把 sink2 临时设为 taxExempt 以绕过 buyEnabled 检查。
        vm.prank(owner);
        lcv.setTaxExempt(sink2, true);

        // 清空 pair 余额并 sync，制造 no liquidity
        vm.startPrank(address(pair));
        eph.transfer(sink, eph.balanceOf(address(pair)));
        lcv.transfer(sink2, lcv.balanceOf(address(pair)));
        vm.stopPrank();
        pair.sync();

        vm.warp((day + 1) * 1 days);
        vm.expectRevert(bytes("IC: no liquidity"));
        ic.triggerDailyRedemption(day);
    }
}


