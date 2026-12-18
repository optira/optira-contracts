// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Aave V4 Spoke (subset).
interface IAaveV4Spoke {
    /// @notice Supplied assets of `user` in `reserveId`.
    function getUserSuppliedAssets(uint256 reserveId, address user) external view returns (uint256);
    /// @notice Total debt of `user` in `reserveId`.
    function getUserTotalDebt(uint256 reserveId, address user) external view returns (uint256);
}

/// @notice Aave V4 GiverPositionManager.
interface IAaveV4Giver {
    /// @notice Supply `amount` (funded by msg.sender) for `onBehalfOf`.
    function supplyOnBehalfOf(address spoke, uint256 reserveId, uint256 amount, address onBehalfOf)
        external
        returns (uint256, uint256);
    /// @notice Repay `amount` (funded by msg.sender) for `onBehalfOf`; `max` repays all.
    function repayOnBehalfOf(address spoke, uint256 reserveId, uint256 amount, address onBehalfOf)
        external
        returns (uint256, uint256);
}

/// @notice Aave V4 TakerPositionManager.
interface IAaveV4Taker {
    struct WithdrawPermit {
        address spoke;
        uint256 reserveId;
        address owner;
        address spender;
        uint256 amount;
        uint256 nonce;
        uint256 deadline;
    }

    struct BorrowPermit {
        address spoke;
        uint256 reserveId;
        address owner;
        address spender;
        uint256 amount;
        uint256 nonce;
        uint256 deadline;
    }

    /// @notice Grant withdraw allowance via EIP-712.
    function approveWithdrawWithSig(WithdrawPermit calldata params, bytes calldata signature) external;
    /// @notice Grant borrow allowance via EIP-712.
    function approveBorrowWithSig(BorrowPermit calldata params, bytes calldata signature) external;
    /// @notice Withdraw for `onBehalfOf`; assets go to msg.sender.
    function withdrawOnBehalfOf(address spoke, uint256 reserveId, uint256 amount, address onBehalfOf)
        external
        returns (uint256, uint256);
    /// @notice Borrow for `onBehalfOf`; assets go to msg.sender.
    function borrowOnBehalfOf(address spoke, uint256 reserveId, uint256 amount, address onBehalfOf)
        external
        returns (uint256, uint256);
}

/// @notice Aave V4 ConfigPositionManager.
interface IAaveV4Config {
    struct SetCanSetUsingAsCollateralPermissionPermit {
        address spoke;
        address delegator;
        address delegatee;
        bool status;
        uint256 nonce;
        uint256 deadline;
    }

    /// @notice Grant collateral-toggle permission via EIP-712.
    function setCanSetUsingAsCollateralPermissionWithSig(
        SetCanSetUsingAsCollateralPermissionPermit calldata params,
        bytes calldata signature
    ) external;
    /// @notice Toggle collateral usage for `onBehalfOf`.
    function setUsingAsCollateralOnBehalfOf(
        address spoke,
        uint256 reserveId,
        bool usingAsCollateral,
        address onBehalfOf
    ) external;
}

/// @notice Fluid vault T1.
interface IFluidVault {
    /// @notice Open / modify position. `to` receives withdraw/borrow proceeds.
    function operate(uint256 nftId, int256 newCol, int256 newDebt, address to)
        external
        payable
        returns (uint256, int256, int256);
    /// @notice Constants view (supply/borrow tokens at fields 8/9 of the struct).
    function constantsView() external view returns (FluidVaultConstants memory);
}

/// @notice Fluid vault T1 constants.
struct FluidVaultConstants {
    address liquidity;
    address factory;
    address adminImplementation;
    address secondaryImplementation;
    address supplyToken;
    address borrowToken;
    uint8 supplyDecimals;
    uint8 borrowDecimals;
    uint256 vaultId;
    bytes32 liquiditySupplyExchangePriceSlot;
    bytes32 liquidityBorrowExchangePriceSlot;
    bytes32 liquidityUserSupplySlot;
    bytes32 liquidityUserBorrowSlot;
}

/// @notice Fluid vault factory (position NFT).
interface IFluidVaultFactory {
    /// @notice NFT owner.
    function ownerOf(uint256 id) external view returns (address);
    /// @notice Total minted NFTs.
    function totalSupply() external view returns (uint256);
}

