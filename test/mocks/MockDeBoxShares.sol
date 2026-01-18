// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title MockDeBoxShares
 * @notice 测试用 DeBox-Shares：
 * - donationToShares(token, amount)：把 token 从 msg.sender 拉到本合约（模拟“5% 打到第三方地址”）
 */
contract MockDeBoxShares {
    using SafeERC20 for IERC20;

    function donationToShares(address token, uint256 amount) external {
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
    }
}


