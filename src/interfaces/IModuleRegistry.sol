// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IModuleRegistry
/// @notice Governance-controlled allowlist of modules, swap routers and flashloan providers.
interface IModuleRegistry {
    error NotAdmin();
    error NotGuardian();
    error NotPendingAdmin();
    error ZeroAddress();
    error ProtectedAddress(address target);
    error IsRouter(address target);
    error NotContract(address target);
    /// @notice The selector moves or approves tokens (ERC-20/721/1155/2612) and can never be a swap selector.
    error ForbiddenSelector(bytes4 selector);
    /// @notice Swap fee above `MAX_SWAP_FEE_BPS`.
    error FeeTooHigh(uint256 feeBps);
    /// @notice Empty module name.
    error EmptyModuleName();

    /// @notice Emitted when a module id is (re)assigned.
    event ModuleSet(bytes32 indexed moduleId, address indexed module);
    /// @notice Emitted when a module is registered by name (`moduleId == keccak256(bytes(name))`).
    event ModuleNamed(bytes32 indexed moduleId, string name);
    /// @notice Emitted when a module id is removed.
    event ModuleRevoked(bytes32 indexed moduleId, address indexed module);
    /// @notice Emitted when a router selector is allowed/disallowed.
    event SwapSelectorSet(address indexed router, bytes4 indexed selector, bool allowed);
    /// @notice Emitted when a flashloan provider is allowed/disallowed.
    event FlashloanProviderSet(address indexed provider, uint8 indexed providerType, bool allowed);
    /// @notice Emitted when a curated protocol target is allowed/disallowed (`kind` from `TargetKinds`).
    event TargetSet(bytes32 indexed kind, bytes32 indexed key, bool allowed);
    /// @notice Emitted when the canonical Uniswap V3 factory changes.
    event UniV3FactorySet(address indexed factory);
    /// @notice Emitted when an address is permanently excluded from router registration.
    event AddressProtected(address indexed target);
    /// @notice Emitted when the swap fee configuration changes.
    event SwapFeeSet(uint16 feeBps, address indexed treasury);
    /// @notice Emitted on pause/unpause.
    event PausedSet(bool paused);
    /// @notice Emitted when the guardian changes.
    event GuardianSet(address indexed guardian);
    /// @notice Emitted when an admin transfer starts.
    event AdminTransferStarted(address indexed pendingAdmin);
    /// @notice Emitted when an admin transfer completes.
    event AdminTransferred(address indexed admin);

    /// @notice Module implementation for `moduleId` (zero if unknown).
    function getModule(bytes32 moduleId) external view returns (address);

    /// @notice Module id for a human-readable name: `keccak256(bytes(name))` (e.g. "TokenModule").
    function moduleIdOf(string calldata name) external pure returns (bytes32);

    /// @notice Whether `module` is currently registered under some id.
    function isRegisteredModule(address module) external view returns (bool);

    /// @notice Whether `router` may be called with `selector` by GenericSwapModule.
    function isAllowedSwap(address router, bytes4 selector) external view returns (bool);

    /// @notice Whether `provider` is an allowed flashloan source for `providerType`.
    function isAllowedFlashloanProvider(address provider, uint8 providerType) external view returns (bool);

    /// @notice Whether curated target `key` is allowed in namespace `kind` (see `TargetKinds`). Used by modules for
    ///         protocol inputs that cannot be verified onchain (ERC-4626 vaults, Pendle markets, V4 hooks, ...).
    function isAllowedTarget(bytes32 kind, bytes32 key) external view returns (bool);

    /// @notice Canonical Uniswap V3 factory used to verify flash pools.
    function uniV3Factory() external view returns (address);

    /// @notice Global pause flag.
    function paused() external view returns (bool);

    /// @notice Whether `target` can never be registered as a swap router.
    function isProtected(address target) external view returns (bool);

    /// @notice Swap fee charged on GenericSwapModule output (`feeBps == 0` or `treasury == 0` => no fee).
    function swapFeeConfig() external view returns (uint16 feeBps, address treasury);
}
