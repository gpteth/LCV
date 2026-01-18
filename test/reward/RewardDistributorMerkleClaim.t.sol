// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {MerkleBuilder} from "../utils/MerkleBuilder.sol";

contract RewardDistributorMerkleClaimTest is Test {
    using MerkleBuilder for bytes32[];

    address owner = makeAddr("owner");
    address ephMgmt = makeAddr("ephMgmt");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address initialInteraction = makeAddr("initialInteraction");
    address treasury = makeAddr("treasury");

    EphyraToken eph;
    LCVToken lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    RewardDistributor rd;

    UserWalletFactory factory;
    address user1 = makeAddr("user1");
    address user2 = makeAddr("user2");
    address wallet1;
    address wallet2;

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
        oracle.setLCVPriceUSDT(2e18); // 2U/LCV（用于验证 costBasisU 写入）

        ic = new InteractionContract();
        ic.initialize(owner, address(eph), address(lcv), address(oracle), treasury, makeAddr("tempReceiver"));

        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd.setLPReceiver(makeAddr("lpReceiver"));
        vm.prank(owner);
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));
        vm.prank(owner);
        ic.setRewardReceiver(address(rd));

        factory = new UserWalletFactory();
        factory.initialize(owner, address(new UserWallet()), address(eph), address(lcv), address(ic));
        vm.prank(owner);
        wallet1 = factory.createWallet(user1);
        vm.prank(owner);
        wallet2 = factory.createWallet(user2);
    }

    function test_team_claim_merkle_success_and_records_dapp_cost() public {
        uint256 day = 11;
        uint256 totalRewards = 1000e18;
        uint256 priceU = 2e18;

        // 模拟 InteractionContract 已把当日奖励 LCV 转入 rd 并通知（这里用 prank(ic)）
        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), totalRewards);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, totalRewards, priceU);

        // finalize 拆分：团队 bucket = 50% + 尾差
        vm.prank(owner);
        rd.finalizeDay(day);

        uint256 teamAvail = rd.kindAvailable(day, RewardDistributor.RewardKind.Team);
        assertGt(teamAvail, 0, "team bucket should be > 0");

        // 构造一个“团队奖励”分配列表（<= teamAvail）
        uint8 kind = uint8(RewardDistributor.RewardKind.Team);
        uint256 a1 = 100e18;
        uint256 a2 = 200e18;
        require(a1 + a2 <= teamAvail, "test: exceed team bucket");

        bytes32[] memory leaves = new bytes32[](2);
        leaves[0] = MerkleBuilder.leaf(kind, wallet1, a1);
        leaves[1] = MerkleBuilder.leaf(kind, wallet2, a2);

        bytes32 root = MerkleBuilder.root(leaves);
        bytes32[] memory proof1 = MerkleBuilder.proof(leaves, 0);

        // 上链设置 root
        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, root);

        // user1 领取到 wallet1，并记录 DAPP 成本（只能 wallet.user() 领取）
        vm.prank(user1);
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, a1, proof1);

        assertEq(lcv.balanceOf(wallet1), a1, "wallet1 should receive team rewards");
        assertEq(UserWallet(payable(wallet1)).dappSourceLCVBalance(), a1, "wallet1 should record dapp balance");

        // 平均成本应为 2U/LCV（因为第一次入账就是这个价格）
        assertEq(UserWallet(payable(wallet1)).getDappAvgCostU(), priceU, "avg cost should equal day priceU");
    }
}


