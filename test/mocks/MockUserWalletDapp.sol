// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice B2 测试用 Mock UserWallet：只实现 user() + recordDappLCV()
 */
contract MockUserWalletDapp {
    address public user;
    uint256 public lastRecordedAmountLCV;
    uint256 public lastRecordedCostBasisU;

    constructor(address u) {
        user = u;
    }

    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external {
        lastRecordedAmountLCV = amountLCV;
        lastRecordedCostBasisU = costBasisU;
    }
}


