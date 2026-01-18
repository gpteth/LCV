// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";
import {MockPancakeV2Router} from "../mocks/MockPancakeV2Router.sol";
import {MockPancakeV2PairLP} from "../mocks/MockPancakeV2PairLP.sol";

contract LiquidityManagerTest is Test {
    address owner = makeAddr("owner");
    address treasury = makeAddr("treasury");
    address interaction = makeAddr("interaction");

    MockERC20 lcv;
    MockERC20 eph;
    MockPancakeV2PairLP pair;
    LiquidityManager lm;
    MockPancakeV2Router router;

    function setUp() public {
        lcv = new MockERC20("LCV", "LCV");
        eph = new MockERC20("EPH", "EPH");
        pair = new MockPancakeV2PairLP(address(eph), address(lcv)); // token0=EPH token1=LCV
        router = new MockPancakeV2Router(address(pair));
        lm = new LiquidityManager();
        lm.initialize(owner, address(lcv), address(eph), treasury, interaction, address(router), address(pair));
    }

    function test_withdraw_only_interaction() public {
        vm.expectRevert("LM: not interaction");
        lm.withdrawLCVForRewards(1e18);
    }

    function test_withdraw_provides_min_of_balance_and_sends_eph_to_treasury() public {
        // 预存一些 LCV 和 EPH 在 LiquidityManager
        lcv.mint(address(lm), 10e18);
        eph.mint(address(lm), 3e18);

        vm.prank(interaction);
        (uint256 provided, uint256 ephToTreasury) = lm.withdrawLCVForRewards(7e18);

        assertEq(provided, 7e18);
        assertEq(lcv.balanceOf(interaction), 7e18);

        assertEq(ephToTreasury, 3e18);
        assertEq(eph.balanceOf(treasury), 3e18);
    }

    function test_withdraw_when_insufficient_lcv_triggers_removeLiquidity_and_sends_eph_to_treasury() public {
        // LM 自己只有 1 LCV，不够
        lcv.mint(address(lm), 1e18);

        // 给 pair 注入储备，并给 LM 一些 LP token（代表“可以撤LP”）
        eph.mint(address(pair), 50e18);
        lcv.mint(address(pair), 200e18);
        pair.sync();
        pair.mintLP(address(lm), 100e18); // total LP supply = 100

        // 需要 10 LCV，应触发 removeLiquidity，把 router 的 LCV/EPH 取回到 LM
        vm.prank(interaction);
        (uint256 provided, uint256 ephToTreasury) = lm.withdrawLCVForRewards(10e18);

        assertEq(provided, 10e18);
        assertEq(lcv.balanceOf(interaction), 10e18);

        // 撤LP拿到的 EPH 应全部进入 treasury
        assertGt(ephToTreasury, 0);
        assertEq(eph.balanceOf(treasury), ephToTreasury);
        // LM 的 LP token 应减少（说明确实撤了 LP，而不是凭空给币）
        assertLt(pair.balanceOf(address(lm)), 100e18);
    }

    function test_withdraw_when_insufficient_lcv_provides_all_available() public {
        lcv.mint(address(lm), 2e18);

        vm.prank(interaction);
        (uint256 provided, uint256 ephToTreasury) = lm.withdrawLCVForRewards(10e18);

        assertEq(provided, 2e18);
        assertEq(ephToTreasury, 0);
        assertEq(lcv.balanceOf(interaction), 2e18);
    }

    function test_setters_only_owner() public {
        vm.prank(makeAddr("notOwner"));
        vm.expectRevert();
        lm.setTreasury(makeAddr("t2"));

        vm.prank(owner);
        lm.setTreasury(makeAddr("t2"));
        assertEq(lm.treasury(), makeAddr("t2"));

        vm.prank(owner);
        lm.setInteractionContract(makeAddr("ic2"));
        assertEq(lm.interactionContract(), makeAddr("ic2"));
    }
}


