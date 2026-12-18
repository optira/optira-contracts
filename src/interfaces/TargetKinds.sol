// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title TargetKinds
/// @notice Namespaces for `IModuleRegistry.isAllowedTarget(kind, key)`: curated protocol targets that cannot be
///         verified onchain through a canonical factory / registry.
/// @dev Address targets use `key = bytes32(uint256(uint160(target)))` (see `TargetKinds.key`).
///      Policy: any action that hands executing-contract funds / approvals to the target, or opens new exposure
///      (deposit, supply, borrow, add liquidity, enable collateral, Pendle sells), requires an allowlisted target.
///      Pure exits that only pull value out of the actor's own position (ERC-4626 withdraw/redeem, Morpho
///      withdraw/repay on canonical Morpho, V4 decrease/collect/burn, Aave V4 withdraw) stay open, so a delisting
///      never traps funds behind the hub.
library TargetKinds {
    /// @notice ERC-4626 vaults accepted for deposit / mint.
    bytes32 internal constant ERC4626_VAULT = keccak256("defihub.target.ERC4626_VAULT");
    /// @notice Pendle markets (all market-based actions).
    bytes32 internal constant PENDLE_MARKET = keccak256("defihub.target.PENDLE_MARKET");
    /// @notice Pendle YTs accepted for `mintPyFromToken`.
    bytes32 internal constant PENDLE_YT = keccak256("defihub.target.PENDLE_YT");
    /// @notice Uniswap V4 hooks accepted when adding liquidity (`hooks == address(0)` is always accepted).
    bytes32 internal constant UNIV4_HOOK = keccak256("defihub.target.UNIV4_HOOK");
    /// @notice Morpho Blue market ids (`keccak256(abi.encode(MarketParams))`) accepted for supply / borrow.
    bytes32 internal constant MORPHO_MARKET = keccak256("defihub.target.MORPHO_MARKET");
    /// @notice Aave V4 spokes accepted for supply / borrow / enabling collateral.
    bytes32 internal constant AAVE_V4_SPOKE = keccak256("defihub.target.AAVE_V4_SPOKE");

    /// @notice Registry key of an address target.
    function key(address target) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(target)));
    }
}