/// @notice Curve LlamaLend / crvUSD controller.
interface ILlamaController {
    /// @notice Open a loan for `_for` (requires approval if != msg.sender).
    function create_loan(uint256 collateral, uint256 debt, uint256 N, address _for) external payable;
    /// @notice Add collateral for `_for`.
    function add_collateral(uint256 collateral, address _for) external payable;
    /// @notice Remove collateral of `_for` (msg.sender must be approved).
    function remove_collateral(uint256 collateral, address _for) external;
    /// @notice Borrow more for `_for`.
    function borrow_more(uint256 collateral, uint256 debt, address _for) external payable;
    /// @notice Repay for `_for`.
    function repay(uint256 debt, address _for, int256 maxActiveBand, address callbacker, bytes calldata cd, bool shrink)
        external;
    /// @notice Repay for `_for` (legacy signature).
    function repay(uint256 debt, address _for) external;
    /// @notice Approve a spender (msg.sender's loan).
    function approve(address spender, bool allow) external;
    /// @notice Debt of `user`.
    function debt(address user) external view returns (uint256);
    /// @notice Collateral token.
    function collateral_token() external view returns (address);
    /// @notice Borrowed token.
    function borrowed_token() external view returns (address);
    /// @notice Creator: the vault for LlamaLend controllers, the crvUSD ControllerFactory for mint markets.
    /// @dev Self-reported and untrusted on its own; only used as a lookup key into a canonical factory.
    function factory() external view returns (address);
}

/// @notice Curve LlamaLend OneWayLendingFactory.
interface ILlamaLendFactory {
    /// @notice Index of a factory-deployed vault (reverts for unknown vaults).
    function vaults_index(address vault) external view returns (uint256);
    /// @notice Controller of market `i`.
    function controllers(uint256 i) external view returns (address);
}

/// @notice Curve crvUSD ControllerFactory (mint markets).
interface ICrvUsdControllerFactory {
    /// @notice Number of mint markets.
    function n_collaterals() external view returns (uint256);
    /// @notice Controller of mint market `i`.
    function controllers(uint256 i) external view returns (address);
}

/// @notice Liquity V1 BorrowerOperations (msg.sender-bound).
interface ILiquityV1BorrowerOps {
    /// @notice Open a trove with msg.value ETH.
    function openTrove(uint256 maxFee, uint256 lusdAmount, address upperHint, address lowerHint) external payable;
    /// @notice Adjust a trove.
    function adjustTrove(
        uint256 maxFee,
        uint256 collWithdrawal,
        uint256 debtChange,
        bool isDebtIncrease,
        address upperHint,
        address lowerHint
    ) external payable;
    /// @notice Add ETH collateral.
    function addColl(address upperHint, address lowerHint) external payable;
    /// @notice Withdraw ETH collateral.
    function withdrawColl(uint256 amount, address upperHint, address lowerHint) external;
    /// @notice Draw LUSD.
    function withdrawLUSD(uint256 maxFee, uint256 amount, address upperHint, address lowerHint) external;
    /// @notice Repay LUSD.
    function repayLUSD(uint256 amount, address upperHint, address lowerHint) external;
    /// @notice Close trove (repay all debt minus gas compensation).
    function closeTrove() external;
    /// @notice Claim surplus collateral after redemption/liquidation.
    function claimCollateral() external;
}

/// @notice Liquity V1 StabilityPool.
interface ILiquityV1StabilityPool {
    /// @notice Deposit LUSD.
    function provideToSP(uint256 amount, address frontEndTag) external;
    /// @notice Withdraw LUSD (and gains).
    function withdrawFromSP(uint256 amount) external;
}

/// @notice Liquity V1 TroveManager.
interface ILiquityV1TroveManager {
    /// @notice Debt of a trove.
    function getTroveDebt(address borrower) external view returns (uint256);
}

/// @notice Liquity V2 BorrowerOperations.
interface ILiquityV2BorrowerOps {
    /// @notice Open a trove; collateral & gas compensation (WETH) pulled from msg.sender.
    function openTrove(
        address owner,
        uint256 ownerIndex,
        uint256 collAmount,
        uint256 boldAmount,
        uint256 upperHint,
        uint256 lowerHint,
        uint256 annualInterestRate,
        uint256 maxUpfrontFee,
        address addManager,
        address removeManager,
        address receiver
    ) external returns (uint256);
    /// @notice Adjust a trove.
    function adjustTrove(
        uint256 troveId,
        uint256 collChange,
        bool isCollIncrease,
        uint256 debtChange,
        bool isDebtIncrease,
        uint256 maxUpfrontFee
    ) external;
    /// @notice Change interest rate.
    function adjustTroveInterestRate(
        uint256 troveId,
        uint256 newRate,
        uint256 upperHint,
        uint256 lowerHint,
        uint256 maxUpfrontFee
    ) external;
    /// @notice Close trove.
    function closeTrove(uint256 troveId) external;
    /// @notice Claim surplus collateral.
    function claimCollateral() external;
    /// @notice Set add manager.
    function setAddManager(uint256 troveId, address manager) external;
    /// @notice Set remove manager (+receiver = owner).
    function setRemoveManager(uint256 troveId, address manager) external;
}

