// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title AsmLib
/// @notice Gas-optimised token / ETH primitives for the `*Asm` modules (patterns adapted from Solady SafeTransferLib).
/// @dev Semantics match OpenZeppelin SafeERC20 / Address used by the reference modules:
///      - transfer/approve succeed iff the call succeeds AND (returns `true` OR returns nothing from a contract);
///      - `forceApprove` retries via `approve(0)` for USDT-style tokens;
///      - failures revert with the same errors (`SafeERC20FailedOperation(token)`, `FailedCall()`).
///      All functions only use scratch space (0x00-0x3f) and restore the free-memory-pointer word they touch.
library AsmLib {
    /// @dev `SafeERC20FailedOperation(address)`.
    uint256 internal constant SAFE_ERC20_FAILED = 0x5274afe7;
    /// @dev `FailedCall()`.
    uint256 internal constant FAILED_CALL = 0xd6bda275;

    /// @notice Native ETH sentinel used by the `*Asm` modules (NOT `address(0)`, unlike the reference modules).
    address internal constant NATIVE = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    /// @notice Balance of the executing contract: ETH when `token == NATIVE`.
    function selfBalance(address token) internal view returns (uint256 bal) {
        assembly ("memory-safe") {
            switch token
            case 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE { bal := selfbalance() }
            default {
                mstore(0x00, 0x70a08231) // balanceOf(address)
                mstore(0x20, address())
                if iszero(and(gt(returndatasize(), 0x1f), staticcall(gas(), token, 0x1c, 0x24, 0x00, 0x20))) {
                    returndatacopy(0x00, 0x00, returndatasize())
                    revert(0x00, returndatasize())
                }
                bal := mload(0x00)
            }
        }
    }

    /// @notice ERC-20 balance of `account`.
    function balanceOf(address token, address account) internal view returns (uint256 bal) {
        assembly ("memory-safe") {
            mstore(0x00, 0x70a08231)
            mstore(0x20, account)
            if iszero(and(gt(returndatasize(), 0x1f), staticcall(gas(), token, 0x1c, 0x24, 0x00, 0x20))) {
                returndatacopy(0x00, 0x00, returndatasize())
                revert(0x00, returndatasize())
            }
            bal := mload(0x00)
        }
    }

    /// @notice `IERC20.transfer` with SafeERC20 semantics.
    function safeTransfer(address token, address to, uint256 amount) internal {
        assembly ("memory-safe") {
            mstore(0x14, to)
            mstore(0x34, amount)
            mstore(0x00, 0xa9059cbb000000000000000000000000) // transfer(address,uint256) at 0x10
            let success := call(gas(), token, 0, 0x10, 0x44, 0x00, 0x20)
            if iszero(and(eq(mload(0x00), 1), success)) {
                // Accept "no return data" only from a contract.
                if iszero(lt(or(iszero(extcodesize(token)), returndatasize()), success)) {
                    mstore(0x00, SAFE_ERC20_FAILED)
                    mstore(0x20, token)
                    revert(0x1c, 0x24)
                }
            }
            mstore(0x34, 0) // restore the free-memory-pointer bytes overwritten above
        }
    }

    /// @notice `IERC20.approve` with SafeERC20 `forceApprove` semantics (retry through zero).
    function forceApprove(address token, address spender, uint256 amount) internal {
        assembly ("memory-safe") {
            mstore(0x14, spender)
            mstore(0x34, amount)
            mstore(0x00, 0x095ea7b3000000000000000000000000) // approve(address,uint256) at 0x10
            let success := call(gas(), token, 0, 0x10, 0x44, 0x00, 0x20)
            if iszero(and(eq(mload(0x00), 1), success)) {
                if iszero(lt(or(iszero(extcodesize(token)), returndatasize()), success)) {
                    mstore(0x34, 0)
                    mstore(0x00, 0x095ea7b3000000000000000000000000)
                    pop(call(gas(), token, 0, 0x10, 0x44, codesize(), 0x00))
                    mstore(0x34, amount)
                    success := call(gas(), token, 0, 0x10, 0x44, 0x00, 0x20)
                    if iszero(and(eq(mload(0x00), 1), success)) {
                        if iszero(lt(or(iszero(extcodesize(token)), returndatasize()), success)) {
                            mstore(0x00, SAFE_ERC20_FAILED)
                            mstore(0x20, token)
                            revert(0x1c, 0x24)
                        }
                    }
                }
            }
            mstore(0x34, 0)
        }
    }

    /// @notice Send ETH, forwarding all gas (matches `Address.sendValue`).
    function sendETH(address to, uint256 amount) internal {
        assembly ("memory-safe") {
            if iszero(call(gas(), to, amount, codesize(), 0x00, codesize(), 0x00)) {
                mstore(0x00, FAILED_CALL)
                revert(0x1c, 0x04)
            }
        }
    }

    /// @notice Send `amount` of `token` (`NATIVE` = ETH).
    function send(address token, address to, uint256 amount) internal {
        if (token == NATIVE) sendETH(to, amount);
        else safeTransfer(token, to, amount);
    }

    /// @notice Revert with the last call's return data.
    function bubble() internal pure {
        assembly ("memory-safe") {
            returndatacopy(0x00, 0x00, returndatasize())
            revert(0x00, returndatasize())
        }
    }
}
