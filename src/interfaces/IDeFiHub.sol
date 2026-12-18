// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPermit2} from "./external/ITokens.sol";

/// @title DeFiHub shared types
/// @notice Types shared by the hub, modules, and off-chain recipe builders.
library HubTypes {
    /// @notice Who the recipe acts for.
    enum ExecutionMode {
        SELF,
        SAFE,
        CREATE_AND_EXECUTE_SAFE
    }

    /// @notice Source used to patch a 32-byte word into step calldata before execution.
    enum InputSource {
        REGISTER, // Register[index]
        BALANCE_OF_HUB, // token.balanceOf(address(this)) (token == address(0) => native ETH)
        BALANCE_OF_ACTOR // token.balanceOf(activeActor)
    }

    /// @notice Parameters for deploying a new Safe in CREATE_AND_EXECUTE_SAFE mode.
    struct SafeCreateData {
        address[] owners;
        uint256 threshold;
        uint256 saltNonce;
        address fallbackHandler;
    }

    /// @notice Safe selection / authorization data.
    struct SafeParams {
        address safeAddress;
        SafeCreateData createData;
        bytes signatures;
    }

    /// @notice Patches `data[offset:offset+32]` with a dynamic value before the step runs.
    struct InputBinding {
        InputSource source;
        uint8 index; // register index (REGISTER) - ignored otherwise
        address token; // token for balance sources
        uint32 offset; // byte offset in step data (must be >= 4, i.e. after the action selector)
    }

    /// @notice One recipe step.
    struct Step {
        bytes32 moduleId;
        bytes data;
        InputBinding[] inputs;
        uint8 outputRegister; // NO_OUTPUT (0xff) to discard
        bool executeAsSafeDelegate;
    }

    /// @notice An ordered list of steps executed atomically.
    struct Recipe {
        Step[] steps;
    }

    /// @notice Relayed authorization for `executeWithSig`.
    struct Auth {
        address signer;
        uint256 nonce;
        uint256 deadline;
        bytes signature;
    }

    /// @notice Gasless order for `executeWithPermit2`: a Permit2 witness transfer signed by `owner`.
    /// @dev The witness is never supplied by the caller: the hub derives it from (hub, executor, recipe) and
    ///      Permit2 verifies `signature` against it, so the signature authorizes exactly this recipe.
    struct Permit2Order {
        IPermit2.PermitTransferFrom permit; // token + amount pulled into the hub, Permit2 nonce, deadline
        address owner; // signer; becomes the SELF actor
        address executor; // only this address may submit (`address(0)` = any relayer)
        bytes signature; // Permit2 PermitWitnessTransferFrom signature (ECDSA / EIP-2098 / ERC-1271)
    }

    /// @notice Flashloan step payload (step.data for the reserved FLASHLOAN module id).
    struct FlashParams {
        uint8 providerType;
        address provider; // lender / vault / pool / pool manager
        address[] tokens;
        uint256[] amounts;
        uint256[] maxFees;
        uint24 uniV3Fee; // fee tier, UNIV3 only (pool verified via canonical factory)
        Step[] innerSteps;
    }

    /// @notice Body of a flashloan callback, committed in the frame hash.
    struct FlashBody {
        address[] tokens;
        uint256[] amounts;
        uint256[] maxFees;
        Step[] innerSteps;
    }

    uint8 internal constant NO_OUTPUT = type(uint8).max;
    uint8 internal constant MAX_REGISTERS = 32;

    /// @notice Reserved module id that routes a step to the native flashloan engine.
    bytes32 internal constant FLASHLOAN_MODULE_ID = keccak256("defihub.module.FLASHLOAN");

    // Flashloan provider types (also used by ModuleRegistry allowlist).
    uint8 internal constant PROVIDER_MORPHO = 1;
    uint8 internal constant PROVIDER_AAVE_V3 = 2; // Aave V3 & Spark (same Pool ABI)
    uint8 internal constant PROVIDER_BALANCER_V2 = 3;
    uint8 internal constant PROVIDER_BALANCER_V3 = 4;
    uint8 internal constant PROVIDER_UNIV3 = 5; // verified per-pool via factory.getPool
    uint8 internal constant PROVIDER_UNIV4 = 6;

    // Callback payload kinds.
    uint8 internal constant KIND_FLASH = 1;
    uint8 internal constant KIND_MODULE_CALLBACK = 2;

    /// @notice Recipient sentinel resolving to `address(this)` (the hub, or the wallet in delegate context).
    address internal constant THIS = address(1);
}

