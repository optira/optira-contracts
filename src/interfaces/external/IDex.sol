// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Uniswap V3 SwapRouter02 (no deadline field).
interface ISwapRouter02 {
    struct ExactInputSingleParams {
        address tokenIn;
        address tokenOut;
        uint24 fee;
        address recipient;
        uint256 amountIn;
        uint256 amountOutMinimum;
        uint160 sqrtPriceLimitX96;
    }

    struct ExactInputParams {
        bytes path;
        address recipient;
        uint256 amountIn;
        uint256 amountOutMinimum;
    }

    struct ExactOutputSingleParams {
        address tokenIn;
        address tokenOut;
        uint24 fee;
        address recipient;
        uint256 amountOut;
        uint256 amountInMaximum;
        uint160 sqrtPriceLimitX96;
    }

    /// @notice Exact-in single hop.
    function exactInputSingle(ExactInputSingleParams calldata p) external payable returns (uint256 amountOut);
    /// @notice Exact-in multi hop.
    function exactInput(ExactInputParams calldata p) external payable returns (uint256 amountOut);
    /// @notice Exact-out single hop.
    function exactOutputSingle(ExactOutputSingleParams calldata p) external payable returns (uint256 amountIn);
}

/// @notice Uniswap V3 NonfungiblePositionManager.
interface INonfungiblePositionManager {
    struct MintParams {
        address token0;
        address token1;
        uint24 fee;
        int24 tickLower;
        int24 tickUpper;
        uint256 amount0Desired;
        uint256 amount1Desired;
        uint256 amount0Min;
        uint256 amount1Min;
        address recipient;
        uint256 deadline;
    }

    struct IncreaseLiquidityParams {
        uint256 tokenId;
        uint256 amount0Desired;
        uint256 amount1Desired;
        uint256 amount0Min;
        uint256 amount1Min;
        uint256 deadline;
    }

    struct DecreaseLiquidityParams {
        uint256 tokenId;
        uint128 liquidity;
        uint256 amount0Min;
        uint256 amount1Min;
        uint256 deadline;
    }

    struct CollectParams {
        uint256 tokenId;
        address recipient;
        uint128 amount0Max;
        uint128 amount1Max;
    }

    /// @notice Mint a position.
    function mint(MintParams calldata p)
        external
        payable
        returns (uint256 tokenId, uint128 liquidity, uint256 amount0, uint256 amount1);
    /// @notice Add liquidity (callable by anyone; funds from msg.sender).
    function increaseLiquidity(IncreaseLiquidityParams calldata p)
        external
        payable
        returns (uint128 liquidity, uint256 amount0, uint256 amount1);
    /// @notice Remove liquidity (owner/approved only).
    function decreaseLiquidity(DecreaseLiquidityParams calldata p) external payable returns (uint256, uint256);
    /// @notice Collect owed tokens (owner/approved only).
    function collect(CollectParams calldata p) external payable returns (uint256, uint256);
    /// @notice Burn an empty position.
    function burn(uint256 tokenId) external payable;
    /// @notice Transfer the NFT.
    function transferFrom(address from, address to, uint256 tokenId) external;
    /// @notice Owner of a position.
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @notice Uniswap V4 PoolKey.
struct PoolKey {
    address currency0;
    address currency1;
    uint24 fee;
    int24 tickSpacing;
    address hooks;
}

/// @notice Uniswap V4 PositionManager.
interface IV4PositionManager {
    /// @notice Execute encoded actions (`abi.encode(bytes actions, bytes[] params)`).
    function modifyLiquidities(bytes calldata unlockData, uint256 deadline) external payable;
    /// @notice Next token id to be minted.
    function nextTokenId() external view returns (uint256);
    /// @notice Pool key and packed position info (`PositionInfo` is a `uint256` user type) of `tokenId`.
    function getPoolAndPositionInfo(uint256 tokenId) external view returns (PoolKey memory poolKey, uint256 info);
    /// @notice Transfer the NFT.
    function transferFrom(address from, address to, uint256 id) external;
}

/// @notice Permit2 AllowanceTransfer approve (used to fund V4 PositionManager).
interface IPermit2Approve {
    /// @notice Approve `spender` via Permit2 allowance.
    function approve(address token, address spender, uint160 amount, uint48 expiration) external;
}
