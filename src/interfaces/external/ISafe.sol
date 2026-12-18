// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title SafeOperation
/// @notice Gnosis Safe operation enum.
library SafeOperation {
    uint8 internal constant CALL = 0;
    uint8 internal constant DELEGATE_CALL = 1;
}

/// @title ISafe
/// @notice Minimal Gnosis Safe v1.4.1 interface.
interface ISafe {
    /// @notice Initializes the Safe (proxy setup).
    function setup(
        address[] calldata owners,
        uint256 threshold,
        address to,
        bytes calldata data,
        address fallbackHandler,
        address paymentToken,
        uint256 payment,
        address payable paymentReceiver
    ) external;

    /// @notice Enables a module (Safe-authorized only).
    function enableModule(address module) external;

    /// @notice Whether `module` is enabled.
    function isModuleEnabled(address module) external view returns (bool);

    /// @notice Execute a transaction as an enabled module.
    function execTransactionFromModule(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        returns (bool success);

    /// @notice Execute a transaction as an enabled module and return data.
    function execTransactionFromModuleReturnData(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        returns (bool success, bytes memory returnData);

    /// @notice Reverts unless `signatures` contains `threshold` valid owner signatures over `dataHash`.
    function checkSignatures(bytes32 dataHash, bytes memory data, bytes memory signatures) external view;

    /// @notice Current owner threshold.
    function getThreshold() external view returns (uint256);

    /// @notice Whether `owner` is an owner.
    function isOwner(address owner) external view returns (bool);

    /// @notice Current owners.
    function getOwners() external view returns (address[] memory);
}

/// @title ISafeProxyFactory
/// @notice Minimal Gnosis SafeProxyFactory v1.4.1 interface.
interface ISafeProxyFactory {
    /// @notice Deploy a proxy with CREATE2 and call `initializer` on it.
    function createProxyWithNonce(address singleton, bytes memory initializer, uint256 saltNonce)
        external
        returns (address proxy);

    /// @notice Creation code of SafeProxy.
    function proxyCreationCode() external pure returns (bytes memory);
}
