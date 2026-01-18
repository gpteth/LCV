// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @notice 测试用 LiquidityManager：用于模拟“撤LP兜底”提供 LCV
 * - withdrawLCVForRewards(amountNeeded)：从本合约余额转给调用者（InteractionContract）
 */
contract MockLiquidityManager {
    using SafeERC20 for IERC20;

    address public immutable LCV;
    address public immutable EPH;
    address public immutable treasury;

    constructor(address lcv, address eph, address treasury_) {
        LCV = lcv;
        EPH = eph;
        treasury = treasury_;
    }

    function withdrawLCVForRewards(uint256 amountNeeded) external returns (uint256 lcvProvided, uint256 ephToTreasury) {
        uint256 bal = IERC20(LCV).balanceOf(address(this));
        lcvProvided = bal < amountNeeded ? bal : amountNeeded;
        if (lcvProvided > 0) {
            IERC20(LCV).safeTransfer(msg.sender, lcvProvided);
        }

        // 可选：模拟撤LP得到 EPH 进入国库（这里把本合约持有的 EPH 全转给 treasury）
        uint256 ephBal = IERC20(EPH).balanceOf(address(this));
        if (ephBal > 0) {
            IERC20(EPH).safeTransfer(treasury, ephBal);
            ephToTreasury = ephBal;
        }
    }
}


