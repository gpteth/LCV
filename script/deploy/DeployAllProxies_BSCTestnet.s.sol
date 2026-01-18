// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

// ========== Token Imports ==========
import {USDTToken} from "../../src/tokens/USDTToken.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

// ========== Core Imports ==========
import {Treasury} from "../../src/core/Treasury.sol";

// ========== Account Imports ==========
import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";

// ========== Node Imports ==========
import {NodeManager} from "../../src/node/NodeManager.sol";
import {BuyNode} from "../../src/node/BuyNode.sol";
import {ThreeBuyNode} from "../../src/node/ThreeBuyNode.sol";

// ========== Bond Imports ==========
import {BondPackages} from "../../src/bond/BondPackages.sol";
import {BondCore} from "../../src/bond/BondCore.sol";

// ========== Interaction Imports ==========
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

// ========== Liquidity Imports ==========
import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";

// ========== Reward Imports ==========
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

// ========== Mock Oracle (for testnet) ==========
import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";

/**
 * @title DeployAllProxies_BSCTestnet
 * @notice 一键部署所有可升级合约（UUPS 代理）到 BSC Testnet
 *
 * 部署顺序（解决循环依赖）：
 * 1. USDT, EPH, Treasury
 * 2. MockOracle
 * 3. UserWallet implementation
 * 4. InteractionContract（先用占位 LCV 地址）
 * 5. LCVToken（传入 IC 地址）
 * 6. IC.setLCVToken() 补设
 * 7. UserWalletFactory, AccountManager, NodeManager
 * 8. BondPackages, BondCore
 * 9. RewardDistributor, LiquidityManager
 * 10. B2 Reward Modules
 * 11. BuyNode, ThreeBuyNode
 * 12. 关键连线
 *
 * 用法：
 *   PRIVATE_KEY=0x... forge script script/deploy/DeployAllProxies_BSCTestnet.s.sol \
 *     --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast --legacy
 */
