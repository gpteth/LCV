// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {SmallAreaReward} from "../../src/reward/SmallAreaReward.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

// Mock contracts
contract MockLCV {
    string public name = "LCV Token";
    string public symbol = "LCV";
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    
    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }
    
    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }
    
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
    
    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }
}

contract MockAccountManager {
    address[] public users;
    mapping(address => address) public wallets;
    mapping(address => uint256) public levelBonusBps;
    
    function addUser(address user, address wallet, uint256 bonusBps) external {
        users.push(user);
        wallets[user] = wallet;
        levelBonusBps[user] = bonusBps;
    }
    
    function totalUsers() external view returns (uint256) {
        return users.length;
    }
    
    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory result) {
        uint256 end = offset + limit;
        if (end > users.length) end = users.length;
        uint256 len = end - offset;
        result = new address[](len);
        for (uint256 i = 0; i < len; i++) {
            result[i] = users[offset + i];
        }
    }
    
    function getWallet(address user) external view returns (address) {
        return wallets[user];
    }
    
    function getLevelBonusBps(address user) external view returns (uint256) {
        return levelBonusBps[user];
    }
}

contract MockOnchainRewardsController {
    mapping(address => uint256) public smallAreaU;

    address public accountManager;
    
    function setSmallAreaU(address user, uint256 amount) external {
        smallAreaU[user] = amount;
    }

    function setAccountManager(address am) external {
        accountManager = am;
    }

    function batchSmallAreaData(address[] calldata users)
        external
        view
        returns (uint256[] memory smallAreaUs, uint256[] memory bonusBpss)
    {
        uint256 len = users.length;
        smallAreaUs = new uint256[](len);
        bonusBpss = new uint256[](len);

        for (uint256 i = 0; i < len; i++) {
            address u = users[i];
            smallAreaUs[i] = smallAreaU[u];
            bonusBpss[i] = MockAccountManager(accountManager).getLevelBonusBps(u);
        }
    }
}

contract MockBondCore {
    mapping(address => uint256) public activeTotalU;
    
    function setActiveTotalU(address user, uint256 amount) external {
        activeTotalU[user] = amount;
    }
}

contract MockUserWallet {
    address public user;
    uint256 public recordedLCV;
    uint256 public recordedCostBasisU;
    
    constructor(address _user) {
        user = _user;
    }
    
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external {
        recordedLCV += amountLCV;
        recordedCostBasisU = costBasisU;
    }
}

