// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {UserWallet} from "../../../src/account/UserWallet.sol";
import {AccountManager} from "../../../src/account/AccountManager.sol";
import {InteractionContract} from "../../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../../../test/mocks/MockOracleLCVUSDT.sol";
import {MockLCVTokenForIC} from "../../../src/mocks/MockLCVTokenForIC.sol";
import {MockPancakeV2PairFull} from "../../../test/mocks/MockPancakeV2PairFull.sol";

/**
 * @notice Full B2 smoke step4（补充）：
 * 1) 覆盖 “UserWallet.sellLCV -> InteractionContract.executeSellForWallet” 的扣税顺序与分配
 * 2) 覆盖 “LCV 不够发奖 -> LiquidityManager.removeLiquidity 兜底补发” 路径
 *
 * 依赖：
 * - 先跑 step1~3，生成 ./testdata/fullb2_anvil_state.json
 * - step2 会生成 ./testdata/fullb2_anvil_step2.json（本脚本不强依赖）
 *
 * 时间要求（为了避免再踩 timestamp 坑）：
 * - 本脚本会用 `dayTest = currentDay - 2` 去触发 redemption，所以只要链上当前 day >= 2 就能跑。
 * - 建议你在运行前用 cast 把链上时间推进到 >= 2 days。
 */
