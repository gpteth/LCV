// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @title MerkleBuilder
 * @notice 测试工具：在 Solidity 里构造 Merkle Root + Proof（仅用于单测/示例）
 *
 * 约定（和常见前端/后端实现一致）：
 * - 叶子 leaf = keccak256(abi.encodePacked(kind, wallet, amount))
 * - 每一层使用 hashPair(a,b)：
 *   - 按字节序排序 (a < b) 后再 keccak256(abi.encodePacked(a, b))
 * - 如果某一层节点数量为奇数：最后一个节点“复制一份”与自己配对
 */
library MerkleBuilder {
    function leaf(uint8 kind, address wallet, uint256 amount) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(kind, wallet, amount));
    }

    function hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    function root(bytes32[] memory leaves) internal pure returns (bytes32 r) {
        require(leaves.length > 0, "MerkleBuilder: empty");

        bytes32[] memory level = leaves;
        while (level.length > 1) {
            uint256 n = level.length;
            uint256 nextN = (n + 1) / 2;
            bytes32[] memory next = new bytes32[](nextN);

            for (uint256 i = 0; i < nextN; i++) {
                uint256 idx = i * 2;
                bytes32 left = level[idx];
                bytes32 right = (idx + 1 < n) ? level[idx + 1] : left; // odd -> duplicate
                next[i] = hashPair(left, right);
            }

            level = next;
        }

        return level[0];
    }

    /**
     * @notice 生成 index 对应叶子的 proof
     * @dev proof 的顺序与 OpenZeppelin MerkleProof.verify 使用方式一致
     */
    function proof(bytes32[] memory leaves, uint256 index) internal pure returns (bytes32[] memory p) {
        require(leaves.length > 0, "MerkleBuilder: empty");
        require(index < leaves.length, "MerkleBuilder: bad index");

        // 最坏情况：proof 长度约为 log2(n)，这里用 while 逐层推导并暂存到动态数组（先用最大长度）
        bytes32[] memory tmp = new bytes32[](64);
        uint256 tmpLen = 0;

        bytes32[] memory level = leaves;
        uint256 idx = index;

        while (level.length > 1) {
            uint256 n = level.length;
            uint256 pairIdx = idx ^ 1; // 0<->1, 2<->3...

            bytes32 sibling = (pairIdx < n) ? level[pairIdx] : level[idx]; // odd -> duplicate self
            tmp[tmpLen++] = sibling;

            // build next level
            uint256 nextN = (n + 1) / 2;
            bytes32[] memory next = new bytes32[](nextN);
            for (uint256 i = 0; i < nextN; i++) {
                uint256 base = i * 2;
                bytes32 left = level[base];
                bytes32 right = (base + 1 < n) ? level[base + 1] : left;
                next[i] = hashPair(left, right);
            }

            level = next;
            idx = idx / 2;
        }

        p = new bytes32[](tmpLen);
        for (uint256 i = 0; i < tmpLen; i++) {
            p[i] = tmp[i];
        }
    }
}


