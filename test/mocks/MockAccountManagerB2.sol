// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice B2 测试用 Mock：提供推荐关系 + wallet 映射 + 用户列表分页
 */
contract MockAccountManagerB2 {
    address[] private _users;
    mapping(address => address) public referrerOf;
    mapping(address => address) public walletOf;
    mapping(address => bool) public registered;

    function addUser(address user, address wallet, address referrer) external {
        require(user != address(0), "MAM: zero user");
        if (!registered[user]) {
            registered[user] = true;
            _users.push(user);
        }
        walletOf[user] = wallet;
        referrerOf[user] = referrer;
    }

    function getReferrer(address user) external view returns (address) {
        return referrerOf[user];
    }

    function getWallet(address user) external view returns (address) {
        return walletOf[user];
    }

    function totalUsers() external view returns (uint256) {
        return _users.length;
    }

    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory users) {
        require(offset < _users.length, "MAM: invalid offset");
        uint256 end = offset + limit;
        if (end > _users.length) end = _users.length;
        uint256 n = end - offset;
        users = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            users[i] = _users[offset + i];
        }
    }
}


