// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title ISafeWalletFactory
/// @notice Deploys Gnosis Safes with DeFiHub pre-enabled as a module.
interface ISafeWalletFactory {
    error ZeroAddress();

    /// @notice Emitted on Safe creation.
    event SafeCreated(address indexed safe, address indexed creator, uint256 threshold, uint256 saltNonce);

    /// @notice Deploy a Safe proxy whose setup atomically enables DEFI_HUB as a module.
    function createSafe(address[] calldata owners, uint256 threshold, uint256 saltNonce, address fallbackHandler)
        external
        returns (address safe);

    /// @notice Counterfactual address of a Safe created with these parameters.
    function predictSafe(address[] calldata owners, uint256 threshold, uint256 saltNonce, address fallbackHandler)
        external
        view
        returns (address);

    /// @notice The DeFiHub enabled on every Safe.
    function DEFI_HUB() external view returns (address);
}