contract FullB2_04_SellAndFallback is Script {
    struct Ctx {
        address owner;
        address alice;
        address charlie;
        address treasury;
        address eph;
        address amAddr;
        address icAddr;
        address oracleAddr;
        address lcvAddr;
        address pairAddr;
        address lmAddr;
        address wCharlie;
        InteractionContract ic;
        MockOracleLCVUSDT oracle;
        MockLCVTokenForIC lcv;
        MockPancakeV2PairFull pair;
        AccountManager am;
        UserWallet wallet;
    }

    function run() external {
        uint256 ownerPk = vm.envOr(
            "PRIVATE_KEY",
            uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80)
        );
        uint256 alicePk = vm.envOr(
            "ALICE_PRIVATE_KEY",
            uint256(0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d)
        );
        uint256 charliePk = vm.envOr(
            "CHARLIE_PRIVATE_KEY",
            uint256(0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6)
        );

        Ctx memory c;
        c.owner = vm.addr(ownerPk);
        c.alice = vm.addr(alicePk);
        c.charlie = vm.addr(charliePk);

        string memory s = vm.readFile("./testdata/fullb2_anvil_state.json");
        c.amAddr = vm.parseJsonAddress(s, ".am");
        c.icAddr = vm.parseJsonAddress(s, ".ic");
        c.oracleAddr = vm.parseJsonAddress(s, ".oracle");
        c.lcvAddr = vm.parseJsonAddress(s, ".LCV");
        c.pairAddr = vm.parseJsonAddress(s, ".pair");
        c.lmAddr = vm.parseJsonAddress(s, ".lm");
        c.treasury = vm.parseJsonAddress(s, ".treasury");
        c.eph = vm.parseJsonAddress(s, ".EPH");

        c.ic = InteractionContract(c.icAddr);
        c.oracle = MockOracleLCVUSDT(c.oracleAddr);
        c.lcv = MockLCVTokenForIC(c.lcvAddr);
        c.pair = MockPancakeV2PairFull(c.pairAddr);
        c.am = AccountManager(c.amAddr);

        // 为了让 Step4 的“卖出扣税顺序”不受前面 step3 的余额影响：
        // 我们用一个全新的用户 charlie（新钱包，初始余额为0）来做 sell 场景。
        vm.startBroadcast(charliePk);
        c.am.register(address(0));
        c.wCharlie = c.am.getWallet(c.charlie);
        vm.stopBroadcast();

        c.wallet = UserWallet(payable(c.wCharlie));

        // ----------------------------
        // Part A: 卖出扣税（3% base + 25% profit）
        // ----------------------------
        vm.startBroadcast(ownerPk);
        // 允许 owner 作为 “rewardRecorder” 来调用 wallet.recordDappLCV（仅用于 smoke 构造场景）
        c.ic.setRewardRecorder(c.owner, true);

        // 设置价格：dapp 成本=1U/LCV，当前价=2U/LCV => DAPP 部分盈利比例=50%
        c.oracle.setLCVPriceUSDT(2e18);

        // 1) 给 alice 一些 LCV，作为“其他来源”存入 wallet
        c.lcv.mint(c.charlie, 60e18);

        // 2) 给 wallet 直接 mint 一些 LCV，作为“DAPP 来源”
        c.lcv.mint(c.wCharlie, 50e18);
        // 记录 DAPP 成本：按 1U/LCV 记成本（这样均价=1e18）
        c.wallet.recordDappLCV(50e18, 1e18);
        vm.stopBroadcast();

        // charlie 把 50 LCV 作为“其他来源”存入 wallet（会更新 otherSourceLCVBalance）
        vm.startBroadcast(charliePk);
        IERC20(c.lcvAddr).approve(c.wCharlie, type(uint256).max);
        c.wallet.depositOtherLCV(50e18);

        console.log("=== Before sell ===");
        console.log("wallet LCV:", IERC20(c.lcvAddr).balanceOf(c.wCharlie));
        console.log("wallet other:", c.wallet.otherSourceLCVBalance());
        console.log("wallet dapp:", c.wallet.dappSourceLCVBalance());
        console.log("IC LCV:", IERC20(c.lcvAddr).balanceOf(c.icAddr));
        console.log("pair LCV:", IERC20(c.lcvAddr).balanceOf(c.pairAddr));
        console.log("owner LCV:", IERC20(c.lcvAddr).balanceOf(c.owner));
        console.log("burn LCV:", IERC20(c.lcvAddr).balanceOf(c.lcv.BURN_ADDRESS()));

        // 卖出 100 LCV：other=50, dapp=50（先扣3%再算盈利税）
        c.wallet.sellLCV(100e18);
        vm.stopBroadcast();

        console.log("=== After sell ===");
        console.log("wallet LCV:", IERC20(c.lcvAddr).balanceOf(c.wCharlie));
        console.log("wallet other:", c.wallet.otherSourceLCVBalance());
        console.log("wallet dapp:", c.wallet.dappSourceLCVBalance());
        console.log("wallet dappCostU:", c.wallet.dappSourceTotalCostU());
        console.log("IC LCV:", IERC20(c.lcvAddr).balanceOf(c.icAddr));
        console.log("pair LCV:", IERC20(c.lcvAddr).balanceOf(c.pairAddr));
        console.log("owner LCV:", IERC20(c.lcvAddr).balanceOf(c.owner));
        console.log("burn LCV:", IERC20(c.lcvAddr).balanceOf(c.lcv.BURN_ADDRESS()));

        // 简单一致性检查：卖出后来源余额应清零（因为 other=50,dapp=50 全卖完）
        require(c.wallet.otherSourceLCVBalance() == 0, "step4: other not zero");
        require(c.wallet.dappSourceLCVBalance() == 0, "step4: dapp not zero");
        require(c.wallet.dappSourceTotalCostU() == 0, "step4: dappCostU not zero");

        // ----------------------------
        // Part B: 兜底撤 LP（LiquidityManager.removeLiquidity）
        // ----------------------------
        vm.startBroadcast(ownerPk);

        uint256 curDay = c.ic.currentDay();
        require(curDay >= 2, "step4: need chain day >= 2");
        uint256 dayTest = curDay - 2;

        // 让 LM 持有 LP token（用于 removeLiquidity）
        // 注意：MockPair 的 mintLP 不校验比例；这只是 smoke 演示资金流向
        c.pair.mintLP(c.lmAddr, 1_000e18);

        // 强制“不买币，只走兜底”：把 priceImpactBps 设为 0 => ephToSpend=0
        c.ic.setPriceImpactBps(0);

        // 为了保证不会因为 “IC EPH 不够打 treasury” 而失败：
        // 我们取 IC 当前 EPH 余额的一半作为 amountU（oracle: 1U≈1EPH），确保可支付。
        // 同时为了放大 requiredLCV，我们把 LCV 价格调回 1U/LCV（requiredLCV=amountU）。
        c.oracle.setLCVPriceUSDT(1e18);
        uint256 ephBalIC = IERC20(c.eph).balanceOf(c.icAddr);
        require(ephBalIC > 0, "step4: IC has zero EPH");
        uint256 amountU = ephBalIC / 2;
        require(amountU > 0, "step4: amountU=0");
        c.ic.recordDailyReinvestU(dayTest, amountU);

        uint256 treBefore = IERC20(c.eph).balanceOf(c.treasury);
        uint256 icLcvBefore = IERC20(c.lcvAddr).balanceOf(c.icAddr);

        c.ic.triggerDailyRedemption(dayTest);

        uint256 treAfter = IERC20(c.eph).balanceOf(c.treasury);
        uint256 icLcvAfter = IERC20(c.lcvAddr).balanceOf(c.icAddr);

        console.log("=== After fallback redemption ===");
        console.log("dayTest:", dayTest);
        console.log("treasury EPH before:", treBefore);
        console.log("treasury EPH after :", treAfter);
        console.log("IC LCV before:", icLcvBefore);
        console.log("IC LCV after :", icLcvAfter);

        // 只要发生过 removeLiquidity，LM 会把 EPH 全转给 treasury（treAfter 应该 > treBefore）
        require(treAfter >= treBefore, "step4: treasury EPH decreased?");

        vm.stopBroadcast();

        console.log("=== DONE step4 ===");
    }
}


