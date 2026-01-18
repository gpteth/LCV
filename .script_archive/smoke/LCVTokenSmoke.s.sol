// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../../src/tokens/LCVToken.sol";

/**
 * @notice Milestone 1: LCVToken anvil 烟雾测试脚本
 *
 * 使用方式（本地 anvil 默认 31337）：
 * FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/smoke/LCVTokenSmoke.s.sol:LCVTokenSmoke \
 *   --rpc-url http://127.0.0.1:8545 \
 *   --broadcast -vv
 *
 * 说明：
 * - 使用 anvil 默认账户：
 *   A0(部署/owner/liquidityReceiver) = 0xf39f...
 *   A1(interactionContract)        = 0x7099...
 *   A2(pair EOA)                   = 0x3c44...
 *   A3(bigNode)                    = 0x90f7...
 *   A4(smallNode)                  = 0x15d3...
 *   A5(taxExempt buyer)            = 0x9965...
 *   A6(normal user, 非免税)         = 0x976e...
 */
contract LCVTokenSmoke is Script {
    // anvil 默认私钥（已公开的本地测试私钥，仅用于本地 smoke）
    uint256 internal constant PK0 =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant PK1 =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    uint256 internal constant PK2 =
        0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a;
    uint256 internal constant PK6 =
        0x92db14e403b83dfe3df233f83dfa3a0d7096f21ca9b0d6d6b8d88b2b4ec1564e;

    address internal constant A0 = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    address internal constant A1 = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;
    address internal constant A2 = 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC;
    address internal constant A3 = 0x90F79bf6EB2c4f870365E785982E1f101E93b906;
    address internal constant A4 = 0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65;
    address internal constant A5 = 0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc;
    address internal constant A6 = 0x976EA74026E726554dB657fA54763abd0C3a0aa9;

    uint256 internal constant ONE = 1e18;

    function run() external {
        console.log("=== LCVToken Smoke Test (anvil) ===");

        // 1) 部署（owner=A0），并且把 liquidityReceiver 设为 A0，interactionContract 设为 A1
        vm.startBroadcast(PK0);
        LCVToken lcv = new LCVToken();
        lcv.initialize(A0, A0);
        lcv.setInteractionContract(A1);
        console.log("LCVToken deployed:", address(lcv));

        // 2) 设置税收接收地址
        lcv.setTaxReceivers(A3, A4);
        console.log("Tax receivers set. bigNode:", A3, "smallNode:", A4);

        // 3) 在 setPair 之前，先给 A2(pair) 转 1000 LCV（此时 pair 还没设置，不触发卖税）
        lcv.transfer(A2, 1000 * ONE);
        console.log("Seeded pair (before setPair): 1000 LCV");

        // 4) 设置 pair
        lcv.setPair(A2);
        console.log("Pair set:", A2);

        // 5) taxExempt：买卖/转账都免税（方案B：删除 whitelist）
        lcv.setTaxExempt(A5, true);
        console.log("taxExempt set for A5:", A5);

        vm.stopBroadcast();

        // 6) buyEnabled 仍为 false：pair(A2) -> taxExempt(A5) 转 100 LCV（应成功且无税）
        vm.startBroadcast(PK2);
        lcv.transfer(A5, 100 * ONE);
        vm.stopBroadcast();
        console.log("Buy (pair->taxExempt) done: 100 LCV (should be tax-free, buyEnabled=false)");

        // 7) 打开 buyEnabled=true，并从 pair(A2) -> A6(普通用户) 转 100 LCV（应扣 3%：1.5/1.5）
        vm.startBroadcast(PK0);
        lcv.setBuyEnabled(true);
        vm.stopBroadcast();
        console.log("buyEnabled set to true");

        vm.startBroadcast(PK2);
        lcv.transfer(A6, 100 * ONE);
        vm.stopBroadcast();
        console.log("Buy (pair->A6 normal user) done: 100 LCV (should tax 3%)");

        // 8) A6 卖出其买入后实际到账的 97 LCV 给 pair(A2)（应扣 23%：1.5/1.5/20 + 剩余给 pair）
        vm.startBroadcast(PK6);
        lcv.transfer(A2, 97 * ONE);
        vm.stopBroadcast();
        console.log("Sell (A6->pair) done: 97 LCV (should tax 23%)");

        // 9) 读余额验证
        console.log("--- Balances ---");
        console.log("pair(A2):", lcv.balanceOf(A2));
        console.log("bigNode(A3):", lcv.balanceOf(A3));
        console.log("smallNode(A4):", lcv.balanceOf(A4));
        console.log("burn:", lcv.balanceOf(lcv.BURN_ADDRESS()));
        console.log("taxExempt(A5):", lcv.balanceOf(A5));
        console.log("interaction(A1):", lcv.balanceOf(A1));
        console.log("normal user(A6):", lcv.balanceOf(A6));

        console.log("=== Smoke Test End ===");
    }
}


