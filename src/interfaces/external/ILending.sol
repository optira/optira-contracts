// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Aave V3 / Spark Pool (subset).
interface IAaveV3Pool {
    /// @notice Reserve data (v3.0-v3.3 layout subset).
    struct ReserveDataLegacy {
        uint256 configuration;
        uint128 liquidityIndex;
        uint128 currentLiquidityRate;
        uint128 variableBorrowIndex;
        uint128 currentVariableBorrowRate;
        uint128 currentStableBorrowRate;
        uint40 lastUpdateTimestamp;
        uint16 id;
        address aTokenAddress;
        address stableDebtTokenAddress;
        address variableDebtTokenAddress;
        address interestRateStrategyAddress;
        uint128 accruedToTreasury;
        uint128 unbacked;
        uint128 isolationModeTotalDebt;
    }

    /// @notice Supply `amount` of `asset` for `onBehalfOf`.
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    /// @notice Withdraw `amount` (max = all) of `asset` to `to`, burning msg.sender's aTokens.
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
    /// @notice Borrow against `onBehalfOf` (requires credit delegation if != msg.sender).
    function borrow(address asset, uint256 amount, uint256 interestRateMode, uint16 referralCode, address onBehalfOf)
        external;
    /// @notice Repay debt of `onBehalfOf`.
    function repay(address asset, uint256 amount, uint256 interestRateMode, address onBehalfOf)
        external
        returns (uint256);
    /// @notice Toggle collateral usage of msg.sender.
    function setUserUseReserveAsCollateral(address asset, bool useAsCollateral) external;
    /// @notice Account summary.
    function getUserAccountData(address user)
        external
        view
        returns (
            uint256 totalCollateralBase,
            uint256 totalDebtBase,
            uint256 availableBorrowsBase,
            uint256 currentLiquidationThreshold,
            uint256 ltv,
            uint256 healthFactor
        );
    /// @notice Reserve data.
    function getReserveData(address asset) external view returns (ReserveDataLegacy memory);
    /// @notice PoolAddressesProvider of this market.
    function ADDRESSES_PROVIDER() external view returns (address);
}

/// @notice Aave V3 / Spark PoolAddressesProvider (one per market).
interface IPoolAddressesProvider {
    /// @notice Canonical Pool proxy of the market.
    function getPool() external view returns (address);
}

/// @notice Aave V3 / Spark PoolAddressesProviderRegistry (governance-maintained list of markets).
interface IPoolAddressesProviderRegistry {
    /// @notice Non-zero id iff `provider` is a registered market.
    function getAddressesProviderIdByAddress(address provider) external view returns (uint256);
}

/// @notice Aave V3 variable debt token (credit delegation).
interface IAaveDebtToken {
    /// @notice EIP-712 credit delegation.
    function delegationWithSig(
        address delegator,
        address delegatee,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
    /// @notice Current allowance.
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    /// @notice Pool this debt token belongs to.
    function POOL() external view returns (address);
    /// @notice Underlying reserve asset.
    function UNDERLYING_ASSET_ADDRESS() external view returns (address);
}

/// @notice Morpho Blue market parameters.
struct MarketParams {
    address loanToken;
    address collateralToken;
    address oracle;
    address irm;
    uint256 lltv;
}

/// @notice Morpho Blue (subset).
interface IMorpho {
    struct Authorization {
        address authorizer;
        address authorized;
        bool isAuthorized;
        uint256 nonce;
        uint256 deadline;
    }

    struct Signature {
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    /// @notice Supply loan assets.
    function supply(MarketParams memory m, uint256 assets, uint256 shares, address onBehalf, bytes memory data)
        external
        returns (uint256, uint256);
    /// @notice Withdraw loan assets.
    function withdraw(MarketParams memory m, uint256 assets, uint256 shares, address onBehalf, address receiver)
        external
        returns (uint256, uint256);
    /// @notice Borrow.
    function borrow(MarketParams memory m, uint256 assets, uint256 shares, address onBehalf, address receiver)
        external
        returns (uint256, uint256);
    /// @notice Repay.
    function repay(MarketParams memory m, uint256 assets, uint256 shares, address onBehalf, bytes memory data)
        external
        returns (uint256, uint256);
    /// @notice Supply collateral.
    function supplyCollateral(MarketParams memory m, uint256 assets, address onBehalf, bytes memory data) external;
    /// @notice Withdraw collateral.
    function withdrawCollateral(MarketParams memory m, uint256 assets, address onBehalf, address receiver) external;
    /// @notice Authorize via signature.
    function setAuthorizationWithSig(Authorization calldata authorization, Signature calldata signature) external;
    /// @notice Authorize directly.
    function setAuthorization(address authorized, bool newIsAuthorized) external;
    /// @notice Accrue market interest.
    function accrueInterest(MarketParams memory m) external;
    /// @notice Position of `user` in market `id`.
    function position(bytes32 id, address user)
        external
        view
        returns (uint256 supplyShares, uint128 borrowShares, uint128 collateral);
    /// @notice Market totals.
    function market(bytes32 id)
        external
        view
        returns (
            uint128 totalSupplyAssets,
            uint128 totalSupplyShares,
            uint128 totalBorrowAssets,
            uint128 totalBorrowShares,
            uint128 lastUpdate,
            uint128 fee
        );
    /// @notice Authorization status.
    function isAuthorized(address authorizer, address authorized) external view returns (bool);
}

/// @notice Morpho oracle.
interface IMorphoOracle {
    /// @notice Price of 1 collateral asset in loan asset, scaled by 1e36.
    function price() external view returns (uint256);
}

/// @notice Compound V3 Comet (subset).
interface IComet {
    /// @notice Supply `asset` to `dst` from `from`.
    function supplyFrom(address from, address dst, address asset, uint256 amount) external;
    /// @notice Supply `asset` from msg.sender to `dst`.
    function supplyTo(address dst, address asset, uint256 amount) external;
    /// @notice Withdraw `asset` of `src` to `to` (borrows when base balance is insufficient).
    function withdrawFrom(address src, address to, address asset, uint256 amount) external;
    /// @notice Signature-based manager approval.
    function allowBySig(
        address owner,
        address manager,
        bool isAllowed,
        uint256 nonce,
        uint256 expiry,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
    /// @notice Whether `user`'s borrow is collateralized.
    function isBorrowCollateralized(address user) external view returns (bool);
    /// @notice Current base debt of `user`.
    function borrowBalanceOf(address user) external view returns (uint256);
    /// @notice Current base supply of `user`.
    function balanceOf(address user) external view returns (uint256);
    /// @notice Collateral balance.
    function collateralBalanceOf(address user, address asset) external view returns (uint128);
    /// @notice Base token.
    function baseToken() external view returns (address);
    /// @notice Whether `manager` may act for `owner`.
    function hasPermission(address owner, address manager) external view returns (bool);
    /// @notice Accrue interest.
    function accrueAccount(address account) external;
    /// @notice Withdraw msg.sender's `asset` to `to`.
    function withdrawTo(address to, address asset, uint256 amount) external;
}

/// @notice Compound V3 Configurator (governance-controlled comet registry).
interface ICometConfigurator {
    /// @notice Factory configured for `comet` (`address(0)` if `comet` is not a governed market).
    function factory(address comet) external view returns (address);
}

/// @notice Compound V3 rewards.
interface ICometRewards {
    /// @notice Claim rewards of `src` to `to`.
    function claimTo(address comet, address src, address to, bool shouldAccrue) external;
}
