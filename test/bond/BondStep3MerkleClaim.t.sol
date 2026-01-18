// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {BondPackages} from "../../src/bond/BondPackages.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {MockV2PairSwap} from "../mocks/MockV2PairSwap.sol";
import {MerkleBuilder} from "../utils/MerkleBuilder.sol";

/**
 * @notice Step3(A) 集成测试：RewardDistributor Merkle Claim
 */
contract BondStep3MerkleClaimTest is Test {
    uint256 internal constant ONE = 1e18;

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address bondOwner = makeAddr("bondOwner");
    address lcvOwner = makeAddr("lcvOwner");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address treasury = makeAddr("treasury");
    address lpReceiver = makeAddr("lpReceiver");
    address dynamicTaxReceiver = makeAddr("dynamicTaxReceiver");

    address user = makeAddr("user");

    MockERC20 eph;
    MockOracleLCVUSDT oracle;
    LCVToken lcv;
    MockV2PairSwap pair;
    InteractionContract ic;
    RewardDistributor rd;

    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    BondPackages packages;
    BondCore core;
    address wallet;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);

        // 使用代理部署 LCVToken
        LCVToken lcvImpl = new LCVToken();
        bytes memory lcvInitData = abi.encodeWithSelector(
            LCVToken.initialize.selector,
            lcvOwner,
            liquidityReceiver
        );
        ERC1967Proxy lcvProxy = new ERC1967Proxy(address(lcvImpl), lcvInitData);
        lcv = LCVToken(address(lcvProxy));
        vm.prank(lcvOwner);
        lcv.setInteractionContract(makeAddr("dummyIC"));

        pair = new MockV2PairSwap(address(lcv), address(eph));

        // 使用代理部署 InteractionContract
        InteractionContract icImpl = new InteractionContract();
        bytes memory icInitData = abi.encodeWithSelector(
            InteractionContract.initialize.selector,
            bondOwner,
            address(eph),
            address(lcv),
            address(oracle),
            treasury,
            makeAddr("tmpRR")
        );
        ERC1967Proxy icProxy = new ERC1967Proxy(address(icImpl), icInitData);
        ic = InteractionContract(address(icProxy));
        vm.prank(bondOwner);
        ic.setPriceImpactBps(10_000);

        // 使用代理部署 RewardDistributor
        RewardDistributor rdImpl = new RewardDistributor();
        bytes memory rdInitData = abi.encodeWithSelector(
            RewardDistributor.initialize.selector,
            bondOwner,
            address(lcv),
            address(ic)
        );
        ERC1967Proxy rdProxy = new ERC1967Proxy(address(rdImpl), rdInitData);
        rd = RewardDistributor(address(rdProxy));
        
        vm.startPrank(bondOwner);
        rd.setLPReceiver(lpReceiver);
        rd.setDynamicTaxReceiver(dynamicTaxReceiver);
        ic.setRewardReceiver(address(rd));
        vm.stopPrank();

        vm.startPrank(lcvOwner);
        lcv.setPair(address(pair));
        lcv.setBuyEnabled(true);
        lcv.setTaxExempt(address(ic), true);
        lcv.setTaxExempt(liquidityReceiver, true);
        vm.stopPrank();

        vm.prank(liquidityReceiver);
        lcv.transfer(address(pair), 1_000_000e18);
        eph.mint(address(pair), 100_000e18);
        pair.sync();

        // 使用代理部署 UserWalletFactory
        impl = new UserWallet();
        UserWalletFactory factoryImpl = new UserWalletFactory();
        bytes memory factoryInitData = abi.encodeWithSelector(
            UserWalletFactory.initialize.selector,
            factoryOwner,
            address(impl),
            address(eph),
            address(lcv),
            address(ic)
        );
        ERC1967Proxy factoryProxy = new ERC1967Proxy(address(factoryImpl), factoryInitData);
        factory = UserWalletFactory(address(factoryProxy));

        // 使用代理部署 AccountManager
        AccountManager amImpl = new AccountManager();
        bytes memory amInitData = abi.encodeWithSelector(
            AccountManager.initialize.selector,
            amOwner,
            address(factory)
        );
        ERC1967Proxy amProxy = new ERC1967Proxy(address(amImpl), amInitData);
        am = AccountManager(address(amProxy));

        // 使用代理部署 BondPackages
        BondPackages packagesImpl = new BondPackages();
        bytes memory packagesInitData = abi.encodeWithSelector(
            BondPackages.initialize.selector,
            bondOwner
        );
        ERC1967Proxy packagesProxy = new ERC1967Proxy(address(packagesImpl), packagesInitData);
        packages = BondPackages(address(packagesProxy));

        // 使用代理部署 BondCore
        BondCore coreImpl = new BondCore();
        bytes memory coreInitData = abi.encodeWithSelector(
            BondCore.initialize.selector,
            bondOwner,
            address(am),
            address(packages),
            address(oracle),
            address(eph),
            address(ic)
        );
        ERC1967Proxy coreProxy = new ERC1967Proxy(address(coreImpl), coreInitData);
        core = BondCore(address(coreProxy));

        vm.prank(bondOwner);
        core.setMaxActiveBonds(5);
        vm.prank(bondOwner);
        core.setBondAmountLimits(300e18, 1000e18);
        vm.prank(bondOwner);
        packages.setBondCore(address(core));

        vm.startPrank(bondOwner);
        ic.setAuthorizedRecorder(address(core), true);
        ic.setBondCore(address(core));
        vm.stopPrank();

        eph.mint(address(ic), 1_000_000e18);

        vm.prank(user);
        am.register(address(0));
        wallet = am.getWallet(user);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(address(core));
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(factoryOwner);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addInternalInterestU(1000e18);
    }

    function test_step3_merkle_claim_team_bucket_to_wallet() public {
        // 使用更大的起始时间，避免 day 0 的问题
        uint256 startTime = 86400 * 100; // day 100
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 300e18, true);

        // 10 天后复投
        uint256 reinvestTime = startTime + 10 days;
        vm.warp(reinvestTime);
        
        // 使用常量而不是计算值
        uint256 theReinvestDay = 110;
        assertEq(block.timestamp / 86400, theReinvestDay, "day mismatch");
        
        (, uint256 reinvestU,) = core.canReinvest(bondId);
        assertEq(reinvestU, 18e18);
        vm.prank(user);
        core.reinvest(bondId, true);

        eph.mint(address(ic), reinvestU);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), 2e18);

        // T+1 触发 redemption
        vm.warp((theReinvestDay + 1) * 86400 + 1);
        
        ic.triggerDailyRedemption(theReinvestDay);
        assertEq(rd.dayAvailable(theReinvestDay), reinvestU);

        vm.prank(bondOwner);
        rd.finalizeDay(theReinvestDay);
        uint256 teamAvail = rd.kindAvailable(theReinvestDay, RewardDistributor.RewardKind.Team);
        assertGt(teamAvail, 0);

        uint8 kind = uint8(RewardDistributor.RewardKind.Team);
        bytes32[] memory leaves = new bytes32[](1);
        leaves[0] = MerkleBuilder.leaf(kind, wallet, teamAvail);
        bytes32 root = MerkleBuilder.root(leaves);
        bytes32[] memory proof = MerkleBuilder.proof(leaves, 0);

        vm.prank(bondOwner);
        rd.setKindRoot(theReinvestDay, RewardDistributor.RewardKind.Team, root);

        uint256 beforeLCV = lcv.balanceOf(wallet);
        vm.prank(user);
        rd.claim(theReinvestDay, RewardDistributor.RewardKind.Team, wallet, teamAvail, proof);
        uint256 afterLCV = lcv.balanceOf(wallet);

        assertEq(afterLCV, beforeLCV + teamAvail);
        assertEq(UserWallet(payable(wallet)).dappSourceLCVBalance(), teamAvail);
        assertEq(UserWallet(payable(wallet)).dappSourceTotalCostU(), teamAvail);
    }
}
