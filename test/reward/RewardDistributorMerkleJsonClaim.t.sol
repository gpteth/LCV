// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {MerkleBuilder} from "../utils/MerkleBuilder.sol";

/**
 * @notice 这个测试演示“后端生成 JSON → 前端/脚本喂给合约”的真实使用方式：
 * 1) 生成 root/proof（这里为了演示用 MerkleBuilder 在链上生成）
 * 2) 把 root/proof 写入 JSON 文件（模拟后端产物）
 * 3) 从 JSON 文件读取并 parseJson 出 root/proof
 * 4) setKindRoot + 用户 claim
 */
contract RewardDistributorMerkleJsonClaimTest is Test {
    address owner = makeAddr("owner");
    address ephMgmt = makeAddr("ephMgmt");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address initialInteraction = makeAddr("initialInteraction");
    address treasury = makeAddr("treasury");

    EphyraToken eph;
    LCVToken lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    RewardDistributor rd;

    UserWalletFactory factory;
    address user1 = makeAddr("user1");
    address user2 = makeAddr("user2");
    address wallet1;
    address wallet2;

    struct ClaimData {
        uint256 day;
        uint8 kind;
        bytes32 root;
        address user;
        address wallet;
        uint256 amount;
        bytes32[] proof;
    }

    function setUp() public {
        eph = new EphyraToken("Ephyra Token", "EPH");
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        vm.prank(owner);
        lcv.setInteractionContract(initialInteraction);
        vm.prank(liquidityReceiver);
        lcv.transfer(initialInteraction, 1_000_000e18);

        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(2e18); // 2U/LCV（用于验证 costBasisU 写入）

        ic = new InteractionContract();
        ic.initialize(owner, address(eph), address(lcv), address(oracle), treasury, makeAddr("tempReceiver"));

        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd.setLPReceiver(makeAddr("lpReceiver"));
        vm.prank(owner);
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));
        vm.prank(owner);
        ic.setRewardReceiver(address(rd));

        factory = new UserWalletFactory();
        factory.initialize(owner, address(new UserWallet()), address(eph), address(lcv), address(ic));
        vm.prank(owner);
        wallet1 = factory.createWallet(user1);
        vm.prank(owner);
        wallet2 = factory.createWallet(user2);
    }

    function test_claim_from_json_file() public {
        uint256 day = 21;
        uint256 totalRewards = 1000e18;
        uint256 priceU = 2e18;

        // 1) 模拟奖励入库 + finalize
        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), totalRewards);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, totalRewards, priceU);
        vm.prank(owner);
        rd.finalizeDay(day);

        uint256 teamAvail = rd.kindAvailable(day, RewardDistributor.RewardKind.Team);
        assertGt(teamAvail, 0, "team bucket should be > 0");

        // 2) 为演示构造两条 claim（<= teamAvail）
        uint8 kind = uint8(RewardDistributor.RewardKind.Team); // 4
        uint256 a1 = 100e18;
        uint256 a2 = 200e18;
        require(a1 + a2 <= teamAvail, "test: exceed team bucket");

        bytes32[] memory leaves = new bytes32[](2);
        leaves[0] = MerkleBuilder.leaf(kind, wallet1, a1);
        leaves[1] = MerkleBuilder.leaf(kind, wallet2, a2);

        bytes32 root = MerkleBuilder.root(leaves);
        bytes32[] memory proof1 = MerkleBuilder.proof(leaves, 0);

        // 3) 写一个 JSON 文件（模拟后端输出）
        string memory path = string.concat(vm.projectRoot(), "/testdata/merkle_day21_team.json");

        // 只写最小字段：day/kind/root/claims[0]（演示 user1）
        // 注意：JSON 的 proof 是 bytes32[]，可以直接用 parseJson + abi.decode 解析出来
        string memory json = string.concat(
            "{",
                "\"day\":", vm.toString(day), ",",
                "\"kind\":", vm.toString(uint256(kind)), ",",
                "\"root\":\"", vm.toString(root), "\",",
                "\"claims\":[",
                    "{",
                        "\"user\":\"", vm.toString(user1), "\",",
                        "\"wallet\":\"", vm.toString(wallet1), "\",",
                        "\"amount\":\"", vm.toString(a1), "\",",
                        "\"proof\":", _proofArrayToJson(proof1),
                    "}",
                "]",
            "}"
        );

        vm.writeFile(path, json);

        // 4) 从文件读回并 parseJson（模拟前端/脚本读取）
        string memory fileJson = vm.readFile(path);

        ClaimData memory c;
        c.day = abi.decode(vm.parseJson(fileJson, ".day"), (uint256));
        c.kind = uint8(abi.decode(vm.parseJson(fileJson, ".kind"), (uint256)));
        c.root = abi.decode(vm.parseJson(fileJson, ".root"), (bytes32));
        c.user = abi.decode(vm.parseJson(fileJson, ".claims[0].user"), (address));
        c.wallet = abi.decode(vm.parseJson(fileJson, ".claims[0].wallet"), (address));
        // 注意：amount 在 JSON 里是字符串（避免 JS number 精度问题）
        {
            string memory amountStr = abi.decode(vm.parseJson(fileJson, ".claims[0].amount"), (string));
            c.amount = _parseUint(amountStr);
        }
        c.proof = abi.decode(vm.parseJson(fileJson, ".claims[0].proof"), (bytes32[]));

        // 5) 上链设置 root（生产中由 owner 做）
        vm.prank(owner);
        rd.setKindRoot(c.day, RewardDistributor.RewardKind(uint256(c.kind)), c.root);

        // 6) 用户用 proof 领取
        vm.prank(c.user);
        rd.claim(c.day, RewardDistributor.RewardKind(uint256(c.kind)), c.wallet, c.amount, c.proof);

        // 7) 校验钱包收到 LCV + 记 DAPP 成本
        assertEq(lcv.balanceOf(wallet1), a1, "wallet1 should receive rewards");
        assertEq(UserWallet(payable(wallet1)).dappSourceLCVBalance(), a1, "wallet1 should record dapp");
        assertEq(UserWallet(payable(wallet1)).getDappAvgCostU(), priceU, "avg cost should equal day priceU");
    }

    function _proofArrayToJson(bytes32[] memory proof) internal pure returns (string memory out) {
        out = "[";
        for (uint256 i = 0; i < proof.length; i++) {
            out = string.concat(out, "\"", _toHex(proof[i]), "\"");
            if (i + 1 < proof.length) out = string.concat(out, ",");
        }
        out = string.concat(out, "]");
    }

    function _toHex(bytes32 data) internal pure returns (string memory) {
        bytes memory alphabet = "0123456789abcdef";
        bytes memory str = new bytes(66);
        str[0] = "0";
        str[1] = "x";
        for (uint256 i = 0; i < 32; i++) {
            str[2 + i * 2] = alphabet[uint8(data[i] >> 4)];
            str[3 + i * 2] = alphabet[uint8(data[i] & 0x0f)];
        }
        return string(str);
    }

    /// @notice 把十进制字符串转成 uint256（仅用于测试/示例）
    function _parseUint(string memory s) internal pure returns (uint256) {
        bytes memory b = bytes(s);
        require(b.length > 0, "parseUint: empty");
        uint256 n = 0;
        for (uint256 i = 0; i < b.length; i++) {
            uint8 c = uint8(b[i]);
            require(c >= 48 && c <= 57, "parseUint: non-digit");
            n = n * 10 + (c - 48);
        }
        return n;
    }
}


