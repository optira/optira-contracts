// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Wrapped Ether.
interface IWETH {
    /// @notice Wrap msg.value.
    function deposit() external payable;
    /// @notice Unwrap `amount`.
    function withdraw(uint256 amount) external;
}

/// @notice Uniswap Permit2 (subset).
interface IPermit2 {
    struct TokenPermissions {
        address token;
        uint256 amount;
    }

    struct PermitTransferFrom {
        TokenPermissions permitted;
        uint256 nonce;
        uint256 deadline;
    }

    struct SignatureTransferDetails {
        address to;
        uint256 requestedAmount;
    }

    /// @notice Signature-based transfer.
    function permitTransferFrom(
        PermitTransferFrom calldata permit,
        SignatureTransferDetails calldata transferDetails,
        address owner,
        bytes calldata signature
    ) external;

    /// @notice Signature-based transfer that also commits to arbitrary typed `witness` data.
    function permitWitnessTransferFrom(
        PermitTransferFrom calldata permit,
        SignatureTransferDetails calldata transferDetails,
        address owner,
        bytes32 witness,
        string calldata witnessTypeString,
        bytes calldata signature
    ) external;

    /// @notice Allowance-based transfer (requires prior `approve` on Permit2 for msg.sender).
    function transferFrom(address from, address to, uint160 amount, address token) external;
}
