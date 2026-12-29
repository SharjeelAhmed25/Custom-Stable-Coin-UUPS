// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {ERC1967Proxy} from "../src/ERC1967Proxy.sol";
import {CustomStableCoin} from "../src/CustomStableCoin.sol";

/// @notice Deploys CustomStableCoin V1 behind the ERC1967 (UUPS) proxy and
///         initializes it atomically in the proxy constructor.
/// @dev Run with:
///      forge script script/Deploy.s.sol --rpc-url <RPC_URL> --broadcast
///      To upgrade later, deploy CustomStableCoinV2 and call (as owner):
///      token.upgradeToAndCall(v2, abi.encodeCall(CustomStableCoinV2.initializeV2, (cap)))
contract Deploy is Script {
    function run() external returns (ERC1967Proxy proxy, CustomStableCoin token) {
        address deployer = msg.sender;

        vm.startBroadcast();

        CustomStableCoin implementation = new CustomStableCoin();
        bytes memory initData =
            abi.encodeCall(CustomStableCoin.initialize, ("Custom USD", "cUSD", deployer));
        proxy = new ERC1967Proxy(address(implementation), initData);
        token = CustomStableCoin(address(proxy));

        vm.stopBroadcast();

        console.log("Implementation (V1):", address(implementation));
        console.log("Proxy (token):      ", address(proxy));
        console.log("Name / Symbol:      ", token.name(), token.symbol());
        console.log("Owner:              ", token.owner());
        console.log("Version:            ", token.version());
    }
}
