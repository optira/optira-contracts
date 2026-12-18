// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {HubTypes} from "../../interfaces/IDeFiHub.sol";
import {IModuleRegistry} from "../../interfaces/IModuleRegistry.sol";
import {
    IMorphoFlash,
    IAaveFlashPool,
    IBalancerV2Vault,
    IBalancerV3Vault,
    IUniswapV3PoolFlash,
    IUniswapV3Factory,
    IPoolManager
} from "../../interfaces/external/IFlashProviders.sol";
import {TransientStorage} from "./TransientStorage.sol";

/// @notice Callback selectors implemented by DeFiHub.
interface IFlashCallbacks {
    /// @notice Morpho Blue.
    function onMorphoFlashLoan(uint256 assets, bytes calldata data) external;
    /// @notice Aave V3 / Spark.
    function executeOperation(
        address[] calldata assets,
        uint256[] calldata amounts,
        uint256[] calldata premiums,
        address initiator,
        bytes calldata params
    ) external returns (bool);
    /// @notice Balancer V2.
    function receiveFlashLoan(
        address[] calldata tokens,
        uint256[] calldata amounts,
        uint256[] calldata feeAmounts,
        bytes calldata userData
    ) external;
    /// @notice Balancer V3 (called by the vault inside `unlock`).
    function onBalancerV3Unlock(bytes calldata data) external returns (bytes memory);
    /// @notice Uniswap V3 pool flash.
    function uniswapV3FlashCallback(uint256 fee0, uint256 fee1, bytes calldata data) external;
    /// @notice Uniswap V4 PoolManager.
    function unlockCallback(bytes calldata data) external returns (bytes memory);
}

