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

contract RewardDistributorClaimRevertsTest is Test {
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

    uint256 day = 31;
    uint256 priceU = 2e18;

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
        oracle.setLCVPriceUSDT(priceU);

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

    function _fundAndNotify(uint256 totalRewards) internal {
        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), totalRewards);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, totalRewards, priceU);
    }

    function _prepareRootForTeam(uint256 a1, uint256 a2) internal view returns (bytes32 root, bytes32[] memory proof1) {
        uint8 kindU8 = uint8(RewardDistributor.RewardKind.Team);
        bytes32[] memory leaves = new bytes32[](2);
        leaves[0] = MerkleBuilder.leaf(kindU8, wallet1, a1);
        leaves[1] = MerkleBuilder.leaf(kindU8, wallet2, a2);
        root = MerkleBuilder.root(leaves);
        proof1 = MerkleBuilder.proof(leaves, 0);
    }

    function test_setKindRoot_before_finalize_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        vm.expectRevert(bytes("RD: not finalized"));
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, bytes32(uint256(1)));
    }

    function test_claim_before_finalize_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(user1);
        vm.expectRevert(bytes("RD: not finalized"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 1e18, new bytes32[](0));
    }

    function test_claim_root_not_set_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        vm.prank(user1);
        vm.expectRevert(bytes("RD: root not set"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 1e18, new bytes32[](0));
    }

    function test_claim_wrong_proof_reverts() public {
        _fundAndNotify(1000e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        (bytes32 root, bytes32[] memory proof1) = _prepareRootForTeam(100e18, 200e18);
        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, root);

        // 篡改 proof：随便改一个元素
        proof1[0] = bytes32(uint256(proof1[0]) ^ 1);

        vm.prank(user1);
        vm.expectRevert(bytes("RD: bad proof"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 100e18, proof1);
    }

    function test_claim_not_wallet_user_reverts() public {
        _fundAndNotify(1000e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        (bytes32 root, bytes32[] memory proof1) = _prepareRootForTeam(100e18, 200e18);
        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, root);

        // user2 试图替 user1 的 wallet1 领取
        vm.prank(user2);
        vm.expectRevert(bytes("RD: not wallet user"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 100e18, proof1);
    }

    function test_claim_exceeds_bucket_available_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        // 给一个 root，但 amount 直接超过 bucketAvailable（这里不关心 proof 对不对，应该先被 available 拦住）
        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, bytes32(uint256(123)));

        uint256 tooMuch = rd.kindAvailable(day, RewardDistributor.RewardKind.Team) + 1;
        vm.prank(user1);
        vm.expectRevert(bytes("RD: insufficient available"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, tooMuch, new bytes32[](0));
    }

    function test_claim_twice_reverts() public {
        _fundAndNotify(1000e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        (bytes32 root, bytes32[] memory proof1) = _prepareRootForTeam(100e18, 200e18);
        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, root);

        vm.prank(user1);
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 100e18, proof1);

        vm.prank(user1);
        vm.expectRevert(bytes("RD: claimed"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 100e18, proof1);
    }

    function test_claim_zero_amount_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, bytes32(uint256(123)));

        vm.prank(user1);
        vm.expectRevert(bytes("RD: zero amount"));
        rd.claim(day, RewardDistributor.RewardKind.Team, wallet1, 0, new bytes32[](0));
    }

    function test_claim_zero_wallet_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        vm.prank(owner);
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, bytes32(uint256(123)));

        vm.prank(user1);
        vm.expectRevert(bytes("RD: zero wallet"));
        rd.claim(day, RewardDistributor.RewardKind.Team, address(0), 1e18, new bytes32[](0));
    }

    function test_finalizeDay_without_lp_receiver_reverts() public {
        // 重新部署一份 rd，不设置 lpReceiver
        RewardDistributor rd2 = new RewardDistributor();
        rd2.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd2.setDynamicTaxReceiver(makeAddr("dynTax2"));

        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd2), 100e18);
        vm.prank(address(ic));
        rd2.notifyDailyRewards(day, 100e18, priceU);

        vm.prank(owner);
        vm.expectRevert(bytes("RD: lp not set"));
        rd2.finalizeDay(day);
    }

    function test_finalizeDay_without_dynamic_tax_receiver_reverts() public {
        // 重新部署一份 rd，不设置 dynamicTaxReceiver
        RewardDistributor rd2 = new RewardDistributor();
        rd2.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd2.setLPReceiver(makeAddr("lp2"));

        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd2), 100e18);
        vm.prank(address(ic));
        rd2.notifyDailyRewards(day, 100e18, priceU);

        vm.prank(owner);
        vm.expectRevert(bytes("RD: tax not set"));
        rd2.finalizeDay(day);
    }

    function test_notify_twice_with_different_price_reverts() public {
        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), 200e18);

        vm.prank(address(ic));
        rd.notifyDailyRewards(day, 100e18, priceU);

        vm.prank(address(ic));
        vm.expectRevert(bytes("RD: price mismatch"));
        rd.notifyDailyRewards(day, 100e18, priceU + 1);
    }

    function test_notify_after_finalized_reverts() public {
        _fundAndNotify(100e18);
        vm.prank(owner);
        rd.finalizeDay(day);

        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), 1e18);

        vm.prank(address(ic));
        vm.expectRevert(bytes("RD: day finalized"));
        rd.notifyDailyRewards(day, 1e18, priceU);
    }
}