/// @title IDeFiHub
/// @notice Main entrypoint of the modular DeFi execution hub.
interface IDeFiHub {
    error Reentrancy();
    error Paused();
    error UnknownModule(bytes32 moduleId);
    error InvalidMode();
    error ModuleNotEnabled(address safe);
    error UnauthorizedSafeCaller(address safe, address caller);
    error NotSafeOwner(address caller);
    error SafeModeRequired();
    error NotHubContext();
    error InvalidDelegateContext();
    error InvalidSignature();
    error InvalidNonce();
    error Expired();
    error DelegateCallFailed();
    error FrameNotConsumed();
    error NotInExecution();
    error UnauthorizedExecutor(address executor, address caller);
    /// @notice Permit2 is not configured for this deployment.
    error Permit2Unavailable();

    /// @notice Emitted after a recipe executes.
    event RecipeExecuted(address indexed caller, address indexed actor, HubTypes.ExecutionMode mode, uint256 steps);

    /// @notice Execute a recipe authenticated by `msg.sender`.
    /// @param mode SELF, SAFE or CREATE_AND_EXECUTE_SAFE.
    /// @param safeParams Safe selection/creation data and owner signatures.
    /// @param recipe Steps to execute atomically.
    /// @return actor The resolved active actor.
    function execute(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe
    ) external payable returns (address actor);

    /// @notice Execute a recipe authenticated by an EIP-712 (EOA) or ERC-1271 (contract) signature.
    /// @param auth Signer, sequential nonce, deadline and signature.
    /// @return actor The resolved active actor.
    function executeWithSig(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe,
        HubTypes.Auth calldata auth
    ) external payable returns (address actor);

    /// @notice Gasless execution: any relayer submits an owner's Permit2 witness signature.
    /// @dev Pulls `order.permit` from `order.owner` into the hub (the Permit2 spender), with the witness computed
    ///      on-chain as `permit2Witness(order.executor, recipe)`. Then runs `recipe` in SELF mode with
    ///      `order.owner` as actor (`address(0)` recipients resolve to the owner). Replay protection and expiry
    ///      come from the Permit2 nonce and deadline.
    /// @return actor `order.owner`.
    function executeWithPermit2(HubTypes.Permit2Order calldata order, HubTypes.Recipe calldata recipe)
        external
        returns (address actor);

    /// @notice Permit2 witness (EIP-712 struct hash of `DeFiHubExecution`) an owner signs for `executeWithPermit2`.
    function permit2Witness(address executor, HubTypes.Recipe calldata recipe) external view returns (bytes32);

    /// @notice Bridge executed inside a Safe via `DelegateCall`; runs one registered module in the Safe's context.
    /// @dev Only callable when `msg.sender == HUB_SELF && address(this) != HUB_SELF`.
    function executeAsSafeDelegate(bytes32 moduleId, bytes calldata data) external returns (bytes32);

    /// @notice EIP-712 digest a relayed signer must sign for `executeWithSig`.
    function executeDigest(
        HubTypes.ExecutionMode mode,
        HubTypes.SafeParams calldata safeParams,
        HubTypes.Recipe calldata recipe,
        address signer,
        uint256 nonce,
        uint256 deadline
    ) external view returns (bytes32);

    /// @notice Digest Safe owners sign (raw ECDSA / approveHash / ERC-1271) to authorize a recipe for `safe`.
    function safeOperationDigest(address safe, HubTypes.Recipe calldata recipe) external view returns (bytes32);

    /// @notice Sequential nonce of a relayed signer.
    function nonces(address signer) external view returns (uint256);

    /// @notice Sequential nonce consumed by threshold-signature Safe operations.
    function safeNonces(address safe) external view returns (uint256);
}
