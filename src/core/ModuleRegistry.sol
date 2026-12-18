// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IModuleRegistry} from "../interfaces/IModuleRegistry.sol";

/// @title ModuleRegistry
/// @notice Allowlist of modules, swap router selectors and flashloan providers.
/// @dev `admin` (TimelockController) adds/updates; `guardian` (multisig) can instantly pause and revoke.
///      Protected infrastructure (hub, Permit2, registry, factory, treasury) and any registered module can never be
///      a router. The hub holds user approvals, so allowance-spending selectors can never be allowlisted either.
contract ModuleRegistry is IModuleRegistry {
    /// @notice Timelocked administrator.
    address public admin;
    /// @notice Pending administrator (two-step transfer).
    address public pendingAdmin;
    /// @notice Emergency guardian.
    address public guardian;
    /// @inheritdoc IModuleRegistry
    bool public paused;
    /// @inheritdoc IModuleRegistry
    address public uniV3Factory;
    /// @notice Hard cap on the swap fee (1%).
    uint16 public constant MAX_SWAP_FEE_BPS = 100;
    /// @notice Swap fee in basis points of swap output.
    uint16 public swapFeeBps;
    /// @notice Treasury receiving swap fees.
    address public treasury;

    mapping(bytes32 => address) private _modules;
    mapping(address => uint256) private _moduleRefCount;
    mapping(address => mapping(bytes4 => bool)) private _allowedSwapSelectors;
    mapping(address => uint256) private _routerSelectorCount;
    mapping(address => mapping(uint8 => bool)) private _allowedFlashloanProviders;
    mapping(address => bool) private _protected;
    mapping(bytes32 => mapping(bytes32 => bool)) private _allowedTargets;

    /// @param admin_ Timelock admin.
    /// @param guardian_ Emergency multisig.
    constructor(address admin_, address guardian_) {
        if (admin_ == address(0) || guardian_ == address(0)) revert ZeroAddress();
        admin = admin_;
        guardian = guardian_;
        _protect(address(this));
        emit AdminTransferred(admin_);
        emit GuardianSet(guardian_);
    }

    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin();
        _;
    }

    modifier onlyGuardianOrAdmin() {
        if (msg.sender != guardian && msg.sender != admin) revert NotGuardian();
        _;
    }

    // ------------------------------------------------------------------ views

    /// @inheritdoc IModuleRegistry
    function getModule(bytes32 moduleId) external view returns (address) {
        return _modules[moduleId];
    }

    /// @inheritdoc IModuleRegistry
    function isRegisteredModule(address module) public view returns (bool) {
        return _moduleRefCount[module] != 0;
    }

    /// @inheritdoc IModuleRegistry
    function isAllowedSwap(address router, bytes4 selector) external view returns (bool) {
        return !paused && _allowedSwapSelectors[router][selector];
    }

    /// @notice Whether `selector` is a token transfer/approval selector that may never be allowlisted for swaps.
    /// @dev Users approve the hub directly, so any selector that can spend an allowance granted *to the caller*
    ///      (ERC-20 / ERC-721 / ERC-1155 / DAI / ERC-1363 / ERC-777 / Permit2) is forbidden on every router.
    function isForbiddenSwapSelector(bytes4 selector) public pure returns (bool) {
        return selector == 0xa9059cbb // transfer(address,uint256)
            || selector == 0x23b872dd // transferFrom(address,address,uint256) (ERC-20 and ERC-721)
            || selector == 0x095ea7b3 // approve(address,uint256) (ERC-20 and ERC-721)
            || selector == 0x39509351 // increaseAllowance(address,uint256)
            || selector == 0xa22cb465 // setApprovalForAll(address,bool) (ERC-721 / ERC-1155)
            || selector == 0x42842e0e // safeTransferFrom(address,address,uint256)
            || selector == 0xb88d4fde // safeTransferFrom(address,address,uint256,bytes)
            || selector == 0xf242432a // safeTransferFrom(address,address,uint256,uint256,bytes) (ERC-1155)
            || selector == 0x2eb2c2d6 // safeBatchTransferFrom(...) (ERC-1155)
            || selector == 0xd505accf // permit(address,address,uint256,uint256,uint8,bytes32,bytes32) (EIP-2612)
            || selector == 0x8fcbaf0c // permit(address,address,uint256,uint256,bool,uint8,bytes32,bytes32) (DAI)
            || selector == 0xbb35783b // move(address,address,uint256) (DAI: spends allowance)
            || selector == 0xf2d5d56b // pull(address,uint256) (DAI: spends allowance)
            || selector == 0x79cc6790 // burnFrom(address,uint256)
            || selector == 0xd8fbe994 // transferFromAndCall(address,address,uint256) (ERC-1363)
            || selector == 0xc1d34b89 // transferFromAndCall(address,address,uint256,bytes) (ERC-1363)
            || selector == 0x62ad1b83 // operatorSend(address,address,uint256,bytes,bytes) (ERC-777)
            || selector == 0x36c78516 // Permit2 transferFrom(address,address,uint160,address)
            || selector == 0x0d58b1db // Permit2 transferFrom((address,address,uint160,address)[])
            || selector == 0x87517c45 // Permit2 approve(address,address,uint160,uint48)
            || selector == 0x2b67b570 // Permit2 permit(address,PermitSingle,bytes)
            || selector == 0x2a2d80d1 // Permit2 permit(address,PermitBatch,bytes)
            || selector == 0x30f28b7a // Permit2 permitTransferFrom(PermitTransferFrom,...)
            || selector == 0x137c29fe // Permit2 permitWitnessTransferFrom(PermitTransferFrom,...)
            || selector == 0xedd9444b // Permit2 permitTransferFrom(PermitBatchTransferFrom,...)
            || selector == 0xfe8ec1a7; // Permit2 permitWitnessTransferFrom(PermitBatchTransferFrom,...)
    }

    /// @inheritdoc IModuleRegistry
    function isAllowedFlashloanProvider(address provider, uint8 providerType) external view returns (bool) {
        return !paused && _allowedFlashloanProviders[provider][providerType];
    }

    /// @inheritdoc IModuleRegistry
    function isAllowedTarget(bytes32 kind, bytes32 key) external view returns (bool) {
        return _allowedTargets[kind][key];
    }

    /// @inheritdoc IModuleRegistry
    function isProtected(address target) external view returns (bool) {
        return _protected[target];
    }

    /// @inheritdoc IModuleRegistry
    function swapFeeConfig() external view returns (uint16 feeBps, address treasury_) {
        return (swapFeeBps, treasury);
    }

    // ------------------------------------------------------------------ admin

    /// @notice Permanently mark infrastructure (DeFiHub, Permit2, SafeWalletFactory) as non-router.
    function protectAddress(address target) external onlyAdmin {
        if (_routerSelectorCount[target] != 0) revert IsRouter(target);
        _protect(target);
    }

    /// @notice Register or replace a module implementation.
    function setModule(bytes32 moduleId, address module) external onlyAdmin {
        _setModule(moduleId, module);
    }

    /// @notice Register or replace a module implementation by name; the id is `keccak256(bytes(moduleIdName))`.
    /// @dev Same checks as `setModule(bytes32,address)`. Ids are case- and whitespace-sensitive:
    ///      "TokenModule" and "tokenmodule" are different modules.
    ///      Solidity callers: a string *literal* is also implicitly convertible to `bytes32`, so pass a `string`
    ///      variable or `string("...")` to select this overload (ABI / `cast send "setModule(string,address)"` is
    ///      unaffected).
    /// @return moduleId The derived id.
    function setModule(string calldata moduleIdName, address module) external onlyAdmin returns (bytes32 moduleId) {
        if (bytes(moduleIdName).length == 0) revert EmptyModuleName();
        moduleId = keccak256(bytes(moduleIdName));
        _setModule(moduleId, module);
        emit ModuleNamed(moduleId, moduleIdName);
    }

    /// @inheritdoc IModuleRegistry
    function moduleIdOf(string calldata name) external pure returns (bytes32) {
        return keccak256(bytes(name));
    }

    function _setModule(bytes32 moduleId, address module) private {
        if (module == address(0)) revert ZeroAddress();
        if (module.code.length == 0) revert NotContract(module);
        if (_protected[module]) revert ProtectedAddress(module);
        if (_routerSelectorCount[module] != 0) revert IsRouter(module);
        address old = _modules[moduleId];
        if (old != address(0)) --_moduleRefCount[old];
        _modules[moduleId] = module;
        ++_moduleRefCount[module];
        emit ModuleSet(moduleId, module);
    }

    /// @notice Allow a router selector. Rejects protected infrastructure, registered modules and token-moving
    ///         selectors (so a token contract can never be called as a "router" to transfer/approve hub funds).
    function setSwapSelector(address router, bytes4 selector, bool allowed) external onlyAdmin {
        if (allowed) {
            if (router == address(0)) revert ZeroAddress();
            if (isForbiddenSwapSelector(selector)) revert ForbiddenSelector(selector);
            if (_protected[router]) revert ProtectedAddress(router);
            if (isRegisteredModule(router)) revert ProtectedAddress(router);
            if (router.code.length == 0) revert NotContract(router);
        }
        _setSwapSelector(router, selector, allowed);
    }

    /// @notice Allow or disallow curated protocol targets (`kind` from `TargetKinds`; address keys are
    ///         `bytes32(uint256(uint160(target)))`, Morpho markets use the market id).
    function setAllowedTargets(bytes32 kind, bytes32[] calldata keys, bool allowed) external onlyAdmin {
        for (uint256 i; i < keys.length; ++i) {
            _setTarget(kind, keys[i], allowed);
        }
    }

    /// @notice Allow or disallow a flashloan provider for a provider type.
    function setFlashloanProvider(address provider, uint8 providerType, bool allowed) external onlyAdmin {
        if (provider == address(0)) revert ZeroAddress();
        if (allowed && _protected[provider]) revert ProtectedAddress(provider);
        _allowedFlashloanProviders[provider][providerType] = allowed;
        emit FlashloanProviderSet(provider, providerType, allowed);
    }

    /// @notice Configure the swap fee. A non-zero treasury is permanently protected (can never be a router).
    /// @param feeBps Fee in bps of swap output (`<= MAX_SWAP_FEE_BPS`); `0` disables fees.
    /// @param treasury_ Treasury contract (`address(0)` disables fees).
    function setSwapFee(uint16 feeBps, address treasury_) external onlyAdmin {
        if (feeBps > MAX_SWAP_FEE_BPS) revert FeeTooHigh(feeBps);
        if (treasury_ != address(0)) {
            if (treasury_.code.length == 0) revert NotContract(treasury_);
            if (_routerSelectorCount[treasury_] != 0) revert IsRouter(treasury_);
            if (!_protected[treasury_]) _protect(treasury_);
        }
        swapFeeBps = feeBps;
        treasury = treasury_;
        emit SwapFeeSet(feeBps, treasury_);
    }

    /// @notice Set the canonical Uniswap V3 factory used to verify flash pools.
    function setUniV3Factory(address factory) external onlyAdmin {
        uniV3Factory = factory;
        emit UniV3FactorySet(factory);
    }

    /// @notice Unpause (admin only; pausing is instant for the guardian).
    function unpause() external onlyAdmin {
        paused = false;
        emit PausedSet(false);
    }

    /// @notice Replace the guardian.
    function setGuardian(address guardian_) external onlyAdmin {
        if (guardian_ == address(0)) revert ZeroAddress();
        guardian = guardian_;
        emit GuardianSet(guardian_);
    }

    /// @notice Start a two-step admin transfer.
    function transferAdmin(address newAdmin) external onlyAdmin {
        pendingAdmin = newAdmin;
        emit AdminTransferStarted(newAdmin);
    }

    /// @notice Accept a pending admin transfer.
    function acceptAdmin() external {
        if (msg.sender != pendingAdmin) revert NotPendingAdmin();
        admin = msg.sender;
        pendingAdmin = address(0);
        emit AdminTransferred(msg.sender);
    }

    // ------------------------------------------------------------------ guardian

    /// @notice Instantly pause all execution (DeFiHub, swaps, flashloans).
    function pause() external onlyGuardianOrAdmin {
        paused = true;
        emit PausedSet(true);
    }

    /// @notice Instantly remove a module.
    function revokeModule(bytes32 moduleId) external onlyGuardianOrAdmin {
        address old = _modules[moduleId];
        if (old == address(0)) return;
        --_moduleRefCount[old];
        delete _modules[moduleId];
        emit ModuleRevoked(moduleId, old);
    }

    /// @notice Instantly revoke a router selector.
    function revokeRouterSelector(address router, bytes4 selector) external onlyGuardianOrAdmin {
        _setSwapSelector(router, selector, false);
    }

    /// @notice Instantly revoke a flashloan provider.
    function revokeFlashloanProvider(address provider, uint8 providerType) external onlyGuardianOrAdmin {
        _allowedFlashloanProviders[provider][providerType] = false;
        emit FlashloanProviderSet(provider, providerType, false);
    }

    /// @notice Instantly revoke a curated protocol target.
    function revokeTarget(bytes32 kind, bytes32 key) external onlyGuardianOrAdmin {
        _setTarget(kind, key, false);
    }

    // ------------------------------------------------------------------ internal

    function _setTarget(bytes32 kind, bytes32 key, bool allowed) private {
        if (key == bytes32(0)) revert ZeroAddress();
        _allowedTargets[kind][key] = allowed;
        emit TargetSet(kind, key, allowed);
    }

    function _setSwapSelector(address router, bytes4 selector, bool allowed) private {
        bool current = _allowedSwapSelectors[router][selector];
        if (current == allowed) return;
        _allowedSwapSelectors[router][selector] = allowed;
        if (allowed) ++_routerSelectorCount[router];
        else --_routerSelectorCount[router];
        emit SwapSelectorSet(router, selector, allowed);
    }

    function _protect(address target) private {
        if (target == address(0)) revert ZeroAddress();
        _protected[target] = true;
        emit AddressProtected(target);
    }
}
