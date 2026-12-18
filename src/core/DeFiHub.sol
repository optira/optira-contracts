// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IDeFiHub, HubTypes} from "../interfaces/IDeFiHub.sol";
import {IModule, ICallbackModule} from "../interfaces/IModule.sol";
import {IModuleRegistry} from "../interfaces/IModuleRegistry.sol";
import {ISafeWalletFactory} from "../interfaces/ISafeWalletFactory.sol";
import {ISafe, SafeOperation} from "../interfaces/external/ISafe.sol";
import {IBalancerV3Vault} from "../interfaces/external/IFlashProviders.sol";
import {IPermit2} from "../interfaces/external/ITokens.sol";
import {TransientStorage} from "./libraries/TransientStorage.sol";
import {DataPiping} from "./libraries/DataPiping.sol";
import {FlashloanLib, IFlashCallbacks} from "./libraries/FlashloanLib.sol";

/// @title DeFiHub
/// @notice Singleton entrypoint executing recipes of registered, stateless modules via DELEGATECALL.
/// @dev The hub is the approval holder: users approve it for ERC-20 / ERC-721 pulls and name it as Permit2 spender.
///      Every pull is `from` the authenticated actor only (enforced in BaseModule / TokenModule / here), and no
///      generic call path may target Permit2 or a token with an allowance-spending selector (ModuleRegistry).
///      Holds no user balances between transactions.
///      All per-execution state lives in EIP-1153 transient storage. Persistent storage (relayer / Safe nonces)
///      is only ever written in hub context, so the contract is safe to DELEGATECALL from a smart wallet, in which
///      case the wallet itself is the actor and flashloans / Safe mode are disabled.
contract DeFiHub is IDeFiHub, IFlashCallbacks, EIP712 {
    /// @notice This contract's own address (distinguishes hub context from wallet DELEGATECALL context).
    address public immutable HUB_SELF = address(this);
    /// @notice Allowlist of modules, routers and flashloan providers.
    IModuleRegistry public immutable MODULE_REGISTRY;
    /// @notice Uniswap Permit2 (hub is the signature-transfer spender; `address(0)` disables Permit2 orders).
    IPermit2 public immutable PERMIT2;
    /// @notice Factory deploying Safes with this hub enabled.
    ISafeWalletFactory public immutable SAFE_FACTORY;

    /// @notice EIP-712 typehash for relayed execution.
    bytes32 public constant EXECUTE_TYPEHASH = keccak256(
        "Execute(uint8 mode,bytes32 safeParamsHash,bytes32 recipeHash,address signer,uint256 nonce,uint256 deadline)"
    );
    /// @notice EIP-712 typehash for Safe owner authorization.
    bytes32 public constant SAFE_OPERATION_TYPEHASH =
        keccak256("SafeOperation(address safe,bytes32 recipeHash,uint256 nonce)");

    /// @notice EIP-712 typehash of the Permit2 witness signed for `executeWithPermit2`.
    bytes32 public constant PERMIT2_WITNESS_TYPEHASH =
        keccak256("DeFiHubExecution(address hub,address executor,bytes32 recipeHash)");
    /// @notice Permit2 `witnessTypeString` (fixed: the caller can never choose how the witness is interpreted).
    string public constant PERMIT2_WITNESS_TYPE_STRING =
        "DeFiHubExecution witness)DeFiHubExecution(address hub,address executor,bytes32 recipeHash)TokenPermissions(address token,uint256 amount)";

    /// @inheritdoc IDeFiHub
    mapping(address => uint256) public nonces;
    /// @inheritdoc IDeFiHub
    mapping(address => uint256) public safeNonces;

    /// @param registry ModuleRegistry.
    /// @param permit2 Uniswap Permit2.
    /// @param safeFactory SafeWalletFactory (deployed with this hub's precomputed address).
    constructor(address registry, address permit2, address safeFactory) EIP712("DeFiHub", "1") {
        MODULE_REGISTRY = IModuleRegistry(registry);
        PERMIT2 = IPermit2(permit2);
        SAFE_FACTORY = ISafeWalletFactory(safeFactory);
    }

    modifier onlyHubContext() {
        if (address(this) != HUB_SELF) revert NotHubContext();
        _;
    }

    // =====================================================================================================
    //                                              ENTRYPOINTS
    // =====================================================================================================

    /// @inheritdoc IDeFiHub
    function execute(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe
    ) external payable returns (address actor) {
        _enter();
        actor = _resolveAndVerifyActor(mode, safeParams, recipe, msg.sender);
        _run(recipe);
        _exit();
        emit RecipeExecuted(msg.sender, actor, mode, recipe.steps.length);
    }

    /// @inheritdoc IDeFiHub
    function executeWithSig(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe,
        HubTypes.Auth calldata auth
    ) external payable onlyHubContext returns (address actor) {
        _enter();
        if (block.timestamp > auth.deadline) revert Expired();
        if (auth.nonce != nonces[auth.signer]) revert InvalidNonce();
        bytes32 digest = executeDigest(mode, safeParams, recipe, auth.signer, auth.nonce, auth.deadline);
        if (!SignatureChecker.isValidSignatureNow(auth.signer, digest, auth.signature)) revert InvalidSignature();
        unchecked {
            ++nonces[auth.signer];
        }
        actor = _resolveAndVerifyActor(mode, safeParams, recipe, auth.signer);
        _run(recipe);
        _exit();
        emit RecipeExecuted(auth.signer, actor, mode, recipe.steps.length);
    }

    /// @inheritdoc IDeFiHub
    function executeWithPermit2(HubTypes.Permit2Order calldata order, HubTypes.Recipe calldata recipe)
        external
        onlyHubContext
        returns (address actor)
    {
        _enter();
        if (order.executor != address(0) && msg.sender != order.executor) {
            revert UnauthorizedExecutor(order.executor, msg.sender);
        }
        actor = order.owner;
        if (actor == address(0)) revert InvalidSignature();
        // Witness is derived here from what will actually execute; Permit2 rejects the signature unless the owner
        // signed this exact (hub, executor, recipe). Owner/token/amount/nonce/deadline are covered by Permit2 itself.
        if (address(PERMIT2) == address(0)) revert Permit2Unavailable();
        PERMIT2.permitWitnessTransferFrom(
            order.permit,
            IPermit2.SignatureTransferDetails({to: address(this), requestedAmount: order.permit.permitted.amount}),
            actor,
            permit2Witness(order.executor, recipe),
            PERMIT2_WITNESS_TYPE_STRING,
            order.signature
        );
        TransientStorage.setActor(actor, false);
        _run(recipe);
        _exit();
        emit RecipeExecuted(msg.sender, actor, HubTypes.ExecutionMode.SELF, recipe.steps.length);
    }

    /// @inheritdoc IDeFiHub
    function permit2Witness(address executor, HubTypes.Recipe calldata recipe) public view returns (bytes32) {
        return keccak256(abi.encode(PERMIT2_WITNESS_TYPEHASH, HUB_SELF, executor, keccak256(abi.encode(recipe))));
    }

    /// @inheritdoc IDeFiHub
    function executeAsSafeDelegate(bytes32 moduleId, bytes calldata data) external returns (bytes32) {
        if (msg.sender != HUB_SELF || address(this) == HUB_SELF) revert InvalidDelegateContext();
        // Bind to the exact (wallet, module, data) the hub committed to for this single call.
        bytes32 commit = keccak256(abi.encode(address(this), moduleId, keccak256(data)));
        if (DeFiHub(payable(HUB_SELF)).pendingDelegateCommit() != commit) revert InvalidDelegateContext();
        if (moduleId == HubTypes.FLASHLOAN_MODULE_ID) revert UnknownModule(moduleId);
        address module = MODULE_REGISTRY.getModule(moduleId);
        if (module == address(0)) revert UnknownModule(moduleId);
        // Running as the Safe itself: the Safe is the actor and acts directly (not via module calls).
        TransientStorage.setActor(address(this), false);
        bytes32 out = _delegateModule(module, data);
        TransientStorage.clearActor();
        return out;
    }

    /// @notice Commitment for the in-flight `executeAsSafeDelegate` call (read by the wallet-side bridge).
    function pendingDelegateCommit() external view returns (bytes32) {
        return TransientStorage.delegateCommit();
    }

    // =====================================================================================================
    //                                          FLASHLOAN CALLBACKS
    // =====================================================================================================

    /// @inheritdoc IFlashCallbacks
    function onMorphoFlashLoan(uint256 assets, bytes calldata data) external onlyHubContext {
        FlashloanLib.requireDepth();
        HubTypes.FlashBody memory b = _decodeFlash(data);
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = assets;
        FlashloanLib.verifyAndPop(address(this), b.tokens, amounts, data);
        _runSteps(b.innerSteps);
        FlashloanLib.approveExact(b.tokens[0], msg.sender, assets);
    }

    /// @inheritdoc IFlashCallbacks
    function executeOperation(
        address[] calldata assets,
        uint256[] calldata amounts,
        uint256[] calldata premiums,
        address initiator,
        bytes calldata params
    ) external onlyHubContext returns (bool) {
        FlashloanLib.requireDepth();
        FlashloanLib.verifyAndPop(initiator, assets, amounts, params);
        HubTypes.FlashBody memory b = _decodeFlash(params);
        _runSteps(b.innerSteps);
        FlashloanLib.checkFees(b, premiums);
        for (uint256 i; i < assets.length; ++i) {
            FlashloanLib.approveExact(assets[i], msg.sender, amounts[i] + premiums[i]);
        }
        return true;
    }

    /// @inheritdoc IFlashCallbacks
    function receiveFlashLoan(
        address[] calldata tokens,
        uint256[] calldata amounts,
        uint256[] calldata feeAmounts,
        bytes calldata userData
    ) external onlyHubContext {
        FlashloanLib.requireDepth();
        FlashloanLib.verifyAndPop(address(this), tokens, amounts, userData);
        HubTypes.FlashBody memory b = _decodeFlash(userData);
        _runSteps(b.innerSteps);
        FlashloanLib.checkFees(b, feeAmounts);
        for (uint256 i; i < tokens.length; ++i) {
            FlashloanLib.pay(tokens[i], msg.sender, amounts[i] + feeAmounts[i]);
        }
    }

    /// @inheritdoc IFlashCallbacks
    function onBalancerV3Unlock(bytes calldata data) external onlyHubContext returns (bytes memory) {
        FlashloanLib.requireDepth();
        HubTypes.FlashBody memory b = _decodeFlash(data);
        FlashloanLib.verifyAndPop(address(this), b.tokens, b.amounts, data);
        FlashloanLib.balancerV3Borrow(msg.sender, b);
        _runSteps(b.innerSteps);
        FlashloanLib.balancerV3Repay(msg.sender, b);
        return "";
    }

    /// @inheritdoc IFlashCallbacks
    function uniswapV3FlashCallback(uint256 fee0, uint256 fee1, bytes calldata data) external onlyHubContext {
        FlashloanLib.requireDepth();
        HubTypes.FlashBody memory b = _decodeFlash(data);
        FlashloanLib.verifyAndPop(address(this), b.tokens, b.amounts, data);
        _runSteps(b.innerSteps);
        uint256[] memory fees = new uint256[](2);
        fees[0] = fee0;
        fees[1] = fee1;
        FlashloanLib.checkFees(b, fees);
        FlashloanLib.pay(b.tokens[0], msg.sender, b.amounts[0] + fee0);
        FlashloanLib.pay(b.tokens[1], msg.sender, b.amounts[1] + fee1);
    }

    /// @inheritdoc IFlashCallbacks
    function unlockCallback(bytes calldata data) external onlyHubContext returns (bytes memory) {
        FlashloanLib.requireDepth();
        (uint8 kind, bytes memory inner) = abi.decode(data, (uint8, bytes));
        if (kind == HubTypes.KIND_MODULE_CALLBACK) {
            FlashloanLib.verifyAndPop(address(this), new address[](0), new uint256[](0), data);
            (bytes32 moduleId, bytes memory moduleData) = abi.decode(inner, (bytes32, bytes));
            address module = MODULE_REGISTRY.getModule(moduleId);
            if (module == address(0)) revert UnknownModule(moduleId);
            (bool ok, bytes memory ret) =
                module.delegatecall(abi.encodeCall(ICallbackModule.executeCallback, (moduleData)));
            if (!ok) _bubble(ret);
            return abi.decode(ret, (bytes));
        }
        HubTypes.FlashBody memory b = abi.decode(inner, (HubTypes.FlashBody));
        FlashloanLib.verifyAndPop(address(this), b.tokens, b.amounts, data);
        FlashloanLib.uniV4Borrow(msg.sender, b);
        _runSteps(b.innerSteps);
        FlashloanLib.uniV4Repay(msg.sender, b);
        return "";
    }

    // =====================================================================================================
    //                                              DIGESTS
    // =====================================================================================================

    /// @inheritdoc IDeFiHub
    function executeDigest(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe,
        address signer,
        uint256 nonce,
        uint256 deadline
    ) public view returns (bytes32) {
        bytes32 safeParamsHash = keccak256(abi.encode(safeParams.safeAddress, safeParams.createData));
        return _hashTypedDataV4(
            keccak256(
                abi.encode(
                    EXECUTE_TYPEHASH,
                    uint8(mode),
                    safeParamsHash,
                    keccak256(abi.encode(recipe)),
                    signer,
                    nonce,
                    deadline
                )
            )
        );
    }

    /// @inheritdoc IDeFiHub
    function safeOperationDigest(address safe, HubTypes.Recipe calldata recipe) external view returns (bytes32) {
        return keccak256(_safeOperationPreimage(safe, keccak256(abi.encode(recipe)), safeNonces[safe]));
    }

    // =====================================================================================================
    //                                          ACTOR RESOLUTION
    // =====================================================================================================

    function _resolveAndVerifyActor(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe,
        address verifiedCaller
    ) private returns (address actor) {
        if (address(this) != HUB_SELF) {
            // Wallet DELEGATECALL context: the wallet authorized this itself and is the actor.
            if (mode != HubTypes.ExecutionMode.SELF) revert InvalidMode();
            actor = address(this);
            TransientStorage.setActor(actor, false);
            return actor;
        }
        if (mode == HubTypes.ExecutionMode.SELF) {
            actor = verifiedCaller;
            TransientStorage.setActor(actor, false);
        } else if (mode == HubTypes.ExecutionMode.SAFE) {
            actor = safeParams.safeAddress;
            _verifySafe(actor, verifiedCaller, safeParams.signatures, recipe, false);
            TransientStorage.setActor(actor, true);
        } else if (mode == HubTypes.ExecutionMode.CREATE_AND_EXECUTE_SAFE) {
            HubTypes.SafeCreateData calldata c = safeParams.createData;
            actor = SAFE_FACTORY.createSafe(c.owners, c.threshold, c.saltNonce, c.fallbackHandler);
            _verifySafe(actor, verifiedCaller, safeParams.signatures, recipe, true);
            TransientStorage.setActor(actor, true);
        } else {
            revert InvalidMode();
        }
    }

    /// @dev Verifies module enablement and that `caller` holds the Safe's full authority for this recipe.
    function _verifySafe(
        address safe,
        address caller,
        bytes calldata signatures,
        HubTypes.Recipe calldata recipe,
        bool requireOwner
    ) private {
        if (safe.code.length == 0) revert ModuleNotEnabled(safe);
        ISafe s = ISafe(safe);
        if (!s.isModuleEnabled(HUB_SELF)) revert ModuleNotEnabled(safe);
        bool owner = s.isOwner(caller);
        if (requireOwner && !owner) revert NotSafeOwner(caller);
        if (caller == safe) return;
        if (owner && s.getThreshold() == 1) return;
        if (signatures.length == 0) revert UnauthorizedSafeCaller(safe, caller);
        // Threshold signatures over a nonce-bound EIP-712 digest; the preimage is passed as `data` so contract
        // owners (EIP-1271, v == 0) verify against the same bytes Safe hashes (GS027).
        uint256 nonce = safeNonces[safe];
        bytes memory preimage = _safeOperationPreimage(safe, keccak256(abi.encode(recipe)), nonce);
        s.checkSignatures(keccak256(preimage), preimage, signatures);
        safeNonces[safe] = nonce + 1;
    }

    function _safeOperationPreimage(address safe, bytes32 recipeHash, uint256 nonce)
        private
        view
        returns (bytes memory)
    {
        bytes32 structHash = keccak256(abi.encode(SAFE_OPERATION_TYPEHASH, safe, recipeHash, nonce));
        return abi.encodePacked(hex"1901", _domainSeparatorV4(), structHash);
    }

    // =====================================================================================================
    //                                            EXECUTION LOOP
    // =====================================================================================================

    function _enter() private {
        if (TransientStorage.isLocked()) revert Reentrancy();
        if (MODULE_REGISTRY.paused()) revert Paused();
        TransientStorage.setLock(true);
    }

    function _exit() private {
        if (TransientStorage.callbackDepth() != 0) revert FrameNotConsumed();
        TransientStorage.clearActor();
        TransientStorage.clearRegisters();
        TransientStorage.setDelegateCommit(bytes32(0));
        TransientStorage.setLock(false);
    }

    function _run(HubTypes.Recipe calldata recipe) private {
        _runSteps(recipe.steps);
    }

    function _runSteps(HubTypes.Step[] memory steps) private {
        address actor = TransientStorage.activeActor();
        for (uint256 i; i < steps.length; ++i) {
            HubTypes.Step memory step = steps[i];
            bytes memory data = DataPiping.resolve(step.data, step.inputs, actor);
            bytes32 output;
            if (step.moduleId == HubTypes.FLASHLOAN_MODULE_ID) {
                if (address(this) != HUB_SELF) revert NotHubContext();
                if (step.executeAsSafeDelegate) revert InvalidDelegateContext();
                FlashloanLib.initiate(abi.decode(data, (HubTypes.FlashParams)), MODULE_REGISTRY, actor);
            } else {
                address module = MODULE_REGISTRY.getModule(step.moduleId);
                if (module == address(0)) revert UnknownModule(step.moduleId);
                if (step.executeAsSafeDelegate) {
                    output = _executeViaSafe(actor, step.moduleId, data);
                } else {
                    output = _delegateModule(module, data);
                }
            }
            if (step.outputRegister != HubTypes.NO_OUTPUT) {
                TransientStorage.setRegister(step.outputRegister, output);
            }
        }
    }

    function _executeViaSafe(address safe, bytes32 moduleId, bytes memory data) private returns (bytes32) {
        if (!TransientStorage.isSafeMode() || address(this) != HUB_SELF) revert SafeModeRequired();
        TransientStorage.setDelegateCommit(keccak256(abi.encode(safe, moduleId, keccak256(data))));
        (bool ok, bytes memory ret) = ISafe(safe)
            .execTransactionFromModuleReturnData(
                HUB_SELF, 0, abi.encodeCall(this.executeAsSafeDelegate, (moduleId, data)), SafeOperation.DELEGATE_CALL
            );
        TransientStorage.setDelegateCommit(bytes32(0));
        if (!ok) _bubble(ret);
        return ret.length >= 32 ? abi.decode(ret, (bytes32)) : bytes32(0);
    }

    function _delegateModule(address module, bytes memory data) private returns (bytes32) {
        (bool ok, bytes memory ret) = module.delegatecall(abi.encodeCall(IModule.executeStep, (data)));
        if (!ok) _bubble(ret);
        return ret.length >= 32 ? abi.decode(ret, (bytes32)) : bytes32(0);
    }

    function _decodeFlash(bytes calldata data) private pure returns (HubTypes.FlashBody memory b) {
        (uint8 kind, bytes memory inner) = abi.decode(data, (uint8, bytes));
        if (kind != HubTypes.KIND_FLASH) revert FlashloanLib.FrameMismatch();
        b = abi.decode(inner, (HubTypes.FlashBody));
    }

    function _bubble(bytes memory ret) private pure {
        if (ret.length == 0) revert DelegateCallFailed();
        assembly ("memory-safe") {
            revert(add(ret, 32), mload(ret))
        }
    }

    // =====================================================================================================
    //                                              RECEIVERS
    // =====================================================================================================

    /// @notice Accept ETH (WETH unwraps, protocol refunds, V4 takes).
    receive() external payable {}

    /// @notice Accept ERC-721 transfers only during execution (positions are always forwarded to the actor).
    function onERC721Received(address, address, uint256, bytes calldata) external view returns (bytes4) {
        if (!TransientStorage.isLocked()) revert NotInExecution();
        return this.onERC721Received.selector;
    }
}
