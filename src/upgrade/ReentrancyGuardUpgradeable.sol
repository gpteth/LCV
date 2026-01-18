// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";

/**
 * @title ReentrancyGuardUpgradeable
 * @notice 可升级版本的“防重入”保护（与 OpenZeppelin 的 ReentrancyGuard 思路一致）
 *
 * 初学者解释：
 * - “重入攻击”就是：一个外部调用还没结束，攻击者又“插队”调用同一个函数，导致状态被重复修改。
 * - 这个 guard 用一个状态锁 `_status` 做“门禁”：门一旦关上，第二次进来就会被拒绝。
 *
 * 为什么要自己写？
 * - 你项目里用的 openzeppelin-upgradeable 版本里没有自带 ReentrancyGuardUpgradeable，
 *   但我们又想保持合约是 UUPS 可升级的（constructor 不会在代理中执行）。
 */
abstract contract ReentrancyGuardUpgradeable is Initializable {
    uint256 private constant _NOT_ENTERED = 1;
    uint256 private constant _ENTERED = 2;

    uint256 private _status;

    function __ReentrancyGuard_init() internal onlyInitializing {
        _status = _NOT_ENTERED;
    }

    modifier nonReentrant() {
        require(_status != _ENTERED, "ReentrancyGuard: reentrant call");
        _status = _ENTERED;
        _;
        _status = _NOT_ENTERED;
    }

    uint256[49] private __gap;
}


