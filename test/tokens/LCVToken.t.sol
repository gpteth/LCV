// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

/**
 * @notice Milestone 1: LCVToken 单元测试（对齐 docs/tests/cases/Milestone1_LCVToken_TestCases.md）
 * @dev 说明（重要）：
 * - 本项目用 “from == pair” 识别买入，“to == pair” 识别卖出
 * - 测试中用一个 EOA 地址充当 pair，便于 prank/签名
 */
contract LCVTokenTest is Test {
    // 参与者（EOA）
    address public owner;
    address public liquidityReceiver;
    address public interactionContract;
    address public pair;
    address public bigNode;
    address public smallNode;
    address public user;
    address public buyer;
    address public seller;

    LCVToken public lcv;

    // 便捷常量（人类可读）
    uint256 internal constant ONE = 1e18;

    // Ownable v5 自定义错误（用于 expectRevert 更精确）
    error OwnableUnauthorizedAccount(address account);

    function setUp() public {
        owner = makeAddr("owner");
        liquidityReceiver = makeAddr("liquidityReceiver");
        interactionContract = makeAddr("interactionContract");
        pair = makeAddr("pair");
        bigNode = makeAddr("bigNode");
        smallNode = makeAddr("smallNode");
        user = makeAddr("user");
        buyer = makeAddr("buyer");
        seller = makeAddr("seller");

        // 用 owner 部署，使 owner() == owner，便于测试 onlyOwner
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        // 设置 interactionContract（并加入免税白名单）
        vm.prank(owner);
        lcv.setInteractionContract(interactionContract);
        // 把 100万 LCV 转给 interactionContract（模拟旧部署的“初始分配”）
        vm.prank(liquidityReceiver);
        lcv.transfer(interactionContract, 1_000_000 * ONE);
    }

    // ----------------------------
    // 2. 部署与初始化（P0）
    // ----------------------------

    function test_deploy_initial_supply_and_defaults() public view {
        // 初始供应量
        assertEq(lcv.totalSupply(), 21_000_000 * ONE, "totalSupply mismatch");
        assertEq(lcv.balanceOf(liquidityReceiver), 20_000_000 * ONE, "liquidityReceiver allocation mismatch");
        assertEq(lcv.balanceOf(interactionContract), 1_000_000 * ONE, "interaction allocation mismatch");

        // 默认开关
        assertEq(lcv.buyEnabled(), false, "buyEnabled should default false");
        assertEq(lcv.sellEnabled(), true, "sellEnabled should default true");
        assertEq(lcv.pair(), address(0), "pair should default 0");

        // 默认免税
        assertEq(lcv.taxExempt(owner), true, "owner should be taxExempt");
        assertEq(lcv.taxExempt(interactionContract), true, "interactionContract should be taxExempt");
    }

    function test_metadata() public view {
        assertEq(lcv.name(), "LCV Token");
        assertEq(lcv.symbol(), "LCV");
        assertEq(lcv.decimals(), 18);
    }

    // ----------------------------
    // 3. 管理员函数（onlyOwner）
    // ----------------------------

    function test_setPair_only_once() public {
        vm.prank(owner);
        lcv.setPair(pair);
        assertEq(lcv.pair(), pair);

        vm.prank(owner);
        vm.expectRevert(bytes("LCV: pair already set"));
        lcv.setPair(makeAddr("pair2"));
    }

    function test_setPair_zero_reverts() public {
        vm.prank(owner);
        vm.expectRevert(bytes("LCV: zero address"));
        lcv.setPair(address(0));
    }

    function test_setTaxReceivers_sets_and_auto_taxExempt() public {
        vm.prank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);

        assertEq(lcv.bigNodeTaxReceiver(), bigNode);
        assertEq(lcv.smallNodeTaxReceiver(), smallNode);
        assertEq(lcv.taxExempt(bigNode), true, "bigNode should be taxExempt");
        assertEq(lcv.taxExempt(smallNode), true, "smallNode should be taxExempt");
    }

    function test_setTaxReceivers_zero_reverts() public {
        vm.prank(owner);
        vm.expectRevert(bytes("LCV: zero address"));
        lcv.setTaxReceivers(address(0), smallNode);

        vm.prank(owner);
        vm.expectRevert(bytes("LCV: zero address"));
        lcv.setTaxReceivers(bigNode, address(0));
    }

    function test_onlyOwner_guards_admin_functions() public {
        address notOwner = makeAddr("notOwner");

        vm.prank(notOwner);
        vm.expectRevert(abi.encodeWithSelector(OwnableUnauthorizedAccount.selector, notOwner));
        lcv.setBuyEnabled(true);

        vm.prank(notOwner);
        vm.expectRevert(abi.encodeWithSelector(OwnableUnauthorizedAccount.selector, notOwner));
        lcv.setSellEnabled(false);

        vm.prank(notOwner);
        vm.expectRevert(abi.encodeWithSelector(OwnableUnauthorizedAccount.selector, notOwner));
        lcv.setTaxExempt(user, true);
    }

    // ----------------------------
    // 4. 普通转账（非与 pair 交易）不收税（P0）
    // ----------------------------

    function test_normal_transfer_no_tax() public {
        // pair 尚未设置，因此任何地址间转账都属于“普通转账”
        uint256 amount = 1_000 * ONE;

        vm.prank(liquidityReceiver);
        lcv.transfer(user, amount);

        vm.prank(user);
        lcv.transfer(buyer, amount);

        assertEq(lcv.balanceOf(buyer), amount, "buyer should receive full amount");
        assertEq(lcv.balanceOf(address(lcv.BURN_ADDRESS())), 0, "burn should remain 0");
    }

    // ----------------------------
    // 5. taxExempt = 买卖/转账都免税（且绕过 buyEnabled）
    // ----------------------------

    function test_taxExempt_set_and_unset() public {
        vm.prank(owner);
        lcv.setTaxExempt(user, true);
        assertEq(lcv.taxExempt(user), true, "taxExempt should be true");

        vm.prank(owner);
        lcv.setTaxExempt(user, false);
        assertEq(lcv.taxExempt(user), false, "taxExempt should be false");
    }

    // ----------------------------
    // 6. 买入税（from == pair）
    // ----------------------------

    function test_buy_taxExempt_allowed_even_buyDisabled_and_no_tax() public {
        // 先给 pair 准备余额：必须在 setPair 之前转入，否则会被当成“卖出”扣税
        uint256 amount = 1_000 * ONE;
        vm.prank(liquidityReceiver);
        lcv.transfer(pair, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        lcv.setTaxExempt(buyer, true);
        vm.stopPrank();

        // buyEnabled 默认 false，但 taxExempt 直接放行（并免税）
        vm.prank(pair);
        lcv.transfer(buyer, amount);

        assertEq(lcv.balanceOf(buyer), amount, "taxExempt buyer should receive full amount");
        assertEq(lcv.balanceOf(bigNode), 0, "bigNode should receive 0 tax");
        assertEq(lcv.balanceOf(smallNode), 0, "smallNode should receive 0 tax");
    }

    function test_buy_nonWhitelist_reverts_when_buyDisabled() public {
        uint256 amount = 100 * ONE;
        vm.prank(liquidityReceiver);
        lcv.transfer(pair, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        // buyEnabled 仍是默认 false
        vm.stopPrank();

        vm.prank(pair);
        vm.expectRevert(bytes("LCV: buy not enabled"));
        lcv.transfer(buyer, amount);
    }

    function test_buy_nonWhitelist_tax_3_percent_split() public {
        uint256 amount = 1_000 * ONE;

        // 给 pair 余额（在 setPair 前转入）
        vm.prank(liquidityReceiver);
        lcv.transfer(pair, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        lcv.setBuyEnabled(true);
        vm.stopPrank();

        vm.prank(pair);
        lcv.transfer(buyer, amount);

        // 3% = 30，big=15，small=15，net=970
        assertEq(lcv.balanceOf(buyer), 970 * ONE, "buyer net mismatch");
        assertEq(lcv.balanceOf(bigNode), 15 * ONE, "bigNode tax mismatch");
        assertEq(lcv.balanceOf(smallNode), 15 * ONE, "smallNode tax mismatch");
    }

    function test_buy_rounding_tail_goes_to_smallNode_in_wei_unit() public {
        // 用极小单位测试整数舍入：amount=101 wei → tax=3 wei → big=1, small=2, net=98
        uint256 amount = 101;

        vm.prank(liquidityReceiver);
        lcv.transfer(pair, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        lcv.setBuyEnabled(true);
        vm.stopPrank();

        vm.prank(pair);
        lcv.transfer(buyer, amount);

        assertEq(lcv.balanceOf(buyer), 98, "buyer net mismatch");
        assertEq(lcv.balanceOf(bigNode), 1, "bigNode rounding mismatch");
        assertEq(lcv.balanceOf(smallNode), 2, "smallNode rounding mismatch");
    }

    // ----------------------------
    // 7. 卖出税（to == pair）
    // ----------------------------

    function test_sell_tax_3_percent_distribution() public {
        uint256 amount = 1_000 * ONE;

        // 给 seller 余额（在 setPair 前转入，避免被当成卖出扣税）
        vm.prank(liquidityReceiver);
        lcv.transfer(seller, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        // sellEnabled 默认 true
        vm.stopPrank();

        vm.prank(seller);
        lcv.transfer(pair, amount);

        // 卖出：big 1.5% = 15，small 1.5% = 15，net = 970（不再有 20% burn）
        assertEq(lcv.balanceOf(bigNode), 15 * ONE, "bigNode sell tax mismatch");
        assertEq(lcv.balanceOf(smallNode), 15 * ONE, "smallNode sell tax mismatch");
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 0, "burn should remain 0 for base sell tax");
        assertEq(lcv.balanceOf(pair), 970 * ONE, "pair net mismatch");
    }

    function test_sell_disabled_reverts() public {
        uint256 amount = 100 * ONE;
        vm.prank(liquidityReceiver);
        lcv.transfer(seller, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        lcv.setSellEnabled(false);
        vm.stopPrank();

        vm.prank(seller);
        vm.expectRevert(bytes("LCV: sell not enabled"));
        lcv.transfer(pair, amount);
    }

    function test_sell_taxExempt_is_tax_free() public {
        uint256 amount = 1_000 * ONE;
        vm.prank(liquidityReceiver);
        lcv.transfer(seller, amount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        lcv.setTaxExempt(seller, true); // 免税
        vm.stopPrank();

        vm.prank(seller);
        lcv.transfer(pair, amount);

        assertEq(lcv.balanceOf(pair), amount, "pair should receive full amount from taxExempt seller");
        assertEq(lcv.balanceOf(bigNode), 0, "bigNode should not receive tax");
        assertEq(lcv.balanceOf(smallNode), 0, "smallNode should not receive tax");
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 0, "burn should not increase");
    }

    // ----------------------------
    // 8. interactionContract 免税（买卖都免税）
    // ----------------------------

    function test_interactionContract_tax_free_on_buy_and_sell() public {
        // 先给 pair 余额（买入模拟）
        uint256 buyAmount = 1_000 * ONE;
        vm.prank(liquidityReceiver);
        lcv.transfer(pair, buyAmount);

        vm.startPrank(owner);
        lcv.setTaxReceivers(bigNode, smallNode);
        lcv.setPair(pair);
        // buyEnabled 保持 false
        vm.stopPrank();

        // 买入到 interactionContract：to 是 taxExempt -> 应该放行且无税
        vm.prank(pair);
        lcv.transfer(interactionContract, buyAmount);
        assertEq(lcv.balanceOf(interactionContract), 1_000_000 * ONE + buyAmount, "interaction buy should be tax-free");

        // 卖出从 interactionContract：from 是 taxExempt -> 无税
        uint256 sellAmount = 500 * ONE;
        vm.prank(interactionContract);
        lcv.transfer(pair, sellAmount);

        // pair 这时的余额：先转出 1000 到 interaction，又收回 500
        // 初始 pair=1000，转出后=0，再收回 500 => 500
        assertEq(lcv.balanceOf(pair), 500 * ONE, "interaction sell should be tax-free");
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 0, "burn should not increase");
    }
}


