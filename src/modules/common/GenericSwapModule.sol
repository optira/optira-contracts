// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {BaseModule} from "../BaseModule.sol";
import {ITreasury} from "../../interfaces/ITreasury.sol";

/// @notice GenericSwapModule actions.
interface IGenericSwapActions {
    /// @notice Swap parameters.
    /// @param router Router (must be allowlisted together with `bytes4(swapData[:4])`).
    /// @param tokenIn Input token (`address(0)` = native ETH).
    /// @param tokenOut Output token (`address(0)` = native ETH).
    /// @param amountIn Amount approved / sent (`max` = full balance).
    /// @param maxAmountIn Maximum the router may actually spend.
    /// @param minAmountOut Minimum output *after* the protocol fee.
    /// @param deadline Quote expiry (unix seconds); the swap reverts once `block.timestamp > deadline`.
    /// @param partnerId Referral partner credited a share of the fee in the Treasury (`0` = none).
    /// @param recipient Net output receiver: `address(0)` = actor, `HubTypes.THIS` = keep in the executing
    ///        contract (for later recipe steps), else as given.
    /// @param patchOffset Byte offset in `swapData` to overwrite with `amountIn` (`max` = no patch).
    /// @param swapData Router calldata (output recipient must be the executing contract).
    struct SwapParams {
        address router;
        address tokenIn;
        address tokenOut;
        uint256 amountIn;
        uint256 maxAmountIn;
        uint256 minAmountOut;
        uint256 deadline;
        uint256 partnerId;
        address recipient;
        uint256 patchOffset;
        bytes swapData;
    }

    /// @notice Swap through an allowlisted aggregator / router, charge the protocol fee, deliver the net output.
    /// @dev Returns (register output) the net amount delivered to `recipient`.
    function swap(SwapParams calldata params) external;
}

/// @title GenericSwapModule
/// @notice Balance-delta-verified swaps through allowlisted `(router, selector)` pairs, with an optional protocol
///         fee on output (configured in ModuleRegistry) split with referral partners by the Treasury.
/// @dev Safety does not rely on the router's calldata semantics: exact approval, approval reset, and post-swap
///      balance deltas bound what the router can take and enforce what must arrive at the executing contract.
///      Order: deadline -> swap -> measure output -> deduct fee -> check `minAmountOut` on the net amount ->
///      pay treasury (+ partner attribution) -> deliver net output.
contract GenericSwapModule is BaseModule {
    using SafeERC20 for IERC20;

    error RouterNotAllowed(address router, bytes4 selector);
    error SameToken();
    error PatchOutOfBounds(uint256 offset);
    error OverSpent(uint256 spent, uint256 maxAmountIn);
    error SwapFailed();
    error SwapExpired(uint256 deadline, uint256 timestamp);
    error EthTransferFailed();

    /// @notice Emitted per swap that paid a fee.
    event SwapFeeCharged(address indexed token, uint256 indexed partnerId, uint256 fee);

    uint256 internal constant BPS = 10_000;

    /// @param hub DeFiHub.
    /// @param registry ModuleRegistry.
    constructor(address hub, address registry) BaseModule(hub, registry) {}

    /// @inheritdoc BaseModule
    function _dispatch(bytes4 a, bytes calldata args) internal override returns (bytes32) {
        if (a != IGenericSwapActions.swap.selector) revert UnknownAction(a);
        IGenericSwapActions.SwapParams memory p = abi.decode(args, (IGenericSwapActions.SwapParams));
        return bytes32(_swap(p));
    }

    function _swap(IGenericSwapActions.SwapParams memory p) private returns (uint256 net) {
        // Stale quotes can execute far from the market price the user agreed to.
        if (block.timestamp > p.deadline) revert SwapExpired(p.deadline, block.timestamp);
        if (p.tokenIn == p.tokenOut) revert SameToken();

        p.amountIn = _amountOrBalance(p.tokenIn, p.amountIn);
        if (p.amountIn > p.maxAmountIn) revert OverSpent(p.amountIn, p.maxAmountIn);
        _patch(p);

        uint256 inBefore = _bal(p.tokenIn);
        uint256 outBefore = _bal(p.tokenOut);
        _callRouter(p);

        uint256 inAfter = _bal(p.tokenIn);
        uint256 spent = inBefore > inAfter ? inBefore - inAfter : 0;
        if (spent > p.maxAmountIn) revert OverSpent(spent, p.maxAmountIn);
        uint256 outAfter = _bal(p.tokenOut);
        uint256 received = outAfter > outBefore ? outAfter - outBefore : 0;

        // Fee is taken from the measured output, then slippage is enforced on what the user actually gets.
        (uint16 feeBps, address treasury) = MODULE_REGISTRY.swapFeeConfig();
        uint256 fee = (feeBps == 0 || treasury == address(0)) ? 0 : received * feeBps / BPS;
        net = received - fee;
        if (net < p.minAmountOut) revert InsufficientOutput(net, p.minAmountOut);

        if (fee != 0) {
            if (p.tokenOut == address(0)) {
                ITreasury(treasury).notifyFee{value: fee}(address(0), p.partnerId);
            } else {
                IERC20(p.tokenOut).safeTransfer(treasury, fee);
                ITreasury(treasury).notifyFee(p.tokenOut, p.partnerId);
            }
            emit SwapFeeCharged(p.tokenOut, p.partnerId, fee);
        }
        _deliver(p.tokenOut, _recipient(p.recipient), net);
    }

    function _deliver(address token, address to, uint256 amount) private {
        if (amount == 0 || to == address(this)) return;
        if (token == address(0)) {
            (bool ok,) = to.call{value: amount}("");
            if (!ok) revert EthTransferFailed();
        } else {
            IERC20(token).safeTransfer(to, amount);
        }
    }

    function _patch(IGenericSwapActions.SwapParams memory p) private pure {
        uint256 offset = p.patchOffset;
        if (offset == type(uint256).max) return;
        bytes memory data = p.swapData;
        if (offset < 4 || offset + 32 > data.length) revert PatchOutOfBounds(offset);
        uint256 amount = p.amountIn;
        assembly ("memory-safe") {
            mstore(add(add(data, 32), offset), amount)
        }
    }

    /// @dev The `(router, selector)` allowlist is enforced here, on the exact (post-patch) calldata, immediately
    ///      before the approval and the call, so no code path can reach the router call unchecked.
    function _callRouter(IGenericSwapActions.SwapParams memory p) private {
        if (p.swapData.length < 4) revert RouterNotAllowed(p.router, bytes4(0));
        bytes4 selector = bytes4(p.swapData);
        if (!MODULE_REGISTRY.isAllowedSwap(p.router, selector)) revert RouterNotAllowed(p.router, selector);
        // Defence in depth on top of registry exclusions. A router may itself be `tokenIn`/`tokenOut` (Curve LP
        // pools, WETH/wstETH wrappers): exact approval + balance deltas still bound the swap, and token-moving
        // selectors (`transfer`, `approve`, ...) can never be allowlisted in the registry.
        _checkTarget(p.router);

        bool native = p.tokenIn == address(0);
        if (!native) _approve(p.tokenIn, p.router, p.amountIn);
        (bool ok, bytes memory ret) = p.router.call{value: native ? p.amountIn : 0}(p.swapData);
        if (!native) _resetApproval(p.tokenIn, p.router);
        if (!ok) {
            if (ret.length == 0) revert SwapFailed();
            _bubble(ret);
        }
    }

    function _bal(address token) private view returns (uint256) {
        return token == address(0) ? address(this).balance : IERC20(token).balanceOf(address(this));
    }
}
