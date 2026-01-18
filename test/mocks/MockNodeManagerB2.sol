// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice B2 测试用 Mock：提供 NodeReward 需要的最小 NodeManager 视图
 * - holders 分页
 * - userNodes（smallShares/bigShares）
 * - nodeConfigs（rewardWeight）
 * - totalSmallWeight/totalBigWeight
 * - accountManager 地址
 */
contract MockNodeManagerB2 {
    address public immutable accountManager;

    struct NodeConfig {
        uint256 maxSupply;
        uint256 totalSold;
        uint256 rewardWeight;
    }

    struct UserNode {
        uint256 smallShares;
        uint256 bigShares;
    }

    mapping(uint8 => NodeConfig) public nodeConfigs; // 0=SMALL,1=BIG
    mapping(address => UserNode) private _userNodes;

    address[] private _holders;
    mapping(address => bool) private _isHolder;

    uint256 public totalSmallWeight;
    uint256 public totalBigWeight;

    constructor(address am) {
        accountManager = am;
        // 默认给一个非零权重，避免除0（测试也可以自行覆盖）
        nodeConfigs[0].rewardWeight = 1;
        nodeConfigs[1].rewardWeight = 1;
        nodeConfigs[0].maxSupply = type(uint256).max;
        nodeConfigs[1].maxSupply = type(uint256).max;
    }

    function setRewardWeights(uint256 smallW, uint256 bigW) external {
        require(smallW > 0 && bigW > 0, "MN: zero weight");
        nodeConfigs[0].rewardWeight = smallW;
        nodeConfigs[1].rewardWeight = bigW;
        // 注意：这里不自动重算 totalWeight，测试里建议先配置权重再 addUserNodes
    }

    function addUserNodes(address user, uint256 smallShares, uint256 bigShares) external {
        require(user != address(0), "MN: zero user");

        // 若重复调用，先把旧贡献扣掉
        (uint256 oldSmall, uint256 oldBig) = userNodes(user);
        uint256 wSmall = nodeConfigs[0].rewardWeight;
        uint256 wBig = nodeConfigs[1].rewardWeight;
        if (oldSmall > 0) totalSmallWeight -= oldSmall * wSmall;
        if (oldBig > 0) totalBigWeight -= oldBig * wBig;

        _userNodes[user] = UserNode({smallShares: smallShares, bigShares: bigShares});
        if (smallShares > 0) totalSmallWeight += smallShares * wSmall;
        if (bigShares > 0) totalBigWeight += bigShares * wBig;

        if (!_isHolder[user] && (smallShares + bigShares) > 0) {
            _isHolder[user] = true;
            _holders.push(user);
        }
    }

    function userNodes(address user) public view returns (uint256 smallShares, uint256 bigShares) {
        UserNode memory n = _userNodes[user];
        return (n.smallShares, n.bigShares);
    }

    function holdersCount() external view returns (uint256) {
        return _holders.length;
    }

    function getHolders(uint256 offset, uint256 limit) external view returns (address[] memory users) {
        require(offset < _holders.length, "MN: invalid offset");
        uint256 end = offset + limit;
        if (end > _holders.length) end = _holders.length;
        uint256 n = end - offset;
        users = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            users[i] = _holders[offset + i];
        }
    }
}


