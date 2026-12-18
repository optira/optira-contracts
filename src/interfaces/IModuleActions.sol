// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPermit2} from "./external/ITokens.sol";
import {MarketParams} from "./external/ILending.sol";

/// @title Module action ABIs
/// @notice Step data for a module is `abi.encodeCall(IXxxActions.action, (args))`. These interfaces are never
///         implemented directly; modules decode them in `executeStep`. Conventions: recipient `address(0)` means
///         the active actor, `address(1)` means the executing contract; amount `type(uint256).max` means "all".

/// @notice TokenModule actions.
interface ITokenActions {
    /// @notice Pull `amount` (`max` = actor's full balance) of `token` from the actor.
    function pullERC20(address token, uint256 amount) external;
    /// @notice Pull ERC-721 `tokenId` from the actor.
    function pullERC721(address collection, uint256 tokenId) external;
    /// @notice Permit2 signature transfer from the actor to the hub (SELF mode). The signed spender must be
    ///         DeFiHub.
    function permit2Transfer(IPermit2.PermitTransferFrom calldata permit, bytes calldata signature) external;
    // Permit2 *witness* transfers are not a module action: the witness must be derived by the hub from the recipe
    // being executed, see `IDeFiHub.executeWithPermit2`.
    /// @notice EIP-2612 permit granting DeFiHub an allowance from the actor.
    function eip2612Permit(address token, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external;
    /// @notice Wrap `amount` ETH.
    function wrapETH(uint256 amount) external;
    /// @notice Unwrap `amount` WETH.
    function unwrapETH(uint256 amount) external;
    /// @notice Send the full balance of `token` to `recipient`.
    function sweepToken(address token, address recipient) external;
    /// @notice Send the full ETH balance to `recipient`.
    function sweepETH(address recipient) external;
    /// @notice Send `amount` of `token` to `recipient`.
    function sendToken(address token, uint256 amount, address recipient) external;
}

/// @notice GuardModule actions.
interface IGuardActions {
    /// @notice Require `account` to hold at least `minAmount` of `token` (`0` = ETH).
    function checkMinBalance(address token, uint256 minAmount, address account) external;
    /// @notice Require `block.timestamp <= deadline`.
    function checkDeadline(uint256 deadline) external;
    /// @notice Require Aave V3/Spark health factor >= `minHF`.
    function checkAaveV3HF(address pool, address user, uint256 minHF) external;
    /// @notice Require Morpho LTV <= `maxLTV` (1e18 scale).
    function checkMorphoLTV(address morpho, MarketParams calldata marketParams, address user, uint256 maxLTV) external;
    /// @notice Require Compound V3 borrow to be collateralized.
    function checkCompoundLiquidity(address comet, address user) external;
}
