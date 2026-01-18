// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {NodeManager} from "../../src/node/NodeManager.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {BuyNode} from "../../src/node/BuyNode.sol";
import {ThreeBuyNode} from "../../src/node/ThreeBuyNode.sol";

import {MockERC20} from "../../test/mocks/MockERC20.sol";
import {MockInteractionContract} from "../../test/mocks/MockInteractionContract.sol";
import {MockRouterLike} from "../../test/mocks/MockRouterLike.sol";
import {MockDeBoxShares} from "../../test/mocks/MockDeBoxShares.sol";

/**
 * @notice Milestone3: NodeManager 本地 anvil 冒烟脚本（部署 + 同步节点 + 触发税 + claim）
 *
 * 使用方式（本地 anvil 默认 31337）：
 * BSCSCAN_API_KEY=dummy FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/smoke/NodeManagerSmoke.s.sol:NodeManagerSmoke \
 *   --rpc-url http://127.0.0.1:8545 \
 *   --broadcast -vv
 *
 * 说明：
 * - 你确认要同时保留两条链路：
 *   - 1B：BuyNode（USDT + Router 兑换 + vault 轮询收款）链上购买
 *   - 2A：ThreeBuyNode（string orderId）第三方同步（不发生链上扣款）
 * - 然后演示：LCVToken 的买税 3%（1.5%+1.5%）进入 NodeManager，并自动 distribute；
 *   最后用户 claimRewards 到自己的 UserWallet。
 *
 * anvil 默认账户：
 * A0(部署/owner) = 0xf39f...
 * A1(user1)     = 0x7099...
 * A2(pair+operator) = 0x3c44...
 * A3(bigNodeLegacy) = 0x90f7...
 * A4(smallNodeLegacy)= 0x15d3...
 */
