// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";
import {MockPancakeV2PairFull} from "../../test/mocks/MockPancakeV2PairFull.sol";
import {MockPancakeV2Router} from "../../test/mocks/MockPancakeV2Router.sol";
import {EPHToken} from "../../src/tokens/EPHToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

/**
 * @notice 本地（Anvil）部署 deploy scripts 所需的“外部依赖”：
 * - EPH_TOKEN / LCV_TOKEN / PRICE_ORACLE / LCV_EPH_PAIR / PANCAKE_V2_ROUTER
 *
 * ✅ 目的：给 `script/deploy/05_DeployFull_Bond_B2.s.sol` 提供 env 地址输入，
 * 从而验证 deploy scripts 的“环境变量绑定 + setXXX 配置流程”在本地可复现。
 *
 * 输出：写入 `./testdata/deploy_local_deps.json`
 *
 * 环境变量：
 * - PRIVATE_KEY（必填）：部署者私钥（本地建议用 anvil 默认 0xac...）
 */
contract DeployLocalDepsAnvil is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address owner = vm.addr(pk);

        vm.startBroadcast(pk);

        // 用“真实 Token”而不是 mock：
        // - 05/04 部署脚本会调用 LCVToken.setTaxExempt/setPair/setTaxReceivers
        // - 如果用不带这些接口的 mock，会在广播时交易直接 revert，导致部署脚本失败
        EPHToken eph = new EPHToken();
        eph.initialize(owner, owner);
        // LCVToken（升级版）：initialize + 可选 setInteractionContract（这里先给 dummy，后续 deploy 脚本会设置真实 IC）
        LCVToken lcv = new LCVToken();
        lcv.initialize(owner, owner);
        lcv.setInteractionContract(owner);
        MockOracleLCVUSDT oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18); // 1U -> 1EPH
        oracle.setLCVPriceUSDT(1e18); // 1U -> 1LCV

        // Pair / Router（token0=EPH, token1=LCV，保持与 smoke 脚本一致）
        MockPancakeV2PairFull pair = new MockPancakeV2PairFull(address(eph), address(lcv));
        MockPancakeV2Router router = new MockPancakeV2Router(address(pair));

        // seed 一点流动性（用于后续可选的 swap/撤LP 验收）
        // EPHToken 初始铸币给 owner；直接转给 pair
        eph.transfer(address(pair), 100_000e18);
        // LCVToken 初始铸币给 liquidityReceiver(owner)；直接转给 pair
        lcv.transfer(address(pair), 100_000e18);
        pair.sync();

        // ✅ 注意：不要在这里 setPair
        // 因为 `LCVToken.setPair` 只能设置一次；我们要把“setPair”留给 05/04 部署脚本去验证。
        // 这里仅设置税接收者 + taxExempt，避免后续脚本里（可选）涉及 pair 的转账被扣税。
        lcv.setTaxReceivers(owner, owner);
        lcv.setTaxExempt(owner, true);

        vm.stopBroadcast();

        console.log("=== Local Deps (Anvil) ===");
        console.log("EPH_TOKEN:", address(eph));
        console.log("LCV_TOKEN:", address(lcv));
        console.log("PRICE_ORACLE:", address(oracle));
        console.log("LCV_EPH_PAIR:", address(pair));
        console.log("PANCAKE_V2_ROUTER:", address(router));

        string memory obj = "d";
        vm.serializeAddress(obj, "EPH_TOKEN", address(eph));
        vm.serializeAddress(obj, "LCV_TOKEN", address(lcv));
        vm.serializeAddress(obj, "PRICE_ORACLE", address(oracle));
        vm.serializeAddress(obj, "LCV_EPH_PAIR", address(pair));
        string memory out = vm.serializeAddress(obj, "PANCAKE_V2_ROUTER", address(router));
        vm.writeJson(out, "./testdata/deploy_local_deps.json");
        console.log("Saved ./testdata/deploy_local_deps.json");
    }
}