/// @notice Liquity V2 StabilityPool.
interface ILiquityV2StabilityPool {
    /// @notice Deposit BOLD.
    function provideToSP(uint256 amount, bool doClaim) external;
    /// @notice Withdraw BOLD.
    function withdrawFromSP(uint256 amount, bool doClaim) external;
    /// @notice Claim collateral gains.
    function claimAllCollGains() external;
}

/// @notice Liquity V2 TroveManager.
interface ILiquityV2TroveManager {
    /// @notice Latest trove data (entireDebt is the first field).
    function getLatestTroveData(uint256 troveId)
        external
        view
        returns (
            uint256 entireDebt,
            uint256 entireColl,
            uint256,
            uint256,
            uint256,
            uint256,
            uint256,
            uint256,
            uint256,
            uint256
        );
}

/// @notice Liquity V2 trove NFT.
interface ITroveNFT {
    /// @notice Trove owner.
    function ownerOf(uint256 troveId) external view returns (address);
}

/// @notice Maker DssCdpManager.
interface ICdpManager {
    /// @notice Open a CDP for `usr`.
    function open(bytes32 ilk, address usr) external returns (uint256);
    /// @notice Allow `usr` to operate `cdp`.
    function cdpAllow(uint256 cdp, address usr, uint256 ok) external;
    /// @notice Transfer CDP ownership.
    function give(uint256 cdp, address dst) external;
    /// @notice Modify urn ink/art.
    function frob(uint256 cdp, int256 dink, int256 dart) external;
    /// @notice Move collateral from urn.
    function flux(uint256 cdp, address dst, uint256 wad) external;
    /// @notice Move internal DAI from urn.
    function move(uint256 cdp, address dst, uint256 rad) external;
    /// @notice Urn address.
    function urns(uint256 cdp) external view returns (address);
    /// @notice Ilk of a CDP.
    function ilks(uint256 cdp) external view returns (bytes32);
    /// @notice Owner of a CDP.
    function owns(uint256 cdp) external view returns (address);
    /// @notice Vat.
    function vat() external view returns (address);
}

/// @notice Maker Vat (subset).
interface IVat {
    /// @notice Ilk params.
    function ilks(bytes32 ilk)
        external
        view
        returns (uint256 Art, uint256 rate, uint256 spot, uint256 line, uint256 dust);
    /// @notice Urn state.
    function urns(bytes32 ilk, address urn) external view returns (uint256 ink, uint256 art);
    /// @notice Internal DAI.
    function dai(address usr) external view returns (uint256);
    /// @notice Allow `usr`.
    function hope(address usr) external;
    /// @notice Remove allowance.
    function nope(address usr) external;
}

/// @notice Maker GemJoin.
interface IGemJoin {
    /// @notice Join `wad` gem into `usr`.
    function join(address usr, uint256 wad) external;
    /// @notice Exit `wad` gem to `usr`.
    function exit(address usr, uint256 wad) external;
    /// @notice Gem token.
    function gem() external view returns (address);
    /// @notice Ilk.
    function ilk() external view returns (bytes32);
    /// @notice Gem decimals.
    function dec() external view returns (uint256);
}

/// @notice Maker DaiJoin.
interface IDaiJoin {
    /// @notice Join `wad` DAI into `usr`.
    function join(address usr, uint256 wad) external;
    /// @notice Exit `wad` DAI to `usr`.
    function exit(address usr, uint256 wad) external;
    /// @notice DAI token.
    function dai() external view returns (address);
}

/// @notice Maker LitePSM.
interface ILitePsm {
    /// @notice Sell `gemAmt` gem for DAI to `usr`.
    function sellGem(address usr, uint256 gemAmt) external returns (uint256);
    /// @notice Buy `gemAmt` gem for DAI to `usr`.
    function buyGem(address usr, uint256 gemAmt) external returns (uint256);
    /// @notice Gem token.
    function gem() external view returns (address);
    /// @notice DAI token.
    function dai() external view returns (address);
}

/// @notice Sky DAI<->USDS converter.
interface IDaiUsds {
    /// @notice DAI -> USDS.
    function daiToUsds(address usr, uint256 wad) external;
    /// @notice USDS -> DAI.
    function usdsToDai(address usr, uint256 wad) external;
    /// @notice DAI.
    function dai() external view returns (address);
    /// @notice USDS.
    function usds() external view returns (address);
}
