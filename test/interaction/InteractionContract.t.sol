// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/**
 * @notice Milestone 2（最小版）：
 * - InteractionContract 代理卖出：手动扣 3%（大/小）+ 再扣 25% 盈利税（盈利税按 4/6/10/5 分配）
 * - UserWallet：先其他后 DAPP 的来源拆分、均价、dapp余额为0清0
 */
contract InteractionContractTest is Test {
    address public owner;
    address public user;
    address public liquidityReceiver;
    address public initialInteraction; // LCVToken 构造参数占位

    address public pair;
    address public bigNode;
    address public smallNode;

    LCVToken public lcv;
    EphyraToken public eph;
    MockOracleLCVUSDT public mockOracle;
    InteractionContract public ic;
    UserWallet public wallet;

    function setUp() public {
        owner = makeAddr("owner");
        user = makeAddr("user");
        liquidityReceiver = makeAddr("liquidityReceiver");
        initialInteraction = makeAddr("initialInteraction");

        pair = makeAddr("pair");
        bigNode = makeAddr("bigNode");
        smallNode = makeAddr("smallNode");

        // 1) 部署代币（LCV 升级版：initialize + 后续设置 interactionContract）
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        eph = new EphyraToken("Ephyra Token", "EPH");

        // 2) 部署 mock oracle + interaction contract（注意：这里 oracle 只需兼容 getLCVPriceUSDT / getEPHAmountForU）
        mockOracle = new MockOracleLCVUSDT();
        ic = new InteractionContract();
        ic.initialize(
            owner,
            address(eph),
            address(lcv),
            address(mockOracle),
            makeAddr("treasury"),
            makeAddr("rewardReceiver")
        );

        // 3) 配置 LCVToken：pair + tax receivers + taxExempt(ic)
        vm.startPrank(owner);
        lcv.setInteractionContract(address(ic));
        lcv.setPair(pair);
        lcv.setTaxReceivers(bigNode, smallNode);
        vm.stopPrank();

        // 模拟旧逻辑：把 100万 LCV 分配给 InteractionContract
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), 1_000_000e18);

        // 4) 部署 user wallet（UUPS：使用 ERC1967Proxy 才能 initialize）
        UserWallet impl = new UserWallet();
        bytes memory initData = abi.encodeWithSelector(
            UserWallet.initialize.selector,
            owner,
            user,
            address(eph),
            address(lcv),
            address(ic)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        wallet = UserWallet(address(proxy));
    }

    function _seedWallet(uint256 otherAmt, uint256 dappAmt, uint256 dappPriceU) internal {
        // 给 user 一点 LCV 并 approve，然后 depositOtherLCV（otherAmt=0 时跳过）
        if (otherAmt > 0) {
            vm.prank(liquidityReceiver);
            lcv.transfer(user, otherAmt);

            vm.startPrank(user);
            lcv.approve(address(wallet), otherAmt);
            wallet.depositOtherLCV(otherAmt);
            vm.stopPrank();
        }

        // 给 wallet 再转入 dappAmt，并由 ic 记录为 dapp 来源（真实流程是 ic 发奖+调用记录）
        vm.prank(liquidityReceiver);
        lcv.transfer(address(wallet), dappAmt);

        vm.prank(address(ic));
        wallet.recordDappLCV(dappAmt, dappPriceU);
    }

    function test_avg_cost_formula_matches_example() public {
        // 例子：100U 买 100 ABC；再用 100U 按 1.5U 买 66.666...；均价 1.2
        // 这里我们用同样逻辑：
        // 第一次：amount=100, price=1
        // 第二次：amount=66.666666..., price=1.5
        uint256 a1 = 100e18;
        uint256 p1 = 1e18;
        uint256 a2 = 66_666666666666666666; // 66.666666666666666666
        uint256 p2 = 15e17; // 1.5

        // 让 ic 记录两次 dapp 来源（wallet 里必须有对应 LCV 余额）
        vm.prank(liquidityReceiver);
        lcv.transfer(address(wallet), a1 + a2);

        vm.prank(address(ic));
        wallet.recordDappLCV(a1, p1);
        vm.prank(address(ic));
        wallet.recordDappLCV(a2, p2);

        uint256 avg = wallet.getDappAvgCostU();
        // 预期约等于 1.2e18（允许 1 wei 误差）
        assertApproxEqAbs(avg, 12e17, 1, "avg cost should be ~1.2");
    }

    function test_execute_sell_manual_tax_and_profit_tax_happy_path() public {
        // 场景：卖 100；其他 50；dapp 50；先扣3；其他净47全盈利->25%；
        // dapp：avg=2，现价=4 -> 盈利占比 50% -> profitLCV=25 -> tax=6.25
        uint256 sellAmount = 100e18;
        uint256 otherAmt = 50e18;
        uint256 dappAmt = 50e18;
        uint256 avgCostU = 2e18;
        uint256 currentPriceU = 4e18;

        _seedWallet(otherAmt, dappAmt, avgCostU);
        mockOracle.setLCVPriceUSDT(currentPriceU);

        // 触发卖出（由 user 调用）
        vm.prank(user);
        wallet.sellLCV(sellAmount);

        // 1) 基础卖税：3%（大1.5 + 小1.5），不再有 20% burn
        // 盈利税分配（基于“盈利部分”）：
        // - otherNet=47：big=1.88 small=2.82 interaction=4.70 burn=2.35
        // - dappProfitBase=25：big=1.00 small=1.50 interaction=2.50 burn=1.25
        // 合计：
        // - big: 1.5 + 2.88 = 4.38
        // - small: 1.5 + 4.32 = 5.82
        // - burn: 3.60
        // - interaction 保留：7.20
        assertEq(lcv.balanceOf(bigNode), 438e16, "big node total should be 4.38");
        assertEq(lcv.balanceOf(smallNode), 582e16, "small node total should be 5.82");
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 36e17, "burn should be 3.6");

        // 2) pair 收到的净额：79（97 - 18）
        assertEq(lcv.balanceOf(pair), 79e18, "pair should receive 79");

        // 3) 交互合约只保留“盈利税里的交互部分”：7.2
        assertEq(lcv.balanceOf(address(ic)), 72e17, "interaction should retain 7.2 as profit share");

        // 4) wallet 内部来源余额更新：other=0, dapp=0, dappTotalCostU=0
        assertEq(wallet.otherSourceLCVBalance(), 0, "other balance should be 0");
        assertEq(wallet.balanceOfDAPPSourceLCV(), 0, "dapp balance should be 0");
        assertEq(wallet.getDappAvgCostU(), 0, "avg cost should reset to 0");
        assertEq(lcv.balanceOf(address(wallet)), 0, "wallet should have transferred all 100 out");
    }

    function test_execute_sell_profit_tax_with_dapp_avg_cost_example() public {
        // 用文档例子做一个更“完整”的场景（包含 DAPP 均价的形成过程）：
        // - 卖 100
        // - other 50（成本视为 0 => 盈利基数=全部净额）
        // - dapp 50（均价=2.6，现价=4 => 盈利比例=(4-2.6)/4=35%）
        //
        // 扣税顺序：
        // 1) 先扣基础卖税 3%（大1.5 + 小1.5），先从 other 扣
        //    - baseTax=3；otherNet=47；dappNet=50
        // 2) 盈利税基数：
        //    - otherProfitBase=47
        //    - dappProfitBase=50*35%=17.5
        // 3) 盈利税 25%（拆 4/6/10/5）：
        //    - other(47)：big=1.88 small=2.82 ic=4.70 burn=2.35 total=11.75
        //    - dapp(17.5)：big=0.70 small=1.05 ic=1.75 burn=0.875 total=4.375
        // 4) pair 收到：netAfterBase(97) - profitTaxTotal(16.125) = 80.875
        uint256 sellAmount = 100e18;
        uint256 otherAmt = 50e18;
        uint256 dappAmt = 50e18;

        // --- 1) other 存入 ---
        vm.prank(liquidityReceiver);
        lcv.transfer(user, otherAmt);
        vm.startPrank(user);
        lcv.approve(address(wallet), otherAmt);
        wallet.depositOtherLCV(otherAmt);
        vm.stopPrank();

        // --- 2) dapp 均价形成（两次记账）---
        // 第一次：20 @ 2U；第二次：30 @ 3U => 均价 = (20*2 + 30*3)/50 = 2.6
        uint256 a1 = 20e18;
        uint256 p1 = 2e18;
        uint256 a2 = 30e18;
        uint256 p2 = 3e18;
        // 把奖励 LCV 直接打到钱包里（模拟 RewardDistributor/IC 发奖）
        vm.prank(liquidityReceiver);
        lcv.transfer(address(wallet), dappAmt);
        // 由 IC 记账（UserWallet 允许 interactionContract 调用）
        vm.prank(address(ic));
        wallet.recordDappLCV(a1, p1);
        vm.prank(address(ic));
        wallet.recordDappLCV(a2, p2);
        assertEq(wallet.getDappAvgCostU(), 26e17, "avg should be 2.6");

        // --- 3) 设置现价并卖出 ---
        mockOracle.setLCVPriceUSDT(4e18);
        vm.prank(user);
        wallet.sellLCV(sellAmount);

        // --- 4) 断言最终分配 ---
        // base tax（3%）：big1.5 + small1.5
        // profit tax（other + dapp盈利部分）：
        // - big: 1.88 + 0.70
        // - small: 2.82 + 1.05
        // - burn: 2.35 + 0.875
        // - ic retain: 4.70 + 1.75
        // pair: 80.875
        assertEq(lcv.balanceOf(bigNode), 408e16, "big node total should be 4.08");
        assertEq(lcv.balanceOf(smallNode), 537e16, "small node total should be 5.37");
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 3225e15, "burn should be 3.225");
        assertEq(lcv.balanceOf(address(ic)), 645e16, "interaction should retain 6.45 as profit share");
        assertEq(lcv.balanceOf(pair), 80875e15, "pair should receive 80.875");

        // wallet 内部来源余额清 0（这次刚好卖掉 50 other + 50 dapp）
        assertEq(wallet.otherSourceLCVBalance(), 0, "other balance should be 0");
        assertEq(wallet.balanceOfDAPPSourceLCV(), 0, "dapp balance should be 0");
        assertEq(wallet.getDappAvgCostU(), 0, "avg cost should reset to 0");
        assertEq(lcv.balanceOf(address(wallet)), 0, "wallet should have transferred all 100 out");
    }

    function test_dapp_profit_tax_zero_when_price_below_avg() public {
        // 卖 100；other 0；dapp 100；当前价<均价 => dapp盈利税=0
        uint256 sellAmount = 100e18;
        uint256 otherAmt = 0;
        uint256 dappAmt = 100e18;
        uint256 avgCostU = 5e18;
        uint256 currentPriceU = 4e18;

        _seedWallet(otherAmt, dappAmt, avgCostU);
        mockOracle.setLCVPriceUSDT(currentPriceU);

        vm.prank(user);
        wallet.sellLCV(sellAmount);

        // base tax：big1.5 + small1.5（不再有 burn）
        assertEq(lcv.balanceOf(lcv.BURN_ADDRESS()), 0);

        // 交互合约只应留下 otherProfitShare(0) + dappProfitShare(0) = 0
        assertEq(lcv.balanceOf(address(ic)), 0, "profit tax should be 0 when not profitable");
    }
}