/// @title FlashloanLib
/// @notice Native flashloan engine: frame-hash commitments, provider initiation and repayment.
/// @dev All functions run in DeFiHub's own context (`address(this) == HUB_SELF`, enforced by the hub).
library FlashloanLib {
    using SafeERC20 for IERC20;

    error InvalidFlashParams();
    error ProviderNotAllowed(address provider, uint8 providerType);
    error InvalidUniV3Pool(address pool);
    error UnsolicitedCallback();
    error FrameMismatch();
    error FrameNotConsumed();
    error FeeTooHigh(address token, uint256 fee, uint256 maxFee);

    /// @notice Frame commitment.
    /// @param sender Expected `msg.sender` of the callback.
    /// @param selector Expected callback selector.
    /// @param initiator Expected initiator (Aave `initiator` arg; `address(this)` for others).
    /// @param tokens Tokens borrowed.
    /// @param amounts Amounts borrowed.
    /// @param payloadHash keccak256 of the opaque callback data.
    /// @param actor Active actor at initiation.
    function frameHash(
        address sender,
        bytes4 selector,
        address initiator,
        address[] memory tokens,
        uint256[] memory amounts,
        bytes32 payloadHash,
        address actor
    ) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(
                sender,
                selector,
                initiator,
                keccak256(abi.encode(tokens)),
                keccak256(abi.encode(amounts)),
                payloadHash,
                actor
            )
        );
    }

    /// @notice Verifies the top frame against the current callback and pops it (before any inner step runs).
    function verifyAndPop(address initiator, address[] memory tokens, uint256[] memory amounts, bytes calldata data)
        internal
    {
        uint256 depth = TransientStorage.callbackDepth();
        if (depth == 0) revert UnsolicitedCallback();
        bytes32 actual =
            frameHash(msg.sender, msg.sig, initiator, tokens, amounts, keccak256(data), TransientStorage.activeActor());
        if (actual != TransientStorage.frameAt(depth - 1)) revert FrameMismatch();
        TransientStorage.popFrame();
    }

    /// @notice Requires the stack to be at depth 0 before verification work (cheap early exit for unsolicited calls).
    function requireDepth() internal view {
        if (TransientStorage.callbackDepth() == 0) revert UnsolicitedCallback();
    }

    /// @notice Pushes a frame, runs `call`-style initiation through `_initiate`, and checks the frame was consumed.
    /// @param p Flash parameters (already input-resolved).
    /// @param registry Module registry for provider allowlisting.
    /// @param actor Active actor.
    function initiate(HubTypes.FlashParams memory p, IModuleRegistry registry, address actor) internal {
        uint256 n = p.tokens.length;
        if (n == 0 || n != p.amounts.length || n != p.maxFees.length) revert InvalidFlashParams();

        bytes memory payload = abi.encode(
            HubTypes.KIND_FLASH,
            abi.encode(
                HubTypes.FlashBody({tokens: p.tokens, amounts: p.amounts, maxFees: p.maxFees, innerSteps: p.innerSteps})
            )
        );

        uint8 t = p.providerType;
        address sender = p.provider;
        bytes4 selector;
        if (t == HubTypes.PROVIDER_UNIV3) {
            if (n != 2 || p.tokens[0] >= p.tokens[1]) revert InvalidFlashParams();
            address factory = registry.uniV3Factory();
            if (factory == address(0)) revert ProviderNotAllowed(p.provider, t);
            address pool = IUniswapV3Factory(factory).getPool(p.tokens[0], p.tokens[1], p.uniV3Fee);
            if (pool == address(0) || pool != p.provider) revert InvalidUniV3Pool(p.provider);
            selector = IFlashCallbacks.uniswapV3FlashCallback.selector;
        } else {
            if (!registry.isAllowedFlashloanProvider(p.provider, t)) revert ProviderNotAllowed(p.provider, t);
            if (t == HubTypes.PROVIDER_MORPHO) {
                if (n != 1) revert InvalidFlashParams();
                selector = IFlashCallbacks.onMorphoFlashLoan.selector;
            } else if (t == HubTypes.PROVIDER_AAVE_V3) {
                selector = IFlashCallbacks.executeOperation.selector;
            } else if (t == HubTypes.PROVIDER_BALANCER_V2) {
                selector = IFlashCallbacks.receiveFlashLoan.selector;
            } else if (t == HubTypes.PROVIDER_BALANCER_V3) {
                selector = IFlashCallbacks.onBalancerV3Unlock.selector;
            } else if (t == HubTypes.PROVIDER_UNIV4) {
                selector = IFlashCallbacks.unlockCallback.selector;
            } else {
                revert InvalidFlashParams();
            }
        }

        uint256 depthBefore = TransientStorage.pushFrame(
            frameHash(sender, selector, address(this), p.tokens, p.amounts, keccak256(payload), actor)
        );

        if (t == HubTypes.PROVIDER_MORPHO) {
            IMorphoFlash(p.provider).flashLoan(p.tokens[0], p.amounts[0], payload);
            IERC20(p.tokens[0]).forceApprove(p.provider, 0);
        } else if (t == HubTypes.PROVIDER_AAVE_V3) {
            IAaveFlashPool(p.provider)
                .flashLoan(address(this), p.tokens, p.amounts, new uint256[](n), address(this), payload, 0);
            for (uint256 i; i < n; ++i) {
                IERC20(p.tokens[i]).forceApprove(p.provider, 0);
            }
        } else if (t == HubTypes.PROVIDER_BALANCER_V2) {
            IBalancerV2Vault(p.provider).flashLoan(address(this), p.tokens, p.amounts, payload);
        } else if (t == HubTypes.PROVIDER_BALANCER_V3) {
            IBalancerV3Vault(p.provider).unlock(abi.encodeCall(IFlashCallbacks.onBalancerV3Unlock, (payload)));
        } else if (t == HubTypes.PROVIDER_UNIV3) {
            IUniswapV3PoolFlash(p.provider).flash(address(this), p.amounts[0], p.amounts[1], payload);
        } else {
            IPoolManager(p.provider).unlock(payload);
        }

        if (TransientStorage.callbackDepth() != depthBefore) revert FrameNotConsumed();
    }

    /// @notice Pushes a frame for a module-initiated callback (e.g. Uniswap V4 swaps) whose payload is
    ///         `abi.encode(KIND_MODULE_CALLBACK, abi.encode(moduleId, moduleData))`.
    /// @return payload The payload to pass to the provider.
    /// @return depthBefore Depth to verify after the provider returns.
    function pushModuleFrame(address sender, bytes4 selector, bytes32 moduleId, bytes memory moduleData, address actor)
        internal
        returns (bytes memory payload, uint256 depthBefore)
    {
        payload = abi.encode(HubTypes.KIND_MODULE_CALLBACK, abi.encode(moduleId, moduleData));
        depthBefore = TransientStorage.pushFrame(
            frameHash(sender, selector, address(this), new address[](0), new uint256[](0), keccak256(payload), actor)
        );
    }

    /// @notice Reverts unless every fee is within its bound.
    function checkFees(HubTypes.FlashBody memory b, uint256[] memory fees) internal pure {
        for (uint256 i; i < fees.length; ++i) {
            if (fees[i] > b.maxFees[i]) revert FeeTooHigh(b.tokens[i], fees[i], b.maxFees[i]);
        }
    }

    /// @notice Approves `spender` for exactly `amount` of `token` (pull-style repayment).
    function approveExact(address token, address spender, uint256 amount) internal {
        IERC20(token).forceApprove(spender, amount);
    }

    /// @notice Transfers exactly `amount` of `token` to `to` (push-style repayment).
    function pay(address token, address to, uint256 amount) internal {
        if (amount != 0) IERC20(token).safeTransfer(to, amount);
    }

    /// @notice Balancer V3: pull borrowed tokens out of the vault.
    function balancerV3Borrow(address vault, HubTypes.FlashBody memory b) internal {
        for (uint256 i; i < b.tokens.length; ++i) {
            IBalancerV3Vault(vault).sendTo(b.tokens[i], address(this), b.amounts[i]);
        }
    }

    /// @notice Balancer V3: return borrowed tokens and settle.
    function balancerV3Repay(address vault, HubTypes.FlashBody memory b) internal {
        for (uint256 i; i < b.tokens.length; ++i) {
            IERC20(b.tokens[i]).safeTransfer(vault, b.amounts[i]);
            IBalancerV3Vault(vault).settle(b.tokens[i], b.amounts[i]);
        }
    }

    /// @notice Uniswap V4: take borrowed currencies (address(0) = native ETH).
    function uniV4Borrow(address manager, HubTypes.FlashBody memory b) internal {
        for (uint256 i; i < b.tokens.length; ++i) {
            IPoolManager(manager).take(b.tokens[i], address(this), b.amounts[i]);
        }
    }

    /// @notice Uniswap V4: repay borrowed currencies via sync/transfer/settle.
    function uniV4Repay(address manager, HubTypes.FlashBody memory b) internal {
        for (uint256 i; i < b.tokens.length; ++i) {
            address c = b.tokens[i];
            if (c == address(0)) {
                IPoolManager(manager).settle{value: b.amounts[i]}();
            } else {
                IPoolManager(manager).sync(c);
                IERC20(c).safeTransfer(manager, b.amounts[i]);
                IPoolManager(manager).settle();
            }
        }
    }
}
