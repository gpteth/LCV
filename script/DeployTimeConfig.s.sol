// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;
import "forge-std/Script.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import "../src/core/TimeConfig.sol";
contract DeployTimeConfig is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address owner = vm.addr(pk);
        vm.startBroadcast(pk);
        TimeConfig impl = new TimeConfig();
        bytes memory initData = abi.encodeCall(TimeConfig.initialize, (owner, true));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        TimeConfig tc = TimeConfig(address(proxy));
        // 设置 daySeconds = 600 (10分钟 = 1天)
        tc.setDaySeconds(600);
        console.log("TimeConfig (proxy) deployed at:", address(proxy));
        console.log("daySeconds:", tc.daySeconds());
        vm.stopBroadcast();
    }
}