contract SmallAreaRewardTest is Test {
    SmallAreaReward public sar;
    MockLCV public lcv;
    MockAccountManager public am;
    MockOnchainRewardsController public orc;
    MockBondCore public bc;
    
    address public owner = address(this);
    address public distributor = address(0x1111);
    
    // 测试用户
    address public alice = address(0xA11CE);
    address public bob = address(0xB0B);
    address public charlie = address(0xC4A1);
    
    MockUserWallet public aliceWallet;
    MockUserWallet public bobWallet;
    MockUserWallet public charlieWallet;
    
    uint256 public constant DAY_SECONDS = 86400;
    
    function setUp() public {
        // 设置初始时间为一个合理的时间戳
        vm.warp(1700000000); // 2023-11-14
        
        // 部署 mock 合约
        lcv = new MockLCV();
        am = new MockAccountManager();
        orc = new MockOnchainRewardsController();
        bc = new MockBondCore();
        
        // 创建用户钱包
        aliceWallet = new MockUserWallet(alice);
        bobWallet = new MockUserWallet(bob);
        charlieWallet = new MockUserWallet(charlie);
        
        // 部署 SmallAreaReward
        SmallAreaReward impl = new SmallAreaReward();
        bytes memory initData = abi.encodeWithSelector(
            SmallAreaReward.initialize.selector,
            owner,
            address(lcv),
            distributor,
            address(am),
            address(orc),
            address(bc)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        sar = SmallAreaReward(address(proxy));
        
        // 设置用户数据
        // Alice: 小区业绩 10000U, V2等级(120%加成)
        am.addUser(alice, address(aliceWallet), 12000);
        orc.setAccountManager(address(am));
        orc.setSmallAreaU(alice, 10000e18);
        
        // Bob: 小区业绩 5000U, V1等级(110%加成)
        am.addUser(bob, address(bobWallet), 11000);
        orc.setSmallAreaU(bob, 5000e18);
        
        // Charlie: 小区业绩 3000U, V0等级(100%加成)
        am.addUser(charlie, address(charlieWallet), 10000);
        orc.setSmallAreaU(charlie, 3000e18);
    }
    
    function test_fullFlow() public {
        uint256 day = block.timestamp / DAY_SECONDS;
        uint256 rewardAmount = 1000e18; // 1000 LCV
        uint256 priceU = 1e18; // 1 LCV = 1 U
        
        // 1. 给 SAR 合约转入 LCV
        lcv.mint(address(sar), rewardAmount);
        
        // 2. Distributor 通知当日奖励
        vm.prank(distributor);
        sar.notifyDay(day, rewardAmount, priceU);
        
        console.log("=== Day Notified ===");
        console.log("Day:", day);
        console.log("Reward Amount:", rewardAmount / 1e18, "LCV");
        console.log("Price:", priceU / 1e18, "U/LCV");
        
        // 3. 计算权重
        sar.computeWeights(day, 100);
        
        uint256 totalWeighted = sar.dayTotalWeighted(day);
        console.log("");
        console.log("=== Weights Computed ===");
        console.log("Total Weighted Small Area:", totalWeighted / 1e18, "U");
        
        // 计算预期权重
        // Alice: 10000 * 1.2 = 12000
        // Bob: 5000 * 1.1 = 5500
        // Charlie: 3000 * 1.0 = 3000
        // Total: 20500
        assertEq(totalWeighted, 20500e18, "Total weighted mismatch");
        
        // 4. 分配 pending
        sar.distributePending(day, 100);
        
        console.log("");
        console.log("=== Pending Distributed ===");
        
        // 检查各用户的 pending
        uint256 alicePending = sar.pending(day, address(aliceWallet));
        uint256 bobPending = sar.pending(day, address(bobWallet));
        uint256 charliePending = sar.pending(day, address(charlieWallet));
        
        console.log("Alice pending:", alicePending / 1e18, "LCV");
        console.log("Bob pending:", bobPending / 1e18, "LCV");
        console.log("Charlie pending:", charliePending / 1e18, "LCV");
        
        // 验证分配比例
        // Alice: 12000 / 20500 * 1000 ≈ 585.36 LCV
        // Bob: 5500 / 20500 * 1000 ≈ 268.29 LCV
        // Charlie: 3000 / 20500 * 1000 ≈ 146.34 LCV
        assertApproxEqRel(alicePending, (rewardAmount * 12000e18) / totalWeighted, 0.01e18);
        assertApproxEqRel(bobPending, (rewardAmount * 5500e18) / totalWeighted, 0.01e18);
        assertApproxEqRel(charliePending, (rewardAmount * 3000e18) / totalWeighted, 0.01e18);
        
        // 5. 测试 7 天线性释放
        console.log("");
        console.log("=== 7-Day Linear Release ===");
        
        // Day 0: 不可领取
        uint256 claimable0 = sar.claimableNow(day, address(aliceWallet));
        console.log("Day 0 claimable:", claimable0 / 1e18, "LCV");
        assertEq(claimable0, 0, "Day 0 should be 0");
        
        // Day 1: 可领取 1/7
        vm.warp(block.timestamp + DAY_SECONDS);
        uint256 claimable1 = sar.claimableNow(day, address(aliceWallet));
        console.log("Day 1 claimable:", claimable1 / 1e18, "LCV");
        assertApproxEqRel(claimable1, alicePending / 7, 0.01e18);
        
        // Day 3: 可领取 3/7
        vm.warp(block.timestamp + 2 * DAY_SECONDS);
        uint256 claimable3 = sar.claimableNow(day, address(aliceWallet));
        console.log("Day 3 claimable:", claimable3 / 1e18, "LCV");
        assertApproxEqRel(claimable3, (alicePending * 3) / 7, 0.01e18);
        
        // Day 7: 可领取全部
        vm.warp(block.timestamp + 4 * DAY_SECONDS);
        uint256 claimable7 = sar.claimableNow(day, address(aliceWallet));
        console.log("Day 7 claimable:", claimable7 / 1e18, "LCV");
        assertEq(claimable7, alicePending, "Day 7 should be full amount");
        
        // 6. 领取奖励
        console.log("");
        console.log("=== Claim Rewards ===");
        
        uint256 aliceBalanceBefore = lcv.balanceOf(address(aliceWallet));
        sar.release(day, address(aliceWallet));
        uint256 aliceBalanceAfter = lcv.balanceOf(address(aliceWallet));
        
        console.log("Alice received:", (aliceBalanceAfter - aliceBalanceBefore) / 1e18, "LCV");
        assertEq(aliceBalanceAfter - aliceBalanceBefore, alicePending, "Alice should receive full pending");
        
        // 验证 UserWallet 记账
        assertEq(aliceWallet.recordedLCV(), alicePending, "Wallet should record LCV");
        assertEq(aliceWallet.recordedCostBasisU(), priceU, "Wallet should record price");
        
        console.log("");
        console.log("=== Test Passed ===");
    }
    
    function test_claimAll() public {
        uint256 rewardAmount = 500e18;
        uint256 priceU = 1e18;
        
        // Day 1 奖励 (day = 19675)
        uint256 day1 = 19675;
        lcv.mint(address(sar), rewardAmount);
        vm.prank(distributor);
        sar.notifyDay(day1, rewardAmount, priceU);
        sar.computeWeights(day1, 100);
        sar.distributePending(day1, 100);
        
        // Day 2 奖励 (day = 19676)
        uint256 day2 = 19676;
        lcv.mint(address(sar), rewardAmount);
        vm.prank(distributor);
        sar.notifyDay(day2, rewardAmount, priceU);
        sar.computeWeights(day2, 100);
        sar.distributePending(day2, 100);
        
        // 前进到第 9 天（两个订单都可以全部领取）
        // day1 的 vestingStart 是 setUp 时的 block.timestamp
        // 需要前进足够的时间让两个订单都完全释放
        vm.warp(block.timestamp + 9 * DAY_SECONDS);
        
        // 一键领取所有
        uint256 totalClaimable = sar.getTotalClaimable(address(aliceWallet));
        console.log("Total claimable:", totalClaimable / 1e18, "LCV");
        
        uint256 balanceBefore = lcv.balanceOf(address(aliceWallet));
        sar.claimAll(address(aliceWallet));
        uint256 balanceAfter = lcv.balanceOf(address(aliceWallet));
        
        console.log("Total received:", (balanceAfter - balanceBefore) / 1e18, "LCV");
        assertEq(balanceAfter - balanceBefore, totalClaimable, "Should receive all claimable");
    }
    
    function test_getLockOrderExplain() public {
        uint256 day = block.timestamp / DAY_SECONDS;
        uint256 rewardAmount = 1000e18;
        uint256 priceU = 1e18;
        
        lcv.mint(address(sar), rewardAmount);
        vm.prank(distributor);
        sar.notifyDay(day, rewardAmount, priceU);
        sar.computeWeights(day, 100);
        sar.distributePending(day, 100);
        
        // 前进 3 天
        vm.warp(block.timestamp + 3 * DAY_SECONDS);
        
        // 查询 Alice 的锁仓订单详情
        (
            address userWallet,
            uint256 smallAreaU,
            uint256 bonusBps,
            uint256 personalBoostedSmallAreaU,
            uint256 dayTotalWeightedU,
            uint256 rewardU,
            uint256 entitlementLCV,
            uint256 claimedLCV,
            uint256 claimableNowLCV,
            uint256 vestingStartTs,
            uint256 priceU_,
            uint256 dayPoolLCV
        ) = sar.getLockOrderExplain(day, alice);
        
        console.log("=== Lock Order Explain ===");
        console.log("User Wallet:", userWallet);
        console.log("Small Area U:", smallAreaU / 1e18);
        console.log("Bonus Bps:", bonusBps);
        console.log("Personal Boosted:", personalBoostedSmallAreaU / 1e18);
        console.log("Day Total Weighted:", dayTotalWeightedU / 1e18);
        console.log("Reward U:", rewardU / 1e18);
        console.log("Entitlement LCV:", entitlementLCV / 1e18);
        console.log("Claimed LCV:", claimedLCV / 1e18);
        console.log("Claimable Now LCV:", claimableNowLCV / 1e18);
        console.log("Day Pool LCV:", dayPoolLCV / 1e18);
        
        assertEq(userWallet, address(aliceWallet));
        assertEq(smallAreaU, 10000e18);
        assertEq(bonusBps, 12000);
        assertEq(personalBoostedSmallAreaU, 12000e18);
    }
}
