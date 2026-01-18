// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";
import {MockERC20} from "../../test/mocks/MockERC20.sol";

/**
 * @notice 债券领取冒烟脚本（配合 BondSmoke 使用）
 *
 * 使用方式：
 * 1) 先跑 BondSmoke 部署 + createBond，拿到 BondCore/AccountManager/EPH 地址与 bondId
 * 2) 用 cast 在 anvil 上推进时间（至少 1 天）
 * 3) 设置环境变量并运行本脚本领取：
 *
 * 示例：
 * BOND_CORE=0x... ACCOUNT_MANAGER=0x... EPH=0x... BOND_ID=1 \
 *   forge script script/smoke/BondClaimSmoke.s.sol:BondClaimSmoke --rpc-url http://127.0.0.1:8545 --broadcast -vv
 */
contract BondClaimSmoke is Script {
    uint256 internal constant PK1 =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    address internal constant A1 = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;

    function run() external {
        address bondCoreAddr = vm.envAddress("BOND_CORE");
        address amAddr = vm.envAddress("ACCOUNT_MANAGER");
        address ephAddr = vm.envAddress("EPH");
        uint256 bondId = vm.envUint("BOND_ID");

        BondCore core = BondCore(bondCoreAddr);
        AccountManager am = AccountManager(amAddr);
        MockERC20 eph = MockERC20(ephAddr);

        address wallet = am.getWallet(A1);
        console.log("user:", A1);
        console.log("wallet:", wallet);
        console.log("wallet EPH before:", eph.balanceOf(wallet));

        vm.startBroadcast(PK1);
        core.claimPrincipal(bondId);
        core.claimInterest(bondId);
        vm.stopBroadcast();

        console.log("wallet EPH after :", eph.balanceOf(wallet));
    }
}


