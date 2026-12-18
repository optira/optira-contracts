// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Pendle swap aggregator data.
struct PendleSwapData {
    uint8 swapType;
    address extRouter;
    bytes extCalldata;
    bool needScale;
}

/// @notice Pendle token input.
struct TokenInput {
    address tokenIn;
    uint256 netTokenIn;
    address tokenMintSy;
    address pendleSwap;
    PendleSwapData swapData;
}

/// @notice Pendle token output.
struct TokenOutput {
    address tokenOut;
    uint256 minTokenOut;
    address tokenRedeemSy;
    address pendleSwap;
    PendleSwapData swapData;
}

/// @notice Pendle approx search params.
struct ApproxParams {
    uint256 guessMin;
    uint256 guessMax;
    uint256 guessOffchain;
    uint256 maxIteration;
    uint256 eps;
}

/// @notice Pendle limit order.
struct PendleOrder {
    uint256 salt;
    uint256 expiry;
    uint256 nonce;
    uint8 orderType;
    address token;
    address YT;
    address maker;
    address receiver;
    uint256 makingAmount;
    uint256 lnImpliedRate;
    uint256 failSafeRate;
    bytes permit;
}

/// @notice Pendle limit-order fill.
struct FillOrderParams {
    PendleOrder order;
    bytes signature;
    uint256 makingAmount;
}

/// @notice Pendle limit-order data.
struct LimitOrderData {
    address limitRouter;
    uint256 epsSkipMarket;
    FillOrderParams[] normalFills;
    FillOrderParams[] flashFills;
    bytes optData;
}

/// @notice PendleRouterV4 (subset).
interface IPendleRouterV4 {
    /// @notice Token -> PT.
    function swapExactTokenForPt(
        address receiver,
        address market,
        uint256 minPtOut,
        ApproxParams calldata guessPtOut,
        TokenInput calldata input,
        LimitOrderData calldata limit
    ) external payable returns (uint256, uint256, uint256);
    /// @notice PT -> token.
    function swapExactPtForToken(
        address receiver,
        address market,
        uint256 exactPtIn,
        TokenOutput calldata output,
        LimitOrderData calldata limit
    ) external returns (uint256, uint256, uint256);
    /// @notice Token -> YT.
    function swapExactTokenForYt(
        address receiver,
        address market,
        uint256 minYtOut,
        ApproxParams calldata guessYtOut,
        TokenInput calldata input,
        LimitOrderData calldata limit
    ) external payable returns (uint256, uint256, uint256);
    /// @notice YT -> token.
    function swapExactYtForToken(
        address receiver,
        address market,
        uint256 exactYtIn,
        TokenOutput calldata output,
        LimitOrderData calldata limit
    ) external returns (uint256, uint256, uint256);
    /// @notice Token -> PT + YT.
    function mintPyFromToken(address receiver, address YT, uint256 minPyOut, TokenInput calldata input)
        external
        payable
        returns (uint256, uint256);
    /// @notice PT + YT -> token.
    function redeemPyToToken(address receiver, address YT, uint256 netPyIn, TokenOutput calldata output)
        external
        returns (uint256, uint256);
    /// @notice Token -> LP (zap).
    function addLiquiditySingleToken(
        address receiver,
        address market,
        uint256 minLpOut,
        ApproxParams calldata guess,
        TokenInput calldata input,
        LimitOrderData calldata limit
    ) external payable returns (uint256, uint256, uint256);
    /// @notice Token + PT -> LP.
    function addLiquidityDualTokenAndPt(
        address receiver,
        address market,
        TokenInput calldata input,
        uint256 netPtDesired,
        uint256 minLpOut
    ) external payable returns (uint256, uint256, uint256);
    /// @notice LP -> token.
    function removeLiquiditySingleToken(
        address receiver,
        address market,
        uint256 netLpToRemove,
        TokenOutput calldata output,
        LimitOrderData calldata limit
    ) external returns (uint256, uint256, uint256);
    /// @notice LP -> token + PT.
    function removeLiquidityDualTokenAndPt(
        address receiver,
        address market,
        uint256 netLpToRemove,
        TokenOutput calldata output,
        uint256 minPtOut
    ) external returns (uint256, uint256, uint256);
    /// @notice Claim interest/rewards of `user`.
    function redeemDueInterestAndRewards(
        address user,
        address[] calldata sys,
        address[] calldata yts,
        address[] calldata markets
    ) external;
}

/// @notice Pendle market tokens.
interface IPendleMarket {
    /// @notice (SY, PT, YT).
    function readTokens() external view returns (address sy, address pt, address yt);
}

/// @notice Pendle YT.
interface IPendleYT {
    /// @notice PT of this YT.
    function PT() external view returns (address);
}
