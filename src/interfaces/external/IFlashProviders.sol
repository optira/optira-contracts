// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Morpho Blue flashloan entrypoint.
interface IMorphoFlash {
    /// @notice Flash loan `assets` of `token`; calls `onMorphoFlashLoan(assets, data)` on msg.sender.
    function flashLoan(address token, uint256 assets, bytes calldata data) external;
}

/// @notice Aave V3 / Spark Pool flashloan entrypoint.
interface IAaveFlashPool {
    /// @notice Multi-asset flash loan; calls `executeOperation` on `receiverAddress`.
    function flashLoan(
        address receiverAddress,
        address[] calldata assets,
        uint256[] calldata amounts,
        uint256[] calldata interestRateModes,
        address onBehalfOf,
        bytes calldata params,
        uint16 referralCode
    ) external;
}

/// @notice Balancer V2 Vault flashloan entrypoint.
interface IBalancerV2Vault {
    /// @notice Flash loan; calls `receiveFlashLoan` on `recipient`. Tokens must be sorted ascending.
    function flashLoan(
        address recipient,
        address[] calldata tokens,
        uint256[] calldata amounts,
        bytes calldata userData
    ) external;
}

/// @notice Balancer V3 Vault (transient accounting).
interface IBalancerV3Vault {
    /// @notice Opens a transient session and calls back `msg.sender` with `data`.
    function unlock(bytes calldata data) external returns (bytes memory result);
    /// @notice Sends `amount` of `token` to `to`, creating debt.
    function sendTo(address token, address to, uint256 amount) external;
    /// @notice Credits tokens transferred to the vault since last settlement.
    function settle(address token, uint256 amountHint) external returns (uint256 credit);
}

/// @notice Uniswap V3 pool flash entrypoint.
interface IUniswapV3PoolFlash {
    /// @notice Flash `amount0`/`amount1`; calls `uniswapV3FlashCallback(fee0, fee1, data)` on msg.sender.
    function flash(address recipient, uint256 amount0, uint256 amount1, bytes calldata data) external;
}

/// @notice Uniswap V3 factory.
interface IUniswapV3Factory {
    /// @notice Canonical pool for a token pair and fee.
    function getPool(address tokenA, address tokenB, uint24 fee) external view returns (address pool);
}

/// @notice Uniswap V4 PoolManager (subset).
interface IPoolManager {
    /// @notice Opens a lock and calls `unlockCallback(data)` on msg.sender.
    function unlock(bytes calldata data) external returns (bytes memory);
    /// @notice Take `amount` of `currency` to `to`, creating a negative delta.
    function take(address currency, address to, uint256 amount) external;
    /// @notice Checkpoint currency balance before settling.
    function sync(address currency) external;
    /// @notice Settle synced currency (send ETH as msg.value for native).
    function settle() external payable returns (uint256 paid);
}
