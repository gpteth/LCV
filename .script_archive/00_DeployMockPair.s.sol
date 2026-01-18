// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {MockPancakeV2PairFull} from "../../test/mocks/MockPancakeV2PairFull.sol";

/**
 * @notice 部署 Mock Pair（用于测试，不依赖真实池子）
 *
 * 适用场景：
 * - 在 BSC Testnet 上快速部署，不想等待创建真实池子
 * - 用于 Full B2 部署的临时 Pair 地址
 *
 * 环境变量：
 * - PRIVATE_KEY（必填）：部署者私钥
 * - LCV_TOKEN（必填）：LCV Token 地址
 * - EPH_TOKEN（必填）：EPH Token 地址
 *
 * 输出：写入 `./testdata/deploy_mock_pair.json`
 */
contract DeployMockPair is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address lcv = vm.envAddress("LCV_TOKEN");
        address eph = vm.envAddress("EPH_TOKEN");

        vm.startBroadcast(pk);
        
        // 确定 token0 和 token1（按地址排序）
        address token0 = lcv < eph ? lcv : eph;
        address token1 = lcv < eph ? eph : lcv;
        
        MockPancakeV2PairFull pair = new MockPancakeV2PairFull(token0, token1);
        
        vm.stopBroadcast();

        console.log("MockPair deployed:", address(pair));
        console.log("token0:", token0);
        console.log("token1:", token1);

        string memory obj = "p";
        vm.serializeAddress(obj, "LCV_EPH_PAIR", address(pair));
        vm.serializeAddress(obj, "token0", token0);
        string memory out = vm.serializeAddress(obj, "token1", token1);
        vm.writeJson(out, "./testdata/deploy_mock_pair.json");
        console.log("Saved ./testdata/deploy_mock_pair.json");
    }
}

