// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "../upgrade/ReentrancyGuardUpgradeable.sol";

interface IPancakeV2PairLikeLM {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
}

/**
 * @title LiquidityManager
 * @notice 流动性管理器（最小可用版）
 *
 * 你当前项目里，InteractionContract 在日兑付时的兜底逻辑是：
 * - 如果买到的 LCV 不够发奖 → 先用 InteractionContract 自己预存的 LCV 补
 * - 还不够 → 调用 LiquidityManager.withdrawLCVForRewards() 再补
 *
 * 这个“最小版”先实现最关键的能力：
 * - LiquidityManager 自己持有一些 LCV 作为“应急储备”
 * - InteractionContract 需要时，拉走（transfer）一定数量的 LCV
 * - 可选：把 LiquidityManager 手上的 EPH 一并打到 Treasury（模拟“撤LP拿到 EPH 进国库”）
 *
 * ⚠️ 后续要做真正的“撤 LP（remove liquidity）”，可以在此合约继续扩展：
 * - 持有 LP token
 * - 调 Router/Pairs 做 removeLiquidity
 * - 拿到的 LCV 转给 InteractionContract，EPH 转给 Treasury
 */
contract LiquidityManager is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;
    using Math for uint256;

    address public LCV;
    address public EPH;

    address public treasury;
    address public interactionContract;
    address public router; // Pancake v2 Router
    address public pair;   // Pancake v2 Pair (also LP token address)

    /// @notice 撤LP滑点保护（bps，默认 300 = 3%）
    uint256 public slippageBps;

    event TreasurySet(address indexed treasury);
    event InteractionContractSet(address indexed interaction);
    event RouterSet(address indexed router);
    event PairSet(address indexed pair);
    event SlippageBpsSet(uint256 bps);
    event WithdrawLCVForRewards(address indexed caller, uint256 amountNeeded, uint256 lcvProvided, uint256 ephToTreasury);

    modifier onlyInteraction() {
        require(msg.sender == interactionContract, "LM: not interaction");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address lcv,
        address eph,
        address treasury_,
        address interaction_,
        address router_,
        address pair_
    ) external initializer {
        require(owner_ != address(0), "LM: zero owner");
        require(lcv != address(0), "LM: zero LCV");
        require(eph != address(0), "LM: zero EPH");
        require(treasury_ != address(0), "LM: zero treasury");
        require(interaction_ != address(0), "LM: zero interaction");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcv;
        EPH = eph;
        treasury = treasury_;
        interactionContract = interaction_;
        router = router_;
        pair = pair_;

        slippageBps = 300;

        // 预先给 router 授权使用 LP token（pair）
        if (router_ != address(0) && pair_ != address(0)) {
            IERC20(pair_).approve(router_, type(uint256).max);
        }
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function setTreasury(address t) external onlyOwner {
        require(t != address(0), "LM: zero treasury");
        treasury = t;
        emit TreasurySet(t);
    }

    function setInteractionContract(address ic) external onlyOwner {
        require(ic != address(0), "LM: zero interaction");
        interactionContract = ic;
        emit InteractionContractSet(ic);
    }

    function setRouter(address r) external onlyOwner {
        router = r;
        emit RouterSet(r);
        // 如果 pair 已设置，补充授权
        if (r != address(0) && pair != address(0)) {
            IERC20(pair).approve(r, type(uint256).max);
        }
    }

    function setPair(address p) external onlyOwner {
        pair = p;
        emit PairSet(p);
        // 如果 router 已设置，补充授权
        if (router != address(0) && p != address(0)) {
            IERC20(p).approve(router, type(uint256).max);
        }
    }

    function setSlippageBps(uint256 bps) external onlyOwner {
        require(bps <= 2000, "LM: slippage too big"); // 最多 20%
        slippageBps = bps;
        emit SlippageBpsSet(bps);
    }

    /**
     * @notice 给日兑付兜底：提供 LCV 给 InteractionContract
     * @param amountNeeded 还缺多少 LCV
     * @return lcvProvided 实际提供的 LCV（可能小于 amountNeeded）
     * @return ephToTreasury 可选：本合约持有的 EPH 转给 treasury 的数量
     */
    function withdrawLCVForRewards(uint256 amountNeeded)
        external
        onlyInteraction
        nonReentrant
        returns (uint256 lcvProvided, uint256 ephToTreasury)
    {
        require(amountNeeded > 0, "LM: zero needed");

        // 1) 先用本合约现有的 LCV 储备；不够再“撤到够补发为止”
        uint256 lcvBal = IERC20(LCV).balanceOf(address(this));
        if (lcvBal < amountNeeded) {
            uint256 remaining = amountNeeded - lcvBal;
            // 为了防止极端情况下无限循环，这里最多尝试 3 次（通常 1 次就够）
            for (uint256 i = 0; i < 3 && remaining > 0; i++) {
                bool did = _tryRemoveLiquidity(remaining);
                if (!did) break;
                lcvBal = IERC20(LCV).balanceOf(address(this));
                if (lcvBal >= amountNeeded) break;
                remaining = amountNeeded - lcvBal;
            }
        }

        lcvProvided = lcvBal < amountNeeded ? lcvBal : amountNeeded;
        if (lcvProvided > 0) IERC20(LCV).safeTransfer(msg.sender, lcvProvided);

        // 最小版：把本合约持有的 EPH 全转给 treasury（用于模拟“撤LP得到的 EPH 进国库”）
        uint256 ephBal = IERC20(EPH).balanceOf(address(this));
        if (ephBal > 0) {
            IERC20(EPH).safeTransfer(treasury, ephBal);
            ephToTreasury = ephBal;
        }

        emit WithdrawLCVForRewards(msg.sender, amountNeeded, lcvProvided, ephToTreasury);
    }

    /// @dev Router 撤 LP：按“缺多少 LCV 就撤多少 LP”计算 liquidity，并带滑点保护
    function _tryRemoveLiquidity(uint256 lcvNeeded) internal returns (bool didRemove) {
        if (router == address(0) || pair == address(0)) return false;
        uint256 lpBal = IERC20(pair).balanceOf(address(this));
        if (lpBal == 0) return false;

        // 读取 pair 储备，估算需要撤多少 LP 才能拿到 >= lcvNeeded 的 LCV
        (uint112 r0, uint112 r1, ) = IPancakeV2PairLikeLM(pair).getReserves();
        address t0 = IPancakeV2PairLikeLM(pair).token0();
        address t1 = IPancakeV2PairLikeLM(pair).token1();
        require((t0 == EPH && t1 == LCV) || (t0 == LCV && t1 == EPH), "LM: bad pair tokens");

        uint256 reserveEPH = (t0 == EPH) ? uint256(r0) : uint256(r1);
        uint256 reserveLCV = (t0 == LCV) ? uint256(r0) : uint256(r1);
        if (reserveLCV == 0) return false;

        uint256 totalLp = IERC20(pair).totalSupply();
        if (totalLp == 0) return false;

        // liquidity = ceil(lcvNeeded * totalLp / reserveLCV)
        uint256 liq = (lcvNeeded * totalLp + reserveLCV - 1) / reserveLCV;
        if (liq == 0) liq = 1;
        if (liq > lpBal) liq = lpBal;

        // 预估本次撤LP应拿到多少（用于滑点保护）
        uint256 expLCV = Math.mulDiv(liq, reserveLCV, totalLp);
        uint256 expEPH = Math.mulDiv(liq, reserveEPH, totalLp);
        uint256 minLCV = (expLCV * (10_000 - slippageBps)) / 10_000;
        uint256 minEPH = (expEPH * (10_000 - slippageBps)) / 10_000;

        (bool ok, ) = router.call(
            abi.encodeWithSignature(
                "removeLiquidity(address,address,uint256,uint256,uint256,address,uint256)",
                EPH,
                LCV,
                liq,
                minEPH,
                minLCV,
                address(this),
                block.timestamp
            )
        );
        require(ok, "LM: removeLiquidity failed");
        return true;
    }

    /**
     * @notice 紧急提取（仅 owner）
     * @dev 生产建议 owner=多签/Timelock
     */
    function emergencyWithdraw(address token, uint256 amount, address to) external onlyOwner {
        require(token != address(0), "LM: zero token");
        require(to != address(0), "LM: zero to");
        require(amount > 0, "LM: zero amount");
        IERC20(token).safeTransfer(to, amount);
    }
}


