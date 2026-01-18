// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

contract MockBondCoreActiveU {
    mapping(address => uint256) public activeTotalU;

    function setActiveTotalU(address user, uint256 amountU) external {
        activeTotalU[user] = amountU;
    }
}


