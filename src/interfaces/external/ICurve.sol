// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Curve Stableswap-NG pool (plain and meta). The pool is its own LP token.
interface ICurveStableNG {
    function add_liquidity(uint256[] calldata amounts, uint256 minMint, address receiver) external returns (uint256);
    function remove_liquidity(uint256 burn, uint256[] calldata minAmounts, address receiver)
        external
        returns (uint256[] memory);
    function remove_liquidity_one_coin(uint256 burn, int128 i, uint256 minReceived, address receiver)
        external
        returns (uint256);
    function remove_liquidity_imbalance(uint256[] calldata amounts, uint256 maxBurn, address receiver)
        external
        returns (uint256);
}

/// @notice Curve Twocrypto-NG pool. The pool is its own LP token.
interface ICurveTwocryptoNG {
    function add_liquidity(uint256[2] calldata amounts, uint256 minMint, address receiver) external returns (uint256);
    function remove_liquidity(uint256 burn, uint256[2] calldata minAmounts, address receiver)
        external
        returns (uint256[2] memory);
    function remove_liquidity_one_coin(uint256 burn, uint256 i, uint256 minReceived, address receiver)
        external
        returns (uint256);
}

/// @notice Curve Tricrypto-NG pool. The pool is its own LP token. `useEth` is always `false` (WETH in / out).
interface ICurveTricryptoNG {
    function add_liquidity(uint256[3] calldata amounts, uint256 minMint, bool useEth, address receiver)
        external
        returns (uint256);
    function remove_liquidity(uint256 burn, uint256[3] calldata minAmounts, bool useEth, address receiver)
        external
        returns (uint256[3] memory);
    function remove_liquidity_one_coin(uint256 burn, uint256 i, uint256 minReceived, bool useEth, address receiver)
        external
        returns (uint256);
}

/// @notice Curve Stableswap-NG factory. Unknown pools return an empty coin list.
interface ICurveStableNGFactory {
    function get_coins(address pool) external view returns (address[] memory);
    function get_gauge(address pool) external view returns (address);
}

/// @notice Curve Twocrypto-NG factory. Unknown pools return zero coins.
interface ICurveTwocryptoFactory {
    function get_coins(address pool) external view returns (address[2] memory);
    function get_gauge(address pool) external view returns (address);
}

/// @notice Curve Tricrypto-NG factory. Unknown pools return zero coins.
interface ICurveTricryptoFactory {
    function get_coins(address pool) external view returns (address[3] memory);
    function get_gauge(address pool) external view returns (address);
}

/// @notice Curve LiquidityGauge (V6 / child-less mainnet gauge). Gauge tokens are transferable ERC-20s.
interface ICurveGauge {
    function deposit(uint256 value, address addr) external;
    function withdraw(uint256 value) external;
    function claim_rewards(address addr) external;
}

/// @notice Curve CRV Minter.
interface ICurveMinter {
    function mint(address gauge) external;
    function mint_for(address gauge, address forAddr) external;
}
