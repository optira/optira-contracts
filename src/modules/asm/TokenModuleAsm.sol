// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseModule} from "../BaseModule.sol";
import {ITokenActions} from "../../interfaces/IModuleActions.sol";
import {IPermit2} from "../../interfaces/external/ITokens.sol";
import {AsmLib} from "./AsmLib.sol";

/// @title TokenModuleAsm
/// @notice Gas-optimised drop-in for `TokenModule`: same action ABI (`ITokenActions`), same semantics, same errors.
///         Extension: `sweepToken` / `sendToken` accept the native sentinel
///         `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` (`AsmLib.NATIVE`) to move ETH. `address(0)` is never ETH here.
/// @dev Savings: dispatch on raw selector words, no `abi.decode` into memory (static args read with
///      `calldataload`, Permit2 structs/bytes used as calldata pointers), raw ERC-20 / WETH / Permit2
///      calls (AsmLib). SELF-mode pulls are a raw `transferFrom(actor, hub, amount)` (the hub is the spender). Safe-mode pulls reuse BaseModule's `execTransactionFromModule` path unchanged.
contract TokenModuleAsm is BaseModule {
    /// @notice Permit2 signature pulls are for EOAs / ERC-1271 wallets in SELF mode (Safes transfer directly).
    error Permit2SelfModeOnly();
    error InvalidCalldata();
    /// @notice Permit2 is not configured for this deployment.
    error Permit2Unavailable();
    /// @notice ERC-20 `transferFrom` returned false or targeted a non-contract (SafeERC20 semantics).
    error PullFailed(address token);

    /// @notice Wrapped Ether.
    address public immutable WETH;
    /// @notice Uniswap Permit2 (`address(0)` disables Permit2 pulls).
    address public immutable PERMIT2;

    /// @param hub DeFiHub.
    /// @param registry ModuleRegistry.
    /// @param weth WETH9.
    /// @param permit2 Uniswap Permit2.
    constructor(address hub, address registry, address weth, address permit2) BaseModule(hub, registry) {
        WETH = weth;
        PERMIT2 = permit2;
    }

    /// @inheritdoc BaseModule
    function _dispatch(bytes4 a, bytes calldata args) internal override returns (bytes32) {
        if (a == ITokenActions.pullERC20.selector) {
            _need(args, 2);
            address token = _addr(args, 0);
            uint256 amount = _word(args, 1);
            if (amount == type(uint256).max) amount = AsmLib.balanceOf(token, _actor());
            _pull(token, amount);
            return bytes32(amount);
        }
        if (a == ITokenActions.sweepToken.selector) {
            _need(args, 2);
            address token = _addr(args, 0);
            uint256 bal = AsmLib.selfBalance(token); // NATIVE = ETH
            address to = _recipient(_addr(args, 1));
            if (bal != 0 && to != address(this)) AsmLib.send(token, to, bal);
            return bytes32(bal);
        }
        if (a == ITokenActions.sendToken.selector) {
            _need(args, 3);
            address token = _addr(args, 0);
            uint256 amount = _word(args, 1);
            if (amount == type(uint256).max) amount = AsmLib.selfBalance(token);
            address to = _recipient(_addr(args, 2));
            if (amount != 0 && to != address(this)) AsmLib.send(token, to, amount); // NATIVE = ETH
            return bytes32(amount);
        }
        if (a == ITokenActions.sweepETH.selector) {
            _need(args, 1);
            address to = _recipient(_addr(args, 0));
            uint256 bal = address(this).balance;
            if (bal != 0 && to != address(this)) AsmLib.sendETH(to, bal);
            return bytes32(bal);
        }
        if (a == ITokenActions.wrapETH.selector) {
            _need(args, 1);
            uint256 amount = _word(args, 0);
            if (amount == type(uint256).max) amount = address(this).balance;
            _weth(0xd0e30db0, amount, amount); // deposit()
            return bytes32(amount);
        }
        if (a == ITokenActions.unwrapETH.selector) {
            _need(args, 1);
            uint256 amount = _word(args, 0);
            if (amount == type(uint256).max) amount = AsmLib.balanceOf(WETH, address(this));
            _weth(0x2e1a7d4d, amount, 0); // withdraw(uint256)
            return bytes32(amount);
        }
        if (a == ITokenActions.pullERC721.selector) {
            _need(args, 2);
            address collection = _addr(args, 0);
            uint256 tokenId = _word(args, 1);
            _pullNftFromActor(collection, tokenId);
            return bytes32(tokenId);
        }
        if (a == ITokenActions.permit2Transfer.selector) return _permit2(args);
        if (a == ITokenActions.eip2612Permit.selector) return _eip2612(args);
        revert UnknownAction(a);
    }

    // ------------------------------------------------------------------ pulls

    /// @dev Same routing as BaseModule._pullFromActor; SELF mode is a raw `transferFrom(actor, hub, amount)`
    ///      with SafeERC20 return handling (no return data => token must have code; else must decode to true).
    function _pull(address token, uint256 amount) private {
        if (amount == 0 || _actorIsSelf()) return;
        if (_isSafeMode()) {
            _pullFromActor(token, amount); // Safe module path (unchanged, rarely hot)
            return;
        }
        if (!_inHub()) revert HubContextRequired();
        address actor = _actor();
        bool ok;
        assembly ("memory-safe") {
            let m := mload(0x40)
            mstore(m, 0x23b872dd) // transferFrom(address,address,uint256)
            mstore(add(m, 0x20), actor)
            mstore(add(m, 0x40), address())
            mstore(add(m, 0x60), amount)
            mstore(0x00, 0)
            if iszero(call(gas(), token, 0, add(m, 0x1c), 0x64, 0x00, 0x20)) {
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
            // SafeERC20: empty return => require code; otherwise the first word must be exactly 1.
            switch returndatasize()
            case 0 { ok := gt(extcodesize(token), 0) }
            default { ok := and(gt(returndatasize(), 0x1f), eq(mload(0x00), 1)) }
        }
        if (!ok) revert PullFailed(token);
    }

    /// @dev Permit2 signature transfer with the hub as spender. Struct/bytes stay in calldata.
    function _permit2(bytes calldata args) private returns (bytes32) {
        if (_isSafeMode() || !_inHub()) revert Permit2SelfModeOnly();
        // Head layout: permit (4 static words: token, amount, nonce, deadline) | signature offset.
        IPermit2.PermitTransferFrom calldata permit;
        assembly ("memory-safe") {
            permit := args.offset
        }
        _need(args, 5);
        bytes calldata sig = _dyn(args, 4);
        if (_word(args, 0) >> 160 != 0) revert InvalidCalldata();
        if (PERMIT2 == address(0)) revert Permit2Unavailable();
        IPermit2(PERMIT2).permitTransferFrom(
            permit,
            IPermit2.SignatureTransferDetails({to: address(this), requestedAmount: permit.permitted.amount}),
            _actor(),
            sig
        );
        return bytes32(_word(args, 1));
    }

    /// @dev EIP-2612 permit with the hub as spender (front-run tolerant), returns resulting allowance.
    function _eip2612(bytes calldata args) private returns (bytes32 allowance) {
        _need(args, 6);
        address token = _addr(args, 0);
        if (_word(args, 3) >> 8 != 0) revert InvalidCalldata(); // uint8 v
        address actor = _actor();
        address spender = HUB_SELF;
        assembly ("memory-safe") {
            let m := mload(0x40)
            // permit(owner, spender, value, deadline, v, r, s); value/deadline/v/r/s are args words 1..5.
            mstore(m, 0xd505accf)
            mstore(add(m, 0x20), actor)
            mstore(add(m, 0x40), spender)
            calldatacopy(add(m, 0x60), add(args.offset, 0x20), 0xa0)
            pop(call(gas(), token, 0, add(m, 0x1c), 0xe4, 0x00, 0x00)) // try { } catch { }
            // allowance(owner, spender)
            mstore(m, 0xdd62ed3e)
            if iszero(and(gt(returndatasize(), 0x1f), staticcall(gas(), token, add(m, 0x1c), 0x44, 0x00, 0x20))) {
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
            allowance := mload(0x00)
        }
    }

    // ------------------------------------------------------------------ helpers

    function _weth(uint256 selector, uint256 arg, uint256 value) private {
        address weth = WETH;
        assembly ("memory-safe") {
            mstore(0x00, selector)
            mstore(0x20, arg)
            // deposit() ignores the trailing word; withdraw(uint256) reads it.
            if iszero(call(gas(), weth, value, 0x1c, 0x24, 0x00, 0x00)) {
                let m := mload(0x40)
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
        }
    }

    /// @dev Require at least `words` ABI head words.
    function _need(bytes calldata args, uint256 words) private pure {
        if (args.length < words * 32) revert InvalidCalldata();
    }

    function _word(bytes calldata args, uint256 i) private pure returns (uint256 w) {
        assembly ("memory-safe") {
            w := calldataload(add(args.offset, shl(5, i)))
        }
    }

    /// @dev Address arg with `abi.decode` cleanliness check.
    function _addr(bytes calldata args, uint256 i) private pure returns (address a) {
        uint256 w = _word(args, i);
        if (w >> 160 != 0) revert InvalidCalldata();
        a = address(uint160(w));
    }

    /// @dev Dynamic `bytes`/`string` arg at head word `i`, bounds-checked like `abi.decode`.
    function _dyn(bytes calldata args, uint256 i) private pure returns (bytes calldata out) {
        uint256 off = _word(args, i);
        if (off > 0xffffffff || off + 32 > args.length) revert InvalidCalldata();
        uint256 len;
        assembly ("memory-safe") {
            len := calldataload(add(args.offset, off))
        }
        if (len > 0xffffffff || off + 32 + len > args.length) revert InvalidCalldata();
        out = args[off + 32:off + 32 + len];
    }
}
