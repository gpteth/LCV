// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title MockLCVTokenForIC
 * @notice Anvil 演示用的 LCV Mock：
 * - 作为 ERC20 可 mint
 * - 提供 InteractionContract 需要的最小 view 接口：pair/bigNodeTaxReceiver/smallNodeTaxReceiver/nodeManager/BURN_ADDRESS
 *
 * 目的：解决 “LCVToken 与 InteractionContract 构造参数互相依赖” 的部署循环问题。
 * 这个 mock 不实现税逻辑，只用于 smoke 演示脚本。
 */
contract MockLCVTokenForIC is ERC20, Ownable {
    address public pair;
    address public bigNodeTaxReceiver;
    address public smallNodeTaxReceiver;
    address public nodeManager;
    address public immutable BURN_ADDRESS;

    constructor(address owner_) ERC20("LCV Token", "LCV") Ownable(owner_) {
        // 约定一个固定黑洞地址（测试用）
        BURN_ADDRESS = address(0x000000000000000000000000000000000000dEaD);
    }

    function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    function setPair(address p) external onlyOwner {
        pair = p;
    }

    function setTaxReceivers(address big, address small) external onlyOwner {
        bigNodeTaxReceiver = big;
        smallNodeTaxReceiver = small;
    }

    function setNodeManager(address nm) external onlyOwner {
        nodeManager = nm;
    }
}