contract NodeManagerSmoke is Script {
    // anvil 默认私钥（本地测试用）
    uint256 internal constant PK0 =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant PK1 =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    uint256 internal constant PK2 =
        0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a;

    address internal constant A0 = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    address internal constant A1 = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;
    address internal constant A2 = 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC;
    address internal constant A3 = 0x90F79bf6EB2c4f870365E785982E1f101E93b906;
    address internal constant A4 = 0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65;

    uint256 internal constant ONE = 1e18;

    function run() external {
        console.log("=== NodeManager Smoke Test (anvil) ===");

        // 1) 部署一套最小系统（用 A0 部署）
        vm.startBroadcast(PK0);

        // mock EPH（仅用于 UserWalletFactory 体系）
        MockERC20 eph = new MockERC20("EPH", "EPH");
        // mock USDT/WBNB/Router（用于 BuyNode 1B）
        MockERC20 usdt = new MockERC20("USDT", "USDT");
        MockERC20 wbnb = new MockERC20("WBNB", "WBNB");
        MockRouterLike router = new MockRouterLike(address(wbnb));
        MockDeBoxShares deBoxShares = new MockDeBoxShares();

        // mock Interaction（LCVToken 构造需要 interactionContract 地址；这里用占位 mock）
        MockInteractionContract mockIC = new MockInteractionContract(A0);

        // 部署 LCVToken（liquidityReceiver=A0，interaction=mockIC）
        LCVToken lcv = new LCVToken();
        lcv.initialize(A0, A0);
        lcv.setInteractionContract(address(mockIC));

        // 部署 wallet 系统
        UserWallet impl = new UserWallet();
        UserWalletFactory factory = new UserWalletFactory();
        factory.initialize(A0, address(impl), address(eph), address(lcv), address(mockIC));
        AccountManager am = new AccountManager();
        am.initialize(A0, address(factory));

        // 部署 NodeManager（treasury 这里用 A0 占位）
        NodeManager nm = new NodeManager();
        nm.initialize(A0, address(am), address(lcv));

        // 绑定：AccountManager 需要知道 NodeManager（用于“有节点等级最低 V1”规则）
        am.setNodeManager(address(nm));

        // 配置 NodeManager
        nm.setNodeConfig(uint8(NodeManager.NodeType.SMALL), 10_000, 1);
        nm.setNodeConfig(uint8(NodeManager.NodeType.BIG), 1000, 10);
        nm.setTaxCaller(address(lcv)); // LCVToken 自动回调 distributeRewards

        // 部署 BuyNode（链上 USDT 购买入口）
        BuyNode bn = new BuyNode();
        bn.initialize(A0, address(usdt), address(am), address(nm), address(router));
        address[] memory vaults = new address[](2);
        vaults[0] = A3;
        vaults[1] = A4;
        bn.changeVaults(vaults);
        nm.setPurchaseCaller(address(bn), true);

        // 部署 ThreeBuyNode（第三方购买入口：95%→vaults，5%→DeBox-Shares）
        ThreeBuyNode tbn = new ThreeBuyNode();
        tbn.initialize(A0, address(am), address(nm), address(usdt), address(router), address(deBoxShares));
        tbn.changeVaults(vaults);
        nm.setPurchaseCaller(address(tbn), true);

        console.log("EPH(mock):", address(eph));
        console.log("USDT(mock):", address(usdt));
        console.log("WBNB(mock):", address(wbnb));
        console.log("Router(mock):", address(router));
        console.log("LCVToken:", address(lcv));
        console.log("UserWallet impl:", address(impl));
        console.log("UserWalletFactory:", address(factory));
        console.log("AccountManager:", address(am));
        console.log("NodeManager:", address(nm));
        console.log("BuyNode:", address(bn));
        console.log("ThreeBuyNode:", address(tbn));
        console.log("DeBoxShares(mock):", address(deBoxShares));

        // 2) 配置 LCVToken（pair + taxReceivers + nodeManager + autoDistribute）
        // 注意：给 pair 预置 LCV 必须在 setPair 之前，否则会被当成卖出扣税
        lcv.transfer(A2, 10_000 * ONE);
        lcv.setTaxReceivers(A3, A4); // 旧的 receiver 仍设置（向后兼容）
        lcv.setPair(A2); // 用 A2 EOA 充当 pair（便于脚本转账）
        lcv.setBuyEnabled(true);
        lcv.setNodeManager(address(nm));
        lcv.setAutoDistributeNodeTax(true);

        // 让 Router 有足够的输出币（MockRouterLike 需要）
        wbnb.mint(address(router), 1_000_000 * ONE);
        usdt.mint(address(router), 1_000_000 * ONE);

        // 给 user1 一些 USDT，用于 BuyNode 购买
        usdt.mint(A1, 100_000 * ONE);

        vm.stopBroadcast();

        // 3) user1 注册（自动创建 UserWallet）
        vm.startBroadcast(PK1);
        address wallet1 = am.register(address(0));
        vm.stopBroadcast();

        console.log("user1:", A1);
        console.log("user1 wallet:", wallet1);

        // 4) 1B：链上购买（USDT + Router + vault 轮询收款）
        vm.startBroadcast(PK1);
        usdt.approve(address(bn), type(uint256).max);
        bn.buyNode(1, 1); // 1=star(小节点) 1份
        vm.stopBroadcast();

        console.log("user1 level after BuyNode purchase (expect >= V1=1):", am.getLevel(A1));

        // 5) 第三方购买：95%→vaults，5%→DeBox-Shares
        vm.startBroadcast(PK1);
        usdt.approve(address(tbn), type(uint256).max);
        tbn.buyNode(1, 1);
        vm.stopBroadcast();

        console.log("user1 level after ThreeBuyNode purchase (expect >= V1=1):", am.getLevel(A1));

        // 6) 触发一次“买入”（pair -> buyer）：产生 3% 买税（1.5%+1.5%），进入 NodeManager 并自动 distribute
        address buyer = makeAddr("buyer");
        vm.startBroadcast(PK2);
        lcv.transfer(buyer, 1000 * ONE);
        vm.stopBroadcast();

        console.log("NodeManager LCV balance (tax accumulated):", lcv.balanceOf(address(nm)));
        console.log("pendingRewards(user1):", nm.pendingRewards(A1));

        // 7) user1 领取奖励：LCV 转到 UserWallet
        vm.startBroadcast(PK1);
        nm.claimRewards();
        vm.stopBroadcast();

        console.log("wallet1 LCV balance after claim:", lcv.balanceOf(wallet1));
        console.log("pendingRewards(user1) after claim:", nm.pendingRewards(A1));

        console.log("=== Smoke Test End ===");
    }
}


