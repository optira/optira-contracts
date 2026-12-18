// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IModule} from "../interfaces/IModule.sol";
import {IModuleRegistry} from "../interfaces/IModuleRegistry.sol";
import {HubTypes} from "../interfaces/IDeFiHub.sol";
import {ISafe, SafeOperation} from "../interfaces/external/ISafe.sol";
import {TransientStorage} from "../core/libraries/TransientStorage.sol";

/// @title BaseModule
/// @notice Shared context helpers for stateless modules.
/// @dev Execution contexts (all via DELEGATECALL):
///      1. Hub context: `address(this) == HUB_SELF`. Actor is an EOA/contract (SELF) or a Safe (`isSafeMode`).
///         Actor funds are pulled by the hub itself (the hub is the ERC-20 / ERC-721 / Permit2 spender users
///         approve) or, for Safes, by the Safe's `execTransactionFromModule`. Pulls are only ever *from the
///         authenticated actor* to the hub; no module may take a `from` address from recipe data.
///      2. Actor context: `address(this) == activeActor` (Safe via `executeAsSafeDelegate`, or a smart wallet
///         DELEGATECALLing DeFiHub). The module acts as the actor directly.
///      Modules hold no storage and must never be called directly.
abstract contract BaseModule is IModule {
    using SafeERC20 for IERC20;

    /// @notice DeFiHub address.
    address public immutable HUB_SELF;
    /// @notice Module registry.
    IModuleRegistry public immutable MODULE_REGISTRY;
    address internal immutable MODULE_SELF = address(this);

    constructor(address hub, address registry) {
        HUB_SELF = hub;
        MODULE_REGISTRY = IModuleRegistry(registry);
    }

    /// @inheritdoc IModule
    function executeStep(bytes calldata data) external payable returns (bytes32) {
        if (address(this) == MODULE_SELF) revert OnlyDelegateCall();
        if (TransientStorage.activeActor() == address(0)) revert ActorContextRequired();
        return _dispatch(bytes4(data[:4]), data[4:]);
    }

    /// @dev Route an action selector to its implementation.
    function _dispatch(bytes4 action, bytes calldata args) internal virtual returns (bytes32);

    // ------------------------------------------------------------------ context

    function _actor() internal view returns (address) {
        return TransientStorage.activeActor();
    }

    function _isSafeMode() internal view returns (bool) {
        return TransientStorage.isSafeMode();
    }

    function _inHub() internal view returns (bool) {
        return address(this) == HUB_SELF;
    }

    /// @dev Whether the executing contract is the actor itself (Safe delegate / smart-wallet DELEGATECALL).
    function _actorIsSelf() internal view returns (bool) {
        return address(this) == _actor();
    }

    /// @dev `address(0)` => actor, `HubTypes.THIS` => executing contract, else as given.
    function _recipient(address r) internal view returns (address) {
        if (r == address(0)) return _actor();
        if (r == HubTypes.THIS) return address(this);
        return r;
    }

    /// @dev `type(uint256).max` => full balance of the executing contract.
    function _amountOrBalance(address token, uint256 amount) internal view returns (uint256) {
        if (amount != type(uint256).max) return amount;
        return token == address(0) ? address(this).balance : IERC20(token).balanceOf(address(this));
    }

    // ------------------------------------------------------------------ actor interaction

    /// @dev Move `amount` of `token` from the actor to the executing contract.
    ///      SELF mode spends the actor's allowance *to the hub* (`transferFrom(actor, hub, amount)`); `from` is
    ///      always the authenticated actor, so one user's approval can never be spent by another user's recipe.
    function _pullFromActor(address token, uint256 amount) internal {
        if (amount == 0 || _actorIsSelf()) return;
        if (_isSafeMode()) {
            _safeCall(token, 0, abi.encodeCall(IERC20.transfer, (address(this), amount)));
        } else if (_inHub()) {
            IERC20(token).safeTransferFrom(_actor(), address(this), amount);
        } else {
            revert HubContextRequired();
        }
    }

    /// @dev Move ERC-721 `tokenId` from the actor to the executing contract.
    function _pullNftFromActor(address collection, uint256 tokenId) internal {
        if (_actorIsSelf()) return;
        if (_isSafeMode()) {
            _safeCall(
                collection,
                0,
                abi.encodeWithSignature("transferFrom(address,address,uint256)", _actor(), address(this), tokenId)
            );
        } else if (_inHub()) {
            // Reverts unless the actor owns `tokenId` and approved the hub (token or operator approval).
            IERC721(collection).transferFrom(_actor(), address(this), tokenId);
        } else {
            revert HubContextRequired();
        }
    }

    /// @dev Allowlist for calls made with the actor's authority (`_callAsActor`, `_takerCall`).
    ///      Such calls run as the Safe (`execTransactionFromModule`) or as the actor itself, so an unchecked target
    ///      or selector would let a recipe make the actor do anything (e.g. `token.approve(attacker, max)`).
    ///      Fail-closed: modules that use these helpers must override and accept only the exact protocol
    ///      entrypoints on verified protocol contracts (overrides may also revert with a more specific error).
    function _isAllowedActorCall(address, bytes4) internal view virtual returns (bool) {
        return false;
    }

    function _checkActorCall(address target, bytes memory data) private view {
        bytes4 selector = data.length >= 4 ? bytes4(data) : bytes4(0);
        if (!_isAllowedActorCall(target, selector)) revert ForbiddenActorCall(target, selector);
    }

    /// @dev Perform a call *as the actor*: direct when executing as the actor, via the Safe module otherwise.
    ///      `target` / selector are validated by `_isAllowedActorCall`.
    function _callAsActor(address target, bytes memory data) internal returns (bytes memory) {
        _checkActorCall(target, data);
        if (_actorIsSelf()) {
            (bool ok, bytes memory ret) = target.call(data);
            if (!ok) _bubble(ret);
            return ret;
        }
        if (!_isSafeMode()) revert ActorContextRequired();
        return _safeCall(target, 0, data);
    }

    /// @dev Call a protocol entrypoint that acts on the actor's position.
    ///      Safe (hub context): executed *by the Safe* so `msg.sender == actor` and no delegation is needed.
    ///      Otherwise: called directly; the protocol enforces that the executing contract is the actor or was
    ///      delegated by it. Callers must pass the actor (never a user-supplied address) as the position owner.
    ///      `target` / selector are validated by `_isAllowedActorCall`.
    function _takerCall(address target, bytes memory data) internal returns (bytes memory ret) {
        _checkActorCall(target, data);
        if (_isSafeMode() && !_actorIsSelf()) return _safeCall(target, 0, data);
        bool ok;
        (ok, ret) = target.call(data);
        if (!ok) _bubble(ret);
    }

    /// @dev Require `owner` (position owner reported by the protocol) to be the active actor.
    function _requireActorOwns(address owner) internal view {
        if (owner != _actor()) revert NotPositionOwner(owner);
    }

    function _safeCall(address target, uint256 value, bytes memory data) internal returns (bytes memory ret) {
        if (!_inHub()) revert HubContextRequired();
        bool ok;
        (ok, ret) = ISafe(_actor()).execTransactionFromModuleReturnData(target, value, data, SafeOperation.CALL);
        if (!ok) {
            if (ret.length == 0) revert SafeCallFailed();
            _bubble(ret);
        }
        // Tokens like USDT return nothing; others return bool.
        if (ret.length == 32 && target.code.length != 0 && bytes4(data) == IERC20.transfer.selector) {
            if (!abi.decode(ret, (bool))) revert SafeCallFailed();
        }
    }

    // ------------------------------------------------------------------ token helpers

    /// @dev Exact approval for one interaction; pair with `_resetApproval`.
    function _approve(address token, address spender, uint256 amount) internal {
        IERC20(token).forceApprove(spender, amount);
    }

    function _resetApproval(address token, address spender) internal {
        IERC20(token).forceApprove(spender, 0);
    }

    function _send(address token, address to, uint256 amount) internal {
        if (amount == 0 || to == address(this)) return;
        IERC20(token).safeTransfer(to, amount);
    }

    function _balance(address token) internal view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }

    /// @dev Forbid interacting with core infrastructure (registry, hub, Permit2 and other protected addresses)
    ///      from generic paths. The hub holds user approvals, so Permit2 must be registry-protected at deploy.
    function _checkTarget(address target) internal view {
        if (
            target == address(MODULE_REGISTRY) || target == HUB_SELF || MODULE_REGISTRY.isProtected(target)
                || MODULE_REGISTRY.isRegisteredModule(target)
        ) revert ForbiddenTarget(target);
    }

    /// @dev Require a curated protocol target to be allowlisted in the registry (`kind` from `TargetKinds`).
    function _requireAllowedTarget(bytes32 kind, bytes32 key) internal view {
        if (!MODULE_REGISTRY.isAllowedTarget(kind, key)) revert TargetNotAllowed(kind, key);
    }

    /// @dev Address variant of `_requireAllowedTarget`.
    function _requireAllowedTarget(bytes32 kind, address target) internal view {
        _requireAllowedTarget(kind, bytes32(uint256(uint160(target))));
    }

    function _bubble(bytes memory ret) internal pure {
        if (ret.length == 0) revert SafeCallFailed();
        assembly ("memory-safe") {
            revert(add(ret, 32), mload(ret))
        }
    }
}
