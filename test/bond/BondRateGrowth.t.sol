// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {BondPackages} from "../../src/bond/BondPackages.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";

contract BondRateGrowthTest is Test {
    address owner = makeAddr("owner");
    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address user = makeAddr("user");

    MockERC20 eph;
    MockERC20 lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    BondPackages packages;
    BondCore core;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        lcv = new MockERC20("LCV", "LCV");
        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);
        
        // 使用代理部署 InteractionContract
        InteractionContract icImpl = new InteractionContract();
        bytes memory icInitData = abi.encodeWithSelector(
            InteractionContract.initialize.selector,
            owner,
            address(eph),
            address(lcv),
            address(oracle),
            makeAddr("treasury"),
            makeAddr("rewardReceiver")
        );
        ERC1967Proxy icProxy = new ERC1967Proxy(address(icImpl), icInitData);
        ic = InteractionContract(address(icProxy));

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
            owner
        );
        ERC1967Proxy packagesProxy = new ERC1967Proxy(address(packagesImpl), packagesInitData);
        packages = BondPackages(address(packagesProxy));

        // 使用代理部署 BondCore
        BondCore coreImpl = new BondCore();
        bytes memory coreInitData = abi.encodeWithSelector(
            BondCore.initialize.selector,
            owner,
            address(am),
            address(packages),
            address(oracle),
            address(eph),
            address(ic)
        );
        ERC1967Proxy coreProxy = new ERC1967Proxy(address(coreImpl), coreInitData);
        core = BondCore(address(coreProxy));

        vm.prank(owner);
        packages.setBondCore(address(core));
        vm.prank(owner);
        core.setMaxActiveBonds(50);
        vm.prank(owner);
        core.setBondAmountLimits(300e18, 1000e18);

        vm.prank(owner);
        ic.setAuthorizedRecorder(address(core), true);
        vm.prank(owner);
        ic.setBondCore(address(core));

        eph.mint(address(ic), 1_000_000e18);

        // register user + authorize BondCore in wallet
        vm.prank(user);
        am.register(address(0));
        address wallet = am.getWallet(user);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(address(core));

        // give internal interest
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(factoryOwner);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addInternalInterestU(10_000e18);
    }

    function test_rate_growth_steps_30_and_60_only_affect_new_bonds() public {
        vm.warp(1000);

        uint256 b1;
        uint256 id;

        // first deposit starts launchTime, but rate should be base
        vm.prank(user);
        b1 = core.createBond(1, 500e18, true);
        assertEq(_rateOf(b1), 12e15); // 1.2%

        // before 60 days: still base
        vm.warp(1000 + 59 days);
        vm.prank(user);
        id = core.createBond(1, 500e18, true);
        assertEq(_rateOf(id), 12e15);

        // at 60 days: +0.1%
        vm.warp(1000 + 60 days);
        vm.prank(user);
        id = core.createBond(1, 500e18, true);
        assertEq(_rateOf(id), 13e15); // 1.3%

        // at 120 days: +0.2% (cap 1.4%)
        vm.warp(1000 + 120 days);
        vm.prank(user);
        id = core.createBond(1, 500e18, true);
        assertEq(_rateOf(id), 14e15); // 1.4%

        // beyond: still capped
        vm.warp(1000 + 300 days);
        vm.prank(user);
        id = core.createBond(1, 500e18, true);
        assertEq(_rateOf(id), 14e15);

        // old bond rate stays unchanged
        assertEq(_rateOf(b1), 12e15);
    }

    function test_rate_growth_steps_pkg2_60days() public {
        vm.warp(1000);

        uint256 b1;
        uint256 id;

        // first deposit starts launchTime, but rate should be base
        vm.prank(user);
        b1 = core.createBond(2, 500e18, true);
        assertEq(_rateOf(b1), 14e15); // 1.4%

        // before 60 days: still base
        vm.warp(1000 + 59 days);
        vm.prank(user);
        id = core.createBond(2, 500e18, true);
        assertEq(_rateOf(id), 14e15);

        // at 60 days: +0.1%
        vm.warp(1000 + 60 days);
        vm.prank(user);
        id = core.createBond(2, 500e18, true);
        assertEq(_rateOf(id), 15e15); // 1.5%

        // at 120 days: +0.2% (cap 1.6%)
        vm.warp(1000 + 120 days);
        vm.prank(user);
        id = core.createBond(2, 500e18, true);
        assertEq(_rateOf(id), 16e15); // 1.6%

        // old bond rate stays unchanged
        assertEq(_rateOf(b1), 14e15);
    }

    function _rateOf(uint256 bondId) internal view returns (uint256 r) {
        (,,,, r,,) = core.bonds(bondId);
    }
}