contract DeployAllProxies_BSCTestnet is Script {
    // ========== BSC Testnet Constants ==========
    address constant PANCAKE_V2_ROUTER = 0xD99D1c33F9fC3444f8101754aBC46c52416550D1;
    address constant PANCAKE_V2_FACTORY = 0x6725F303b657a9451d8BA641348b6761A6CC7a17;

    // ========== Deployed Addresses (will be set during deployment) ==========
    struct Deployed {
        // Tokens
        address usdt;
        address eph;
        address lcv;
        // Core
        address treasury;
        address oracle;
        // Account
        address userWalletImpl;
        address userWalletFactory;
        address accountManager;
        // Node
        address nodeManager;
        address buyNode;
        address threeBuyNode;
        // Bond
        address bondPackages;
        address bondCore;
        // Interaction
        address interactionContract;
        // Liquidity
        address liquidityManager;
        // Reward
        address rewardDistributor;
        address onchainRewardsController;
        address referralReward;
        address performanceReward;
        address nodeReward;
        address bombPool;
        // LP Pair (will be created separately)
        address lcvEphPair;
        address ephUsdtPool;
    }

    Deployed public d;
    address public owner;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        owner = vm.addr(pk);

        console.log("========================================");
        console.log("  BSC Testnet UUPS Proxy Deployment");
        console.log("========================================");
        console.log("Deployer/Owner:", owner);
        console.log("");

        vm.startBroadcast(pk);

        // ========== Phase 1: Basic Tokens ==========
        console.log("--- Phase 1: Tokens ---");
        _deployUSDT();
        _deployEPH();
        _deployTreasury();
        _deployMockOracle();

        // ========== Phase 2: Account System (partial) ==========
        console.log("--- Phase 2: Account System (partial) ---");
        _deployUserWalletImpl();

        // ========== Phase 3: LCV + InteractionContract (解决循环依赖) ==========
        console.log("--- Phase 3: LCV + IC (circular dependency) ---");
        _deployLCV();                 // 先部署 LCV（不需要 IC 地址）
        _deployInteractionContract(); // 再部署 IC（传入 LCV 地址）
        _linkLCVToIC();               // LCV.setInteractionContract(IC)

        // ========== Phase 4: Account System (complete) ==========
        console.log("--- Phase 4: Account System (complete) ---");
        _deployUserWalletFactory();
        _deployAccountManager();

        // ========== Phase 5: Node System ==========
        console.log("--- Phase 5: Node System ---");
        _deployNodeManager();

        // ========== Phase 6: Bond System ==========
        console.log("--- Phase 6: Bond System ---");
        _deployBondPackages();
        _deployBondCore();

        // ========== Phase 7: Reward System ==========
        console.log("--- Phase 7: Reward System ---");
        _deployRewardDistributor();

        // ========== Phase 8: Liquidity Manager ==========
        console.log("--- Phase 8: Liquidity Manager ---");
        _deployLiquidityManager();

        // ========== Phase 9: B2 Reward Modules ==========
        console.log("--- Phase 9: B2 Reward Modules ---");
        _deployOnchainRewardsController();
        _deployReferralReward();
        _deployPerformanceReward();
        _deployNodeReward();
        _deployBombPool();

        // ========== Phase 10: Node Purchase Contracts ==========
        console.log("--- Phase 10: Node Purchase ---");
        _deployBuyNode();
        _deployThreeBuyNode();

        // ========== Phase 11: Wiring ==========
        console.log("--- Phase 11: Wiring ---");
        _doWiring();

        vm.stopBroadcast();

        // ========== Output ==========
        console.log("");
        console.log("========================================");
        console.log("  Deployment Complete!");
        console.log("========================================");
        _printAddresses();
        _writeDeploymentsJson();
    }

    // ========== Deployment Functions ==========

    function _deployUSDT() internal {
        USDTToken impl = new USDTToken();
        bytes memory initData = abi.encodeCall(USDTToken.initialize, (owner));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.usdt = address(proxy);
        // Mint some USDT for testing
        USDTToken(d.usdt).mint(owner, 1_000_000 * 1e18);
        console.log("USDT (proxy):", d.usdt);
    }

    function _deployEPH() internal {
        // EphyraToken 是普通 ERC20，不是代理模式
        EphyraToken eph = new EphyraToken("Ephyra Token", "EPH");
        d.eph = address(eph);
        console.log("EPH:", d.eph);
    }

    function _deployTreasury() internal {
        Treasury impl = new Treasury();
        bytes memory initData = abi.encodeCall(Treasury.initialize, (owner));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.treasury = address(proxy);
        console.log("Treasury (proxy):", d.treasury);
    }

    function _deployMockOracle() internal {
        // MockOracle 不需要代理（测试用，非可升级）
        MockOracleLCVUSDT oracle = new MockOracleLCVUSDT();
        d.oracle = address(oracle);
        console.log("MockOracle:", d.oracle);
    }

    function _deployUserWalletImpl() internal {
        // UserWallet 只部署 implementation，Factory 会负责创建代理
        UserWallet impl = new UserWallet();
        d.userWalletImpl = address(impl);
        console.log("UserWallet (impl):", d.userWalletImpl);
    }

    function _deployLCV() internal {
        LCVToken impl = new LCVToken();
        // LCV.initialize(owner_, liquidityReceiver) - liquidityReceiver 获得初始流动性代币
        bytes memory initData = abi.encodeCall(
            LCVToken.initialize,
            (owner, owner)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.lcv = address(proxy);
        console.log("LCV (proxy):", d.lcv);
    }

    function _deployInteractionContract() internal {
        InteractionContract impl = new InteractionContract();
        // IC.initialize 需要 LCV 地址（此时 d.lcv 已部署）
        bytes memory initData = abi.encodeCall(
            InteractionContract.initialize,
            (owner, d.eph, d.lcv, d.oracle, d.treasury, d.treasury)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.interactionContract = address(proxy);
        console.log("InteractionContract (proxy):", d.interactionContract);
    }

    function _linkLCVToIC() internal {
        LCVToken(d.lcv).setInteractionContract(d.interactionContract);
        console.log("  -> LCV.setInteractionContract done");
    }

    function _deployUserWalletFactory() internal {
        UserWalletFactory impl = new UserWalletFactory();
        bytes memory initData = abi.encodeCall(
            UserWalletFactory.initialize,
            (owner, d.userWalletImpl, d.eph, d.lcv, d.interactionContract)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.userWalletFactory = address(proxy);
        console.log("UserWalletFactory (proxy):", d.userWalletFactory);
    }

    function _deployAccountManager() internal {
        AccountManager impl = new AccountManager();
        bytes memory initData = abi.encodeCall(
            AccountManager.initialize,
            (owner, d.userWalletFactory)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.accountManager = address(proxy);
        console.log("AccountManager (proxy):", d.accountManager);
    }

    function _deployNodeManager() internal {
        NodeManager impl = new NodeManager();
        bytes memory initData = abi.encodeCall(
            NodeManager.initialize,
            (owner, d.accountManager, d.lcv)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.nodeManager = address(proxy);
        console.log("NodeManager (proxy):", d.nodeManager);
    }

    function _deployBondPackages() internal {
        BondPackages impl = new BondPackages();
        bytes memory initData = abi.encodeCall(BondPackages.initialize, (owner));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.bondPackages = address(proxy);
        console.log("BondPackages (proxy):", d.bondPackages);
    }

    function _deployBondCore() internal {
        BondCore impl = new BondCore();
        bytes memory initData = abi.encodeCall(
            BondCore.initialize,
            (owner, d.accountManager, d.bondPackages, d.oracle, d.eph, d.interactionContract)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.bondCore = address(proxy);
        console.log("BondCore (proxy):", d.bondCore);
    }

    function _deployRewardDistributor() internal {
        RewardDistributor impl = new RewardDistributor();
        bytes memory initData = abi.encodeCall(
            RewardDistributor.initialize,
            (owner, d.lcv, d.interactionContract)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.rewardDistributor = address(proxy);
        console.log("RewardDistributor (proxy):", d.rewardDistributor);
    }

    function _deployLiquidityManager() internal {
        LiquidityManager impl = new LiquidityManager();
        bytes memory initData = abi.encodeCall(
            LiquidityManager.initialize,
            (owner, d.lcv, d.eph, d.treasury, d.interactionContract, PANCAKE_V2_ROUTER, address(0))
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.liquidityManager = address(proxy);
        console.log("LiquidityManager (proxy):", d.liquidityManager);
    }

    function _deployOnchainRewardsController() internal {
        OnchainRewardsController impl = new OnchainRewardsController();
        bytes memory initData = abi.encodeCall(
            OnchainRewardsController.initialize,
            (owner, d.accountManager)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.onchainRewardsController = address(proxy);
        console.log("OnchainRewardsController (proxy):", d.onchainRewardsController);
    }

    function _deployReferralReward() internal {
        ReferralReward impl = new ReferralReward();
        bytes memory initData = abi.encodeCall(
            ReferralReward.initialize,
            (owner, d.lcv, d.rewardDistributor, d.accountManager, d.onchainRewardsController)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.referralReward = address(proxy);
        console.log("ReferralReward (proxy):", d.referralReward);
    }

    function _deployPerformanceReward() internal {
        PerformanceReward impl = new PerformanceReward();
        bytes memory initData = abi.encodeCall(
            PerformanceReward.initialize,
            (owner, d.lcv, d.rewardDistributor, d.accountManager, d.onchainRewardsController, d.bondCore)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.performanceReward = address(proxy);
        console.log("PerformanceReward (proxy):", d.performanceReward);
    }

    function _deployNodeReward() internal {
        NodeReward impl = new NodeReward();
        bytes memory initData = abi.encodeCall(
            NodeReward.initialize,
            (owner, d.lcv, d.rewardDistributor, d.nodeManager)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.nodeReward = address(proxy);
        console.log("NodeReward (proxy):", d.nodeReward);
    }

    function _deployBombPool() internal {
        BombPool impl = new BombPool();
        bytes memory initData = abi.encodeCall(
            BombPool.initialize,
            (owner, d.lcv, d.rewardDistributor, d.accountManager, d.onchainRewardsController)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.bombPool = address(proxy);
        console.log("BombPool (proxy):", d.bombPool);
    }

    function _deployBuyNode() internal {
        BuyNode impl = new BuyNode();
        bytes memory initData = abi.encodeCall(
            BuyNode.initialize,
            (owner, d.usdt, d.accountManager, d.nodeManager, PANCAKE_V2_ROUTER)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.buyNode = address(proxy);
        console.log("BuyNode (proxy):", d.buyNode);
    }

    function _deployThreeBuyNode() internal {
        ThreeBuyNode impl = new ThreeBuyNode();
        // deBoxShares 暂时用 treasury 占位（测试网）
        bytes memory initData = abi.encodeCall(
            ThreeBuyNode.initialize,
            (owner, d.accountManager, d.nodeManager, d.usdt, PANCAKE_V2_ROUTER, d.treasury)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        d.threeBuyNode = address(proxy);
        console.log("ThreeBuyNode (proxy):", d.threeBuyNode);
    }

    // ========== Wiring ==========

    function _doWiring() internal {
        // ========== 基础连线 ==========
        // IC -> LiquidityManager
        InteractionContract(d.interactionContract).setLiquidityManager(d.liquidityManager);
        console.log("  -> IC.setLiquidityManager done");

        // IC -> RewardDistributor as rewardReceiver
        InteractionContract(d.interactionContract).setRewardReceiver(d.rewardDistributor);
        console.log("  -> IC.setRewardReceiver done");

        // ⭐ IC -> 授权 BondCore 为 walletOperator（复投需要）
        InteractionContract(d.interactionContract).setWalletOperator(d.bondCore, true);
        console.log("  -> IC.setWalletOperator(BondCore) done");

        // ⭐ IC -> 授权 BondCore 为 authorizedRecorder（复投记账需要）
        InteractionContract(d.interactionContract).setAuthorizedRecorder(d.bondCore, true);
        console.log("  -> IC.setAuthorizedRecorder(BondCore) done");

        // BondPackages -> BondCore
        BondPackages(d.bondPackages).setBondCore(d.bondCore);
        console.log("  -> BondPackages.setBondCore done");

        // ========== BondCore 配置 ==========
        // BondCore -> RewardsController
        BondCore(d.bondCore).setRewardsController(d.onchainRewardsController);
        console.log("  -> BondCore.setRewardsController done");

        // BondCore -> BombPool (order recorder)
        BondCore(d.bondCore).setBombPool(d.bombPool);
        console.log("  -> BondCore.setBombPool done");

        // ⭐ BondCore -> 设置最大活跃债券数
        BondCore(d.bondCore).setMaxActiveBonds(10);
        console.log("  -> BondCore.setMaxActiveBonds(10) done");

        // ⭐ BondCore -> 设置金额限制 (300U - 1000U)
        BondCore(d.bondCore).setBondAmountLimits(300e18, 1000e18);
        console.log("  -> BondCore.setBondAmountLimits done");

        // ========== BondPackages 套餐配置 ==========
        // 套餐0: 10天, 0.6%/天, 非复利, min=300U
        BondPackages(d.bondPackages).setPackage(0, 10, 6e15, false, 300e18);
        // 套餐1: 30天, 1.2%/天, 复利, min=300U
        BondPackages(d.bondPackages).setPackage(1, 30, 12e15, true, 300e18);
        // 套餐2: 60天, 1.4%/天, 复利, min=300U
        BondPackages(d.bondPackages).setPackage(2, 60, 14e15, true, 300e18);
        console.log("  -> BondPackages.setPackage (0,1,2) done");

        // OnchainRewardsController -> BondCore
        OnchainRewardsController(d.onchainRewardsController).setBondCore(d.bondCore);
        console.log("  -> ORC.setBondCore done");

        InteractionContract(d.interactionContract).setBondCore(d.bondCore);
        console.log("  -> IC.setBondCore done");

        // RewardDistributor -> modules
        RewardDistributor(d.rewardDistributor).setReferralReward(d.referralReward);
        RewardDistributor(d.rewardDistributor).setPerformanceReward(d.performanceReward);
        RewardDistributor(d.rewardDistributor).setNodeReward(d.nodeReward);
        RewardDistributor(d.rewardDistributor).setBombPool(d.bombPool);
        console.log("  -> RD.set*Reward done");

        // ⭐ RewardDistributor -> 设置税收接收地址
        RewardDistributor(d.rewardDistributor).setDynamicTaxReceiver(d.treasury);
        console.log("  -> RD.setDynamicTaxReceiver done");

        // ⭐ 注意：LP 接收地址需要在创建 LCV-EPH Pair 后单独设置：
        // RewardDistributor(d.rewardDistributor).setLPReceiver(LCV_EPH_PAIR);

        // ⭐ InteractionContract -> 授权奖励模块为 rewardRecorder（允许调用 UserWallet.recordDappLCV）
        InteractionContract(d.interactionContract).setRewardRecorder(d.nodeReward, true);
        InteractionContract(d.interactionContract).setRewardRecorder(d.referralReward, true);
        InteractionContract(d.interactionContract).setRewardRecorder(d.performanceReward, true);
        InteractionContract(d.interactionContract).setRewardRecorder(d.bombPool, true);
        console.log("  -> IC.setRewardRecorder (NR, RR, PR, BP) done");

        // ⭐ InteractionContract -> 设置 autoRun 配置（确保 computeDay 能执行）
        // setAutoConfig(rrMaxUsers=20, prMaxUsers=20, nrMaxHolders=100, releaseLimit=50, backDays=7)
        InteractionContract(d.interactionContract).setAutoConfig(20, 20, 100, 50, 7);
        console.log("  -> IC.setAutoConfig done");

        // BombPool -> order recorder (BondCore)
        BombPool(d.bombPool).setOrderRecorder(d.bondCore, true);
        console.log("  -> BombPool.setOrderRecorder done");

        // LCV -> tax exempt
        LCVToken(d.lcv).setTaxExempt(d.interactionContract, true);
        LCVToken(d.lcv).setTaxExempt(d.liquidityManager, true);
        LCVToken(d.lcv).setTaxExempt(d.rewardDistributor, true);
        console.log("  -> LCV.setTaxExempt done");

        // ========== NodeManager 配置 ==========
        // NodeManager -> set purchase callers
        NodeManager(d.nodeManager).setPurchaseCaller(d.buyNode, true);
        NodeManager(d.nodeManager).setPurchaseCaller(d.threeBuyNode, true);
        console.log("  -> NodeManager.setPurchaseCaller done");

        // ⭐ NodeManager -> 设置节点配置
        // SMALL (type=0): maxSupply=1000, rewardWeight=1e18
        NodeManager(d.nodeManager).setNodeConfig(0, 1000, 1e18);
        // BIG (type=1): maxSupply=100, rewardWeight=5e18
        NodeManager(d.nodeManager).setNodeConfig(1, 100, 5e18);
        console.log("  -> NodeManager.setNodeConfig done");

        // LCV -> NodeManager for tax distribution
        LCVToken(d.lcv).setNodeManager(d.nodeManager);
        console.log("  -> LCV.setNodeManager done");

        // LCV -> 开启节点税自动分配
        LCVToken(d.lcv).setAutoDistributeNodeTax(true);
        console.log("  -> LCV.setAutoDistributeNodeTax done");

        // NodeManager -> 设置税收调用者为 LCV
        NodeManager(d.nodeManager).setTaxCaller(d.lcv);
        console.log("  -> NodeManager.setTaxCaller done");

        // ⭐ AccountManager -> NodeManager
        AccountManager(d.accountManager).setNodeManager(d.nodeManager);
        console.log("  -> AccountManager.setNodeManager done");

        // ========== BuyNode 配置 ==========
        // ⭐ BuyNode -> 设置节点价格 (Star=1000U, Galaxy=5000U)
        BuyNode(d.buyNode).setNodePrice(1000e18, 5000e18);
        console.log("  -> BuyNode.setNodePrice done");

        // ⭐ BuyNode -> 设置收款地址 (vaults)
        address[] memory vaults = new address[](1);
        vaults[0] = d.treasury;
        BuyNode(d.buyNode).changeVaults(vaults);
        console.log("  -> BuyNode.changeVaults done");

        // ⭐ ThreeBuyNode -> 设置节点价格
        ThreeBuyNode(d.threeBuyNode).setNodePrice(1000e18, 5000e18);
        console.log("  -> ThreeBuyNode.setNodePrice done");

        // ⭐ ThreeBuyNode -> 设置收款地址 (vaults)
        ThreeBuyNode(d.threeBuyNode).changeVaults(vaults);
        console.log("  -> ThreeBuyNode.changeVaults done");

        // ========== MockOracle 配置 (测试网) ==========
        // ⭐ 设置 EPH 价格 = 1 USDT
        MockOracleLCVUSDT(d.oracle).setEPHPriceUSDT(1e18);
        console.log("  -> MockOracle.setEPHPriceUSDT(1e18) done");

        // ⭐ 设置 LCV 价格 = 0.1 USDT
        MockOracleLCVUSDT(d.oracle).setLCVPriceUSDT(0.1e18);
        console.log("  -> MockOracle.setLCVPriceUSDT(0.1e18) done");
    }

    // ========== Output ==========

    function _printAddresses() internal view {
        console.log("");
        console.log("=== Deployed Addresses (Proxy) ===");
        console.log("USDT_TOKEN:", d.usdt);
        console.log("EPH_TOKEN:", d.eph);
        console.log("LCV_TOKEN:", d.lcv);
        console.log("TREASURY:", d.treasury);
        console.log("PRICE_ORACLE:", d.oracle);
        console.log("USER_WALLET_IMPL:", d.userWalletImpl);
        console.log("USER_WALLET_FACTORY:", d.userWalletFactory);
        console.log("ACCOUNT_MANAGER:", d.accountManager);
        console.log("NODE_MANAGER:", d.nodeManager);
        console.log("BOND_PACKAGES:", d.bondPackages);
        console.log("BOND_CORE:", d.bondCore);
        console.log("INTERACTION_CONTRACT:", d.interactionContract);
        console.log("REWARD_DISTRIBUTOR:", d.rewardDistributor);
        console.log("LIQUIDITY_MANAGER:", d.liquidityManager);
        console.log("ONCHAIN_REWARDS_CONTROLLER:", d.onchainRewardsController);
        console.log("REFERRAL_REWARD:", d.referralReward);
        console.log("PERFORMANCE_REWARD:", d.performanceReward);
        console.log("NODE_REWARD:", d.nodeReward);
        console.log("BOMB_POOL:", d.bombPool);
        console.log("BUY_NODE:", d.buyNode);
        console.log("THREE_BUY_NODE:", d.threeBuyNode);
    }

    function _writeDeploymentsJson() internal {
        // 使用 Foundry 的 JSON 序列化功能
        string memory json = "deployments";
        
        vm.serializeAddress(json, "USDT_TOKEN", d.usdt);
        vm.serializeAddress(json, "EPH_TOKEN", d.eph);
        vm.serializeAddress(json, "LCV_TOKEN", d.lcv);
        vm.serializeAddress(json, "TREASURY", d.treasury);
        vm.serializeAddress(json, "PRICE_ORACLE", d.oracle);
        vm.serializeAddress(json, "USER_WALLET_IMPL", d.userWalletImpl);
        vm.serializeAddress(json, "USER_WALLET_FACTORY", d.userWalletFactory);
        vm.serializeAddress(json, "ACCOUNT_MANAGER", d.accountManager);
        vm.serializeAddress(json, "NODE_MANAGER", d.nodeManager);
        vm.serializeAddress(json, "BOND_PACKAGES", d.bondPackages);
        vm.serializeAddress(json, "BOND_CORE", d.bondCore);
        vm.serializeAddress(json, "INTERACTION_CONTRACT", d.interactionContract);
        vm.serializeAddress(json, "REWARD_DISTRIBUTOR", d.rewardDistributor);
        vm.serializeAddress(json, "LIQUIDITY_MANAGER", d.liquidityManager);
        vm.serializeAddress(json, "ONCHAIN_REWARDS_CONTROLLER", d.onchainRewardsController);
        vm.serializeAddress(json, "REFERRAL_REWARD", d.referralReward);
        vm.serializeAddress(json, "PERFORMANCE_REWARD", d.performanceReward);
        vm.serializeAddress(json, "NODE_REWARD", d.nodeReward);
        vm.serializeAddress(json, "BOMB_POOL", d.bombPool);
        vm.serializeAddress(json, "BUY_NODE", d.buyNode);
        vm.serializeAddress(json, "THREE_BUY_NODE", d.threeBuyNode);
        vm.serializeAddress(json, "PANCAKE_V2_ROUTER", PANCAKE_V2_ROUTER);
        vm.serializeAddress(json, "PANCAKE_V2_FACTORY", PANCAKE_V2_FACTORY);
        vm.serializeUint(json, "CHAIN_ID", 97);
        vm.serializeBool(json, "IS_UPGRADEABLE", true);
        string memory finalJson = vm.serializeString(json, "DEPLOYMENT_TIME", vm.toString(block.timestamp));
        
        // 尝试写入 JSON 文件，失败也不会 revert 整个脚本
        try vm.writeJson(finalJson, "./deployments.bsc_testnet.json") {
            console.log("");
            console.log("Saved: ./deployments.bsc_testnet.json");
        } catch {
            console.log("");
            console.log("Note: Could not write JSON file (sandbox restriction). Please copy addresses from console output.");
        }
    }
}

