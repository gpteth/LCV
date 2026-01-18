// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";

/**
 * @notice 在测试网 / fork 上部署一个“简单 Oracle”（MockOracleLCVUSDT）
 *
 * 适用场景：
 * - 你要在 BSC Testnet 或 Anvil fork 上快速联调，不想依赖 v3 pool / TWAP
 * - 只需要满足合约调用接口：getLCVPriceUSDT / getEPHAmountForU
 *
 * 环境变量：
 * - PRIVATE_KEY（必填）：部署者私钥
 * - EPH_PRICE_U（可选，默认 1e18）：1 EPH = ? U
 * - LCV_PRICE_U（可选，默认 1e18）：1 LCV = ? U
 *
 * 输出：写入 `./testdata/deploy_mock_oracle.json`
 */
contract DeployMockOracleLCVUSDT is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        uint256 ephPriceU = vm.envOr("EPH_PRICE_U", uint256(1e18));
        uint256 lcvPriceU = vm.envOr("LCV_PRICE_U", uint256(1e18));

        vm.startBroadcast(pk);
        MockOracleLCVUSDT oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(ephPriceU);
        oracle.setLCVPriceUSDT(lcvPriceU);
        vm.stopBroadcast();

        console.log("MockOracleLCVUSDT:", address(oracle));
        console.log("EPH_PRICE_U:", ephPriceU);
        console.log("LCV_PRICE_U:", lcvPriceU);

        string memory obj = "o";
        vm.serializeAddress(obj, "PRICE_ORACLE", address(oracle));
        vm.serializeUint(obj, "EPH_PRICE_U", ephPriceU);
        string memory out = vm.serializeUint(obj, "LCV_PRICE_U", lcvPriceU);
        vm.writeJson(out, "./testdata/deploy_mock_oracle.json");
        console.log("Saved ./testdata/deploy_mock_oracle.json");
    }
}



