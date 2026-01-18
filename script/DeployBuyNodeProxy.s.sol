// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {BuyNode} from "../src/node/BuyNode.sol";

contract DeployBuyNodeProxy is Script {
    function run() external {
        // BuyNode 实现地址
        address buyNodeImpl = 0xfF346e967a8Bc358dd86Ad1415651d14fB472BAa;
        
        // 初始化参数
        address owner = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
        address usdt = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
        address accountManager = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
        address nodeManager = 0x98670CF7C677bd7346C0Cb8f0d67CB8d4a7eD57F;
        address router = 0xD99D1c33F9fC3444f8101754aBC46c52416550D1;
        
        vm.startBroadcast();
        
        // 编码初始化调用
        bytes memory initData = abi.encodeWithSelector(
            BuyNode.initialize.selector,
            owner,
            usdt,
            accountManager,
            nodeManager,
            router
        );
        
        // 部署代理
        ERC1967Proxy proxy = new ERC1967Proxy(buyNodeImpl, initData);
        
        console.log("BuyNode Proxy deployed at:", address(proxy));
        
        vm.stopBroadcast();
    }
}

