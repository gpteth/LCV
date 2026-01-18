// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {LiquidityManager} from "../../src/liquidity/LiquidityManager.sol";

interface IInteractionForDeploy {
    function setLiquidityManager(address m) external;
}

interface ILCVTokenForDeploy {
    function setTaxExempt(address account, bool status) external;
}

/**
 * @notice 部署 LiquidityManager（Router 撤LP版）
 *
 * 用法（示例）：
 * FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/deploy/03_DeployLiquidityManager.s.sol:DeployLiquidityManager \
 *   --rpc-url <RPC_URL> --broadcast -vv
 *
 * 需要环境变量（建议用 .env 管理）：
 * - OWNER：LiquidityManager 的 owner（建议多签/Timelock）
 * - EPH：EPH token 地址
 * - LCV：LCV token 地址
 * - TREASURY：国库地址
 * - INTERACTION：InteractionContract 地址（作为唯一调用者）
 * - PAIR：LCV-EPH Pancake v2 Pair 地址（也是 LP token 地址）
 * 可选：
 * - PANCAKE_V2_ROUTER：Router 地址（BSC 主网默认 0x10ED...）
 * - SLIPPAGE_BPS：撤LP滑点保护（默认 300 = 3%）
 *
 * 逻辑：
 * - 部署 LiquidityManager
 * - 设置 slippageBps
 * - （可选）尝试绑定到 InteractionContract.setLiquidityManager（如果 owner 有权限）
 */
contract DeployLiquidityManager is Script {
    address internal constant PANCAKE_V2_ROUTER_BSC = 0x10ED43C718714eb63d5aA57B78B54704E256024E;

    function run() external {
        address owner_ = vm.envAddress("OWNER");
        address eph = vm.envAddress("EPH");
        address lcv = vm.envAddress("LCV");
        address treasury = vm.envAddress("TREASURY");
        address interaction = vm.envAddress("INTERACTION");
        address pair = vm.envAddress("PAIR");

        address router = vm.envOr("PANCAKE_V2_ROUTER", PANCAKE_V2_ROUTER_BSC);
        uint256 slippageBps = vm.envOr("SLIPPAGE_BPS", uint256(300));

        vm.startBroadcast();

        LiquidityManager lm = new LiquidityManager();
        lm.initialize(owner_, lcv, eph, treasury, interaction, router, pair);

        // 配置滑点保护
        if (slippageBps != 300) {
            lm.setSlippageBps(slippageBps);
        }

        // 尝试绑定到 InteractionContract（如果当前广播地址有权限）
        // 注意：如果你用多签作为 Interaction 的 owner，这一步应该由多签单独执行。
        try IInteractionForDeploy(interaction).setLiquidityManager(address(lm)) {} catch {}

        // 关键（生产建议）：把 LiquidityManager 加入 LCVToken.taxExempt
        // 原因：撤LP时 Pair -> LiquidityManager 的 LCV 转账不应触发买税，否则实际收到会比预估少，可能导致兑付失败。
        try ILCVTokenForDeploy(lcv).setTaxExempt(address(lm), true) {} catch {}

        console.log("LiquidityManager:", address(lm));
        console.log("router:", router);
        console.log("pair:", pair);
        console.log("slippageBps:", lm.slippageBps());

        vm.stopBroadcast();
    }
}


