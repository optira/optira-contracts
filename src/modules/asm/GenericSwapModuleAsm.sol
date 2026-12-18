// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseModule} from "../BaseModule.sol";
import {IGenericSwapActions} from "../common/GenericSwapModule.sol";
import {AsmLib} from "./AsmLib.sol";

/// @title GenericSwapModuleAsm
/// @notice Gas-optimised drop-in for `GenericSwapModule`: same action ABI (`IGenericSwapActions.swap`), same
///         checks, same order, same errors. Register it under the swap module id instead of the reference one.
///         ONE difference: native ETH is `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` (`AsmLib.NATIVE`) for
///         `tokenIn` / `tokenOut`, not `address(0)`; `address(0)` as a token reverts with `InvalidToken`.
///         Fees in ETH are still booked in the Treasury under `address(0)` (the Treasury's own convention).
/// @dev Savings come from: no `abi.decode` of the params struct (head copied with one `calldatacopy`, swap data
///      copied once and patched in place), raw `staticcall`s to the registry, raw ERC-20 calls (AsmLib), and no
///      memory re-encoding of router calldata. The reference implementation remains the readable spec; both are
///      run against the same test suites.
contract GenericSwapModuleAsm is BaseModule {
    // Identical declarations to GenericSwapModule so revert data is byte-for-byte the same.
    error RouterNotAllowed(address router, bytes4 selector);
    error SameToken();
    error PatchOutOfBounds(uint256 offset);
    error OverSpent(uint256 spent, uint256 maxAmountIn);
    error SwapFailed();
    error SwapExpired(uint256 deadline, uint256 timestamp);
    error EthTransferFailed();
    error InvalidCalldata();
    error InvalidToken(address token);

    /// @notice Emitted per swap that paid a fee.
    event SwapFeeCharged(address indexed token, uint256 indexed partnerId, uint256 fee);

    uint256 internal constant BPS = 10_000;

    /// @dev Decoded params. The first 10 words mirror the ABI head of `SwapParams`, so they are filled by a
    ///      single `calldatacopy`; `dataPtr`/`dataLen` point at the in-memory (patchable) router calldata.
    struct P {
        address router;
        address tokenIn;
        address tokenOut;
        uint256 amountIn;
        uint256 maxAmountIn;
        uint256 minAmountOut;
        uint256 deadline;
        uint256 partnerId;
        address recipient;
        uint256 patchOffset;
        uint256 dataPtr;
        uint256 dataLen;
    }

    /// @param hub DeFiHub.
    /// @param registry ModuleRegistry.
    constructor(address hub, address registry) BaseModule(hub, registry) {}

    /// @inheritdoc BaseModule
    function _dispatch(bytes4 a, bytes calldata args) internal override returns (bytes32) {
        if (a != IGenericSwapActions.swap.selector) revert UnknownAction(a);
        return bytes32(_swap(_decode(args)));
    }

    // ------------------------------------------------------------------ decoding

    /// @dev Strict decode of `abi.encode(SwapParams)` (same acceptance as `abi.decode`: bounds + clean addresses).
    function _decode(bytes calldata args) private pure returns (P memory p) {
        assembly ("memory-safe") {
            let len := args.length
            if lt(len, 0x20) {
                mstore(0x00, 0x8129bbcd) // InvalidCalldata()
                revert(0x1c, 0x04)
            }
            let tupleOff := calldataload(args.offset)
            // Head = 11 words (10 static + swapData offset).
            if or(gt(tupleOff, 0xffffffff), gt(add(tupleOff, 0x160), len)) {
                mstore(0x00, 0x8129bbcd)
                revert(0x1c, 0x04)
            }
            let base := add(args.offset, tupleOff)
            calldatacopy(p, base, 0x140)
            // Addresses must be clean (abi.decode semantics).
            if shr(160, or(or(mload(p), mload(add(p, 0x20))), or(mload(add(p, 0x40)), mload(add(p, 0x100))))) {
                mstore(0x00, 0x8129bbcd)
                revert(0x1c, 0x04)
            }
            let dataOff := calldataload(add(base, 0x140))
            if gt(dataOff, 0xffffffff) {
                mstore(0x00, 0x8129bbcd)
                revert(0x1c, 0x04)
            }
            let lenPos := add(tupleOff, dataOff)
            if gt(add(lenPos, 0x20), len) {
                mstore(0x00, 0x8129bbcd)
                revert(0x1c, 0x04)
            }
            let dataLen := calldataload(add(args.offset, lenPos))
            if or(gt(dataLen, 0xffffffff), gt(add(add(lenPos, 0x20), dataLen), len)) {
                mstore(0x00, 0x8129bbcd)
                revert(0x1c, 0x04)
            }
            // Copy router calldata to fresh memory (patched in place later).
            let ptr := mload(0x40)
            calldatacopy(ptr, add(add(args.offset, lenPos), 0x20), dataLen)
            mstore(0x40, add(ptr, and(add(dataLen, 0x1f), not(0x1f))))
            mstore(add(p, 0x140), ptr)
            mstore(add(p, 0x160), dataLen)
        }
    }

    // ------------------------------------------------------------------ swap

    function _swap(P memory p) private returns (uint256 net) {
        if (block.timestamp > p.deadline) revert SwapExpired(p.deadline, block.timestamp);
        if (p.tokenIn == p.tokenOut) revert SameToken();
        if (p.tokenIn == address(0)) revert InvalidToken(address(0));
        if (p.tokenOut == address(0)) revert InvalidToken(address(0));

        if (p.amountIn == type(uint256).max) p.amountIn = AsmLib.selfBalance(p.tokenIn);
        if (p.amountIn > p.maxAmountIn) revert OverSpent(p.amountIn, p.maxAmountIn);
        _patch(p);

        uint256 inBefore = AsmLib.selfBalance(p.tokenIn);
        uint256 outBefore = AsmLib.selfBalance(p.tokenOut);
        _callRouter(p);

        uint256 spent;
        uint256 received;
        {
            uint256 inAfter = AsmLib.selfBalance(p.tokenIn);
            uint256 outAfter = AsmLib.selfBalance(p.tokenOut);
            unchecked {
                spent = inBefore > inAfter ? inBefore - inAfter : 0;
                received = outAfter > outBefore ? outAfter - outBefore : 0;
            }
        }
        if (spent > p.maxAmountIn) revert OverSpent(spent, p.maxAmountIn);

        (uint256 feeBps, address treasury) = _feeConfig();
        uint256 fee;
        if (feeBps != 0 && treasury != address(0)) fee = received * feeBps / BPS; // feeBps <= 100: no overflow risk
        unchecked {
            net = received - fee;
        }
        if (net < p.minAmountOut) revert InsufficientOutput(net, p.minAmountOut);

        if (fee != 0) {
            _payFee(p.tokenOut, treasury, fee, p.partnerId);
            emit SwapFeeCharged(p.tokenOut, p.partnerId, fee);
        }
        address to = _recipient(p.recipient);
        if (net != 0 && to != address(this)) {
            if (p.tokenOut == AsmLib.NATIVE) _sendEthOrRevert(to, net);
            else AsmLib.safeTransfer(p.tokenOut, to, net);
        }
    }

    function _patch(P memory p) private pure {
        uint256 offset = p.patchOffset;
        if (offset == type(uint256).max) return;
        if (offset < 4 || offset > p.dataLen || p.dataLen - offset < 32) revert PatchOutOfBounds(offset);
        uint256 ptr = p.dataPtr;
        uint256 amount = p.amountIn;
        assembly ("memory-safe") {
            mstore(add(ptr, offset), amount)
        }
    }

    /// @dev `(router, selector)` allowlist enforced on the exact (post-patch) calldata right before approve + call.
    function _callRouter(P memory p) private {
        address router = p.router;
        address tokenIn = p.tokenIn;
        uint256 amountIn = p.amountIn;
        uint256 ptr = p.dataPtr;
        uint256 len = p.dataLen;
        if (len < 4) revert RouterNotAllowed(router, bytes4(0));
        bytes4 selector;
        assembly ("memory-safe") {
            selector := and(mload(ptr), 0xffffffff00000000000000000000000000000000000000000000000000000000)
        }
        _requireAllowedRouter(router, selector);
        bool native = tokenIn == AsmLib.NATIVE;
        if (!native) AsmLib.forceApprove(tokenIn, router, amountIn);
        bool ok;
        assembly ("memory-safe") {
            ok := call(gas(), router, mul(native, amountIn), ptr, len, codesize(), 0x00)
        }
        if (!ok) {
            assembly ("memory-safe") {
                if iszero(returndatasize()) {
                    mstore(0x00, 0x81ceff30) // SwapFailed()
                    revert(0x1c, 0x04)
                }
                let m := mload(0x40)
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
        }
        if (!native) AsmLib.forceApprove(tokenIn, router, 0);
    }

    // ------------------------------------------------------------------ registry / treasury (raw calls)

    /// @dev `isAllowedSwap(router, selector)` + `_checkTarget(router)` in raw staticcalls.
    function _requireAllowedRouter(address router, bytes4 selector) private view {
        address registry = address(MODULE_REGISTRY);
        address hub = HUB_SELF;
        assembly ("memory-safe") {
            let m := mload(0x40)
            // isAllowedSwap(address,bytes4)
            mstore(m, 0xf9825ab7)
            mstore(add(m, 0x20), router)
            mstore(add(m, 0x40), selector)
            if iszero(and(gt(returndatasize(), 0x1f), staticcall(gas(), registry, add(m, 0x1c), 0x44, 0x00, 0x20))) {
                if returndatasize() {
                    returndatacopy(m, 0x00, returndatasize())
                    revert(m, returndatasize())
                }
                mstore(0x00, 0)
            }
            let allowed := mload(0x00)
            if iszero(allowed) {
                mstore(m, 0xff3e81d0) // RouterNotAllowed(address,bytes4)
                mstore(add(m, 0x20), router)
                mstore(add(m, 0x40), selector)
                revert(add(m, 0x1c), 0x44)
            }
            let forbidden := or(eq(router, registry), eq(router, hub))
            if iszero(forbidden) {
                // isProtected(address)
                mstore(m, 0xce35de95)
                mstore(add(m, 0x20), router)
                if iszero(staticcall(gas(), registry, add(m, 0x1c), 0x24, 0x00, 0x20)) {
                    returndatacopy(m, 0x00, returndatasize())
                    revert(m, returndatasize())
                }
                forbidden := mload(0x00)
            }
            if iszero(forbidden) {
                // isRegisteredModule(address)
                mstore(m, 0x0bcd4ebb)
                mstore(add(m, 0x20), router)
                if iszero(staticcall(gas(), registry, add(m, 0x1c), 0x24, 0x00, 0x20)) {
                    returndatacopy(m, 0x00, returndatasize())
                    revert(m, returndatasize())
                }
                forbidden := mload(0x00)
            }
            if forbidden {
                mstore(m, 0xd961aafe) // ForbiddenTarget(address)
                mstore(add(m, 0x20), router)
                revert(add(m, 0x1c), 0x24)
            }
        }
    }

    /// @dev `swapFeeConfig()` -> (feeBps, treasury).
    function _feeConfig() private view returns (uint256 feeBps, address treasury) {
        address registry = address(MODULE_REGISTRY);
        assembly ("memory-safe") {
            mstore(0x00, 0xd6bf50dc) // swapFeeConfig()
            if iszero(and(gt(returndatasize(), 0x3f), staticcall(gas(), registry, 0x1c, 0x04, 0x00, 0x40))) {
                let m := mload(0x40)
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
            feeBps := mload(0x00)
            treasury := mload(0x20)
        }
    }

    /// @dev Transfer `fee` to the treasury and call `notifyFee(token, partnerId)` (ETH attached for native).
    ///      The Treasury books ETH under `address(0)`, so `NATIVE` is translated at this boundary.
    function _payFee(address token, address treasury, uint256 fee, uint256 partnerId) private {
        uint256 value;
        if (token == AsmLib.NATIVE) {
            value = fee;
            token = address(0);
        } else {
            AsmLib.safeTransfer(token, treasury, fee);
        }
        assembly ("memory-safe") {
            let m := mload(0x40)
            mstore(m, 0xf706bf28) // notifyFee(address,uint256)
            mstore(add(m, 0x20), token)
            mstore(add(m, 0x40), partnerId)
            if iszero(call(gas(), treasury, value, add(m, 0x1c), 0x44, 0x00, 0x00)) {
                returndatacopy(m, 0x00, returndatasize())
                revert(m, returndatasize())
            }
        }
    }

    function _sendEthOrRevert(address to, uint256 amount) private {
        bool ok;
        assembly ("memory-safe") {
            ok := call(gas(), to, amount, codesize(), 0x00, codesize(), 0x00)
        }
        if (!ok) revert EthTransferFailed();
    }
}
