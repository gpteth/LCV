// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

library BondRelease {
    using Math for uint256;

    uint256 internal constant WAD = 1e18;
    uint256 internal constant DEFAULT_DAY_SECONDS = 86400;

    function elapsedDays(uint256 startTime, uint256 nowTs, uint256 daySeconds) internal pure returns (uint256) {
        if (nowTs <= startTime) return 0;
        uint256 ds = daySeconds > 0 ? daySeconds : DEFAULT_DAY_SECONDS;
        return (nowTs - startTime) / ds;
    }

    function elapsedDays(uint256 startTime, uint256 nowTs) internal pure returns (uint256) {
        return elapsedDays(startTime, nowTs, DEFAULT_DAY_SECONDS);
    }

    function releasedPrincipalLinear(
        uint256 principalU,
        uint256 startTime,
        uint256 nowTs,
        uint256 durationDays,
        uint256 daySeconds
    )
        internal
        pure
        returns (uint256)
    {
        uint256 e = elapsedDays(startTime, nowTs, daySeconds);
        if (e >= durationDays) return principalU;
        return principalU.mulDiv(e, durationDays);
    }

    function releasedPrincipalLinear(uint256 principalU, uint256 startTime, uint256 nowTs, uint256 durationDays)
        internal
        pure
        returns (uint256)
    {
        return releasedPrincipalLinear(principalU, startTime, nowTs, durationDays, DEFAULT_DAY_SECONDS);
    }
}


