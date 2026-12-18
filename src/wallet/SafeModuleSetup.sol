// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ISafe} from "../interfaces/external/ISafe.sol";

/// @title SafeModuleSetup
/// @notice Stateless helper DELEGATECALLed by `Safe.setup()` to enable modules atomically at creation.
/// @dev Inside the delegatecall `address(this)` is the new Safe, so the self-call satisfies Safe's `authorized`.
contract SafeModuleSetup {
    error OnlyDelegateCall();

    address private immutable SELF = address(this);

    /// @notice Enable `modules` on the Safe executing this code.
    /// @param modules Modules to enable (DeFiHub).
    function enableModules(address[] calldata modules) external {
        if (address(this) == SELF) revert OnlyDelegateCall();
        for (uint256 i; i < modules.length; ++i) {
            ISafe(address(this)).enableModule(modules[i]);
        }
    }
}
