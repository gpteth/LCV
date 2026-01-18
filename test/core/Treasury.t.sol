// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {Treasury} from "../../src/core/Treasury.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

contract TreasuryTest is Test, IERC20Errors {
    Treasury public treasury;
    MockERC20 public token;

    address public owner;
    address public user;
    address public receiver;

    function setUp() public {
        owner = makeAddr("owner");
        user = makeAddr("user");
        receiver = makeAddr("receiver");

        treasury = new Treasury();
        treasury.initialize(owner);
        token = new MockERC20("Mock Token", "MOCK");
    }

    // TC-TRS-001: 部署成功 & owner 设置正确
    function test_deploy_owner() public view {
        assertEq(treasury.owner(), owner);
    }

    function test_deploy_zero_owner_reverts() public {
        vm.expectRevert(bytes("Treasury: zero address"));
        Treasury t = new Treasury();
        t.initialize(address(0));
    }

    // TC-TRS-003: 接收原生币
    function test_receive_native_increases_balance_and_emits() public {
        vm.deal(user, 2 ether);
        vm.prank(user);
        vm.expectEmit(true, false, false, true);
        emit Treasury.NativeReceived(user, 1 ether);
        (bool ok,) = address(treasury).call{value: 1 ether}("");
        assertTrue(ok);

        assertEq(address(treasury).balance, 1 ether);
    }

    // TC-TRS-004/005/006/007/008: 提取原生币
    function test_withdraw_native_owner_ok() public {
        vm.deal(address(treasury), 10 ether);

        uint256 receiverBefore = receiver.balance;
        vm.prank(owner);
        vm.expectEmit(true, false, false, true);
        emit Treasury.NativeWithdrawn(payable(receiver), 5 ether);
        treasury.withdrawNative(payable(receiver), 5 ether);

        assertEq(address(treasury).balance, 5 ether);
        assertEq(receiver.balance, receiverBefore + 5 ether);
    }

    function test_withdraw_native_not_owner_reverts() public {
        vm.deal(address(treasury), 1 ether);
        vm.prank(user);
        vm.expectRevert(bytes("Treasury: not owner"));
        treasury.withdrawNative(payable(receiver), 1 ether);
    }

    function test_withdraw_native_insufficient_balance_reverts() public {
        vm.deal(address(treasury), 1 ether);
        vm.prank(owner);
        vm.expectRevert(bytes("Treasury: insufficient balance"));
        treasury.withdrawNative(payable(receiver), 2 ether);
    }

    function test_withdraw_native_zero_to_reverts() public {
        vm.deal(address(treasury), 1 ether);
        vm.prank(owner);
        vm.expectRevert(bytes("Treasury: zero to"));
        treasury.withdrawNative(payable(address(0)), 1 ether);
    }

    function test_withdraw_all_native_owner_ok() public {
        vm.deal(address(treasury), 3 ether);
        uint256 receiverBefore = receiver.balance;

        vm.prank(owner);
        treasury.withdrawAllNative(payable(receiver));

        assertEq(address(treasury).balance, 0);
        assertEq(receiver.balance, receiverBefore + 3 ether);
    }

    function test_withdraw_all_native_zero_balance_reverts() public {
        vm.prank(owner);
        vm.expectRevert(bytes("Treasury: zero balance"));
        treasury.withdrawAllNative(payable(receiver));
    }

    // ERC20 存取：depositToken / withdrawToken / batchWithdrawTokens
    function test_deposit_token_transfers_from_user_and_emits() public {
        token.mint(user, 1000e18);

        vm.startPrank(user);
        token.approve(address(treasury), 1000e18);
        vm.expectEmit(true, true, false, true);
        emit Treasury.TokenReceived(address(token), user, 1000e18);
        treasury.depositToken(address(token), 1000e18);
        vm.stopPrank();

        assertEq(token.balanceOf(user), 0);
        assertEq(token.balanceOf(address(treasury)), 1000e18);
        assertEq(treasury.tokenBalance(address(token)), 1000e18);
    }

    function test_deposit_token_without_allowance_reverts() public {
        token.mint(user, 1e18);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(ERC20InsufficientAllowance.selector, address(treasury), 0, 1e18));
        treasury.depositToken(address(token), 1e18);
    }

    function test_withdraw_token_owner_ok() public {
        token.mint(address(treasury), 500e18);

        vm.prank(owner);
        vm.expectEmit(true, true, false, true);
        emit Treasury.TokenWithdrawn(address(token), receiver, 200e18);
        treasury.withdrawToken(address(token), receiver, 200e18);

        assertEq(token.balanceOf(receiver), 200e18);
        assertEq(token.balanceOf(address(treasury)), 300e18);
    }

    function test_withdraw_token_not_owner_reverts() public {
        token.mint(address(treasury), 1e18);
        vm.prank(user);
        vm.expectRevert(bytes("Treasury: not owner"));
        treasury.withdrawToken(address(token), receiver, 1e18);
    }

    function test_batch_withdraw_tokens_length_mismatch_reverts() public {
        address[] memory tokens = new address[](2);
        tokens[0] = address(token);
        tokens[1] = address(token);
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 1;

        vm.prank(owner);
        vm.expectRevert(bytes("Treasury: length mismatch"));
        treasury.batchWithdrawTokens(tokens, receiver, amounts);
    }

    // 所有权管理
    function test_transfer_ownership() public {
        address newOwner = makeAddr("newOwner");
        vm.prank(owner);
        treasury.transferOwnership(newOwner);
        assertEq(treasury.owner(), newOwner);
    }
}


