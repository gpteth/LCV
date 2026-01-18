// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice 测试用 InteractionContract（最小实现）
 * 用途：
 * - 提供 rewardReceiver() 供 UserWallet.recordDappLCV 做权限校验
 * - 提供 executeSellForWallet(...) 供 UserWallet.sellLCV 调用（这里不实现真实卖出逻辑）
 */
contract MockInteractionContract {
    address public rewardReceiver;
    mapping(address => bool) public rewardRecorders;

    event ExecuteSellCalled(address indexed user, uint256 sellAmount, uint256 otherUsed, uint256 dappUsed);

    constructor(address rr) {
        rewardReceiver = rr;
    }

    function setRewardReceiver(address rr) external {
        rewardReceiver = rr;
    }

    function setRewardRecorder(address recorder, bool enabled) external {
        rewardRecorders[recorder] = enabled;
    }

    function executeSellForWallet(address user, uint256 sellAmount, uint256 otherUsed, uint256 dappUsed) external {
        emit ExecuteSellCalled(user, sellAmount, otherUsed, dappUsed);
    }
}


