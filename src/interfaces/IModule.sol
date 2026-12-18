// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IModule
/// @notice Stateless module executed via DELEGATECALL by DeFiHub (or a Safe through `executeAsSafeDelegate`).
interface IModule {
    error UnknownAction(bytes4 action);
    error OnlyDelegateCall();
    error HubContextRequired();
    error ActorContextRequired();
    error ForbiddenTarget(address target);
    error InsufficientOutput(uint256 received, uint256 minimum);
    error SafeCallFailed();
    error NotPositionOwner(address owner);
    /// @notice A call made as the actor (Safe module call / actor context) is not allowlisted by the module.
    error ForbiddenActorCall(address target, bytes4 selector);
    /// @notice A curated protocol target (`TargetKinds`) is not allowlisted in the ModuleRegistry.
    error TargetNotAllowed(bytes32 kind, bytes32 key);

    /// @notice Execute one action. `data = abi.encodePacked(actionSelector, abi.encode(args...))`.
    /// @dev Payable because DELEGATECALL inherits `msg.value` of `execute`; modules never read `msg.value`.
    /// @return output Optional 32-byte output stored into a register.
    function executeStep(bytes calldata data) external payable returns (bytes32 output);
}

/// @title ICallbackModule
/// @notice Modules that initiate a frame-gated callback (e.g. Uniswap V4 `unlock`) and handle it.
interface ICallbackModule {
    /// @notice Executed via DELEGATECALL by the hub after the callback frame was verified and popped.
    function executeCallback(bytes calldata payload) external returns (bytes memory);
}
