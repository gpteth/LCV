// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {PriceOracle} from "../../src/core/PriceOracle.sol";
import {MockPancakeV2Pair} from "../mocks/MockPancakeV2Pair.sol";
import {MockPancakeV3Pool} from "../mocks/MockPancakeV3Pool.sol";

contract PriceOracleTest is Test {
    address public EPH;
    address public USDT;
    address public LCV;
    address public OTHER;

    function setUp() public {
        EPH = makeAddr("EPH");
        USDT = makeAddr("USDT");
        LCV = makeAddr("LCV");
        OTHER = makeAddr("OTHER");
    }

    function test_constructor_reverts_on_zero_addresses() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        vm.expectRevert(bytes("Oracle: zero EPH"));
        new PriceOracle(address(0), USDT, LCV, address(v3), address(v2));

        vm.expectRevert(bytes("Oracle: zero USDT"));
        new PriceOracle(EPH, address(0), LCV, address(v3), address(v2));

        vm.expectRevert(bytes("Oracle: zero LCV"));
        new PriceOracle(EPH, USDT, address(0), address(v3), address(v2));

        vm.expectRevert(bytes("Oracle: zero pool"));
        new PriceOracle(EPH, USDT, LCV, address(0), address(v2));

        vm.expectRevert(bytes("Oracle: zero pair"));
        new PriceOracle(EPH, USDT, LCV, address(v3), address(0));
    }

    function test_constructor_reverts_when_v3_not_eph_usdt() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(OTHER, USDT, 2500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        vm.expectRevert(bytes("Oracle: v3 pool not EPH/USDT"));
        new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
    }

    function test_constructor_reverts_when_v3_fee_not_025() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        vm.expectRevert(bytes("Oracle: v3 fee not 0.25%"));
        new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
    }

    function test_eph_price_usdt_when_eph_is_token0() public {
        // token0=EPH, token1=USDT, sqrtPrice=2^96 => token1/token0=1 => 1 USDT/EPH
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        assertEq(oracle.ephIsToken0InV3(), true);

        uint256 price = oracle.getEPHPriceUSDT();
        assertEq(price, 1e18, "EPH price should be 1 USDT (18 decimals)");
    }

    function test_eph_price_usdt_when_eph_is_token1_requires_invert() public {
        // token0=USDT, token1=EPH
        // sqrtPrice=2^97 => token1/token0 = 4 (EPH/USDT)
        // 需要返回 USDT/EPH = 1/4 = 0.25
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(USDT, EPH, 2500, uint160(1 << 97));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        assertEq(oracle.ephIsToken0InV3(), false);

        uint256 price = oracle.getEPHPriceUSDT();
        assertEq(price, 25e16, "EPH price should be 0.25 USDT (18 decimals)");
    }

    function test_lcv_price_eph_v2_token0_lcv() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96)); // 1 USDT/EPH
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        // reserveLCV=20_000_000, reserveEPH=100_000 => EPH/LCV = 0.005
        v2.setReserves(uint112(20_000_000e18), uint112(100_000e18));

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        assertEq(oracle.lcvIsToken0InV2(), true);

        uint256 price = oracle.getLCVPriceEPH();
        assertEq(price, 5e15, "LCV price should be 0.005 EPH (18 decimals)");
    }

    function test_lcv_price_eph_v2_token1_lcv() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(EPH, LCV);

        // token0=EPH, token1=LCV => EPH/LCV = reserve0/reserve1
        v2.setReserves(uint112(100_000e18), uint112(20_000_000e18));

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        assertEq(oracle.lcvIsToken0InV2(), false);

        uint256 price = oracle.getLCVPriceEPH();
        assertEq(price, 5e15, "LCV price should be 0.005 EPH (18 decimals)");
    }

    function test_lcv_price_eph_no_liquidity_reverts() public {
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);
        v2.setReserves(0, 1);

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        vm.expectRevert(bytes("Oracle: no liquidity"));
        oracle.getLCVPriceEPH();
    }

    function test_lcv_price_usdt_combination() public {
        // EPH/USDT = 1
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 96));
        // LCV/EPH = 0.005
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);
        v2.setReserves(uint112(20_000_000e18), uint112(100_000e18));

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        uint256 price = oracle.getLCVPriceUSDT();
        assertEq(price, 5e15, "LCV/USDT should be 0.005 (18 decimals)");
    }

    function test_helper_getEPHAmountForU() public {
        // EPH/USDT = 4 => 1 EPH=4U，1000U -> 250 EPH
        MockPancakeV3Pool v3 = new MockPancakeV3Pool(EPH, USDT, 2500, uint160(1 << 97));
        MockPancakeV2Pair v2 = new MockPancakeV2Pair(LCV, EPH);

        PriceOracle oracle = new PriceOracle(EPH, USDT, LCV, address(v3), address(v2));
        uint256 eph = oracle.getEPHAmountForU(1000e18);
        assertEq(eph, 250e18);
    }
}


