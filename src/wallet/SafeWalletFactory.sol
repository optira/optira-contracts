// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ISafe, ISafeProxyFactory} from "../interfaces/external/ISafe.sol";
import {ISafeWalletFactory} from "../interfaces/ISafeWalletFactory.sol";
import {SafeModuleSetup} from "./SafeModuleSetup.sol";

/// @title SafeWalletFactory
/// @notice Deploys Gnosis Safe proxies with DeFiHub enabled as a module during `setup`.
/// @dev The CREATE2 address commits to the full initializer (owners, threshold, module setup, fallback handler),
///      so if a griefer front-runs the deployment the resulting Safe is byte-for-byte identical and is reused.
contract SafeWalletFactory is ISafeWalletFactory {
    /// @inheritdoc ISafeWalletFactory
    address public immutable DEFI_HUB;
    /// @notice Gnosis Safe proxy factory.
    ISafeProxyFactory public immutable PROXY_FACTORY;
    /// @notice Gnosis Safe singleton (mastercopy).
    address public immutable SAFE_SINGLETON;
    /// @notice Module setup helper.
    SafeModuleSetup public immutable MODULE_SETUP;

    /// @param defiHub DeFiHub address (may be precomputed before the hub is deployed).
    /// @param proxyFactory Safe proxy factory.
    /// @param singleton Safe singleton.
    /// @param moduleSetup SafeModuleSetup helper.
    constructor(address defiHub, address proxyFactory, address singleton, address moduleSetup) {
        if (defiHub == address(0) || proxyFactory == address(0) || singleton == address(0) || moduleSetup == address(0))
        {
            revert ZeroAddress();
        }
        DEFI_HUB = defiHub;
        PROXY_FACTORY = ISafeProxyFactory(proxyFactory);
        SAFE_SINGLETON = singleton;
        MODULE_SETUP = SafeModuleSetup(moduleSetup);
    }

    /// @inheritdoc ISafeWalletFactory
    function createSafe(address[] calldata owners, uint256 threshold, uint256 saltNonce, address fallbackHandler)
        external
        returns (address safe)
    {
        bytes memory initializer = _initializer(owners, threshold, fallbackHandler);
        address predicted = _predict(initializer, saltNonce);
        if (predicted.code.length != 0) return predicted;
        safe = PROXY_FACTORY.createProxyWithNonce(SAFE_SINGLETON, initializer, saltNonce);
        emit SafeCreated(safe, msg.sender, threshold, saltNonce);
    }

    /// @inheritdoc ISafeWalletFactory
    function predictSafe(address[] calldata owners, uint256 threshold, uint256 saltNonce, address fallbackHandler)
        external
        view
        returns (address)
    {
        return _predict(_initializer(owners, threshold, fallbackHandler), saltNonce);
    }

    function _initializer(address[] calldata owners, uint256 threshold, address fallbackHandler)
        private
        view
        returns (bytes memory)
    {
        address[] memory modules = new address[](1);
        modules[0] = DEFI_HUB;
        return abi.encodeCall(
            ISafe.setup,
            (
                owners,
                threshold,
                address(MODULE_SETUP),
                abi.encodeCall(SafeModuleSetup.enableModules, (modules)),
                fallbackHandler,
                address(0),
                0,
                payable(address(0))
            )
        );
    }

    function _predict(bytes memory initializer, uint256 saltNonce) private view returns (address) {
        bytes32 salt = keccak256(abi.encodePacked(keccak256(initializer), saltNonce));
        bytes32 codeHash =
            keccak256(abi.encodePacked(PROXY_FACTORY.proxyCreationCode(), uint256(uint160(SAFE_SINGLETON))));
        return
            address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), address(PROXY_FACTORY), salt, codeHash)))));
    }
}
