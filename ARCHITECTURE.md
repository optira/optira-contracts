# Architecture

This document describes how DeFiHub works, from its source in [`src/`](src/). Addresses and the deployed configuration are in [`DEPLOYMENT.md`](DEPLOYMENT.md); who can change what is in [`SECURITY_MODEL.md`](SECURITY_MODEL.md).

## Components

| Contract | File | Role |
|---|---|---|
| DeFiHub | `src/core/DeFiHub.sol` | Entry point. Resolves the actor, runs the recipe's steps, holds the reentrancy lock. The spender users approve. No owner, no storage except signature nonces. |
| ModuleRegistry | `src/core/ModuleRegistry.sol` | Configuration read by the hub and the modules on every call. Admin and guardian roles. |
| Treasury | `src/core/Treasury.sol` | Swap-fee sink with a split between the protocol and referral partners. Owner role. |
| SafeWalletFactory | `src/wallet/SafeWalletFactory.sol` | Creates Safe 1.4.1 wallets with DeFiHub enabled as a Safe module. No owner. |
| SafeModuleSetup | `src/wallet/SafeModuleSetup.sol` | Enables the hub as a module while a new Safe runs `setup`. Works only by `DELEGATECALL`. |
| BaseModule | `src/modules/BaseModule.sol` | Abstract base of modules: actor context, pulls from the actor, target checks. Not deployed on its own. |
| DataPiping, FlashloanLib, TransientStorage | `src/core/libraries/` | Internal libraries: input bindings, the flash-loan engine, transient (EIP-1153) state. |

The modules registered today (a token module and a swap module) are separate contracts whose source is not in this repository. They follow the `IModule` interface and are built on `BaseModule`.

## Recipes

A recipe (`HubTypes.Recipe` in `src/interfaces/IDeFiHub.sol`) is an ordered list of steps. All steps run in one transaction; if one reverts, everything reverts.

```solidity
struct Step {
    bytes32 moduleId;            // which module runs the step
    bytes data;                  // 4-byte action selector + ABI-encoded arguments
    InputBinding[] inputs;       // values patched into `data` just before the step runs
    uint8 outputRegister;        // where to store the step's 32-byte output; 0xff = discard
    bool executeAsSafeDelegate;  // SAFE mode only: run the module inside the Safe itself
}
```

- **Module ids** are `bytes32` keys. The registry's `setModule(string,address)` uses `keccak256(bytes(name))`, so the registered token module is `keccak256("TokenModule")` and the swap module is `keccak256("GenericSwapModule")`. The id `keccak256("defihub.module.FLASHLOAN")` is reserved for the hub's own flash-loan engine.
- **Registers.** There are 32 registers in transient storage. A step can write its output to one, and a later step can read it.
- **Input bindings** (`src/core/libraries/DataPiping.sol`) overwrite a 32-byte word of the step data at a byte offset with a register, the hub's balance of a token, or the actor's balance of a token (`token = address(0)` reads the ETH balance). The step data in the recipe is never changed; the patched copy is what runs.
- **Conventions** shared by modules (`src/interfaces/IModuleActions.sol`): a recipient of `address(0)` means the actor, `address(1)` (`HubTypes.THIS`) means the executing contract (normally the hub), and an amount of `type(uint256).max` means "all".

## Entry points and the actor

The **actor** is the account a recipe acts for. Modules pull tokens only from the actor and send outputs to it by default. The hub keeps the actor in transient storage for the duration of the recipe.

| Entry point | Who authenticates | Actor |
|---|---|---|
| `execute(mode, safeParams, recipe)` | `msg.sender` | see the modes below |
| `executeWithSig(mode, safeParams, recipe, auth)` | an EIP-712 signature by `auth.signer` (ECDSA, or ERC-1271 for a contract), with a sequential per-signer nonce and a deadline | see the modes below, with the signer in place of `msg.sender` |
| `executeWithPermit2(order, recipe)` | a Permit2 `permitWitnessTransferFrom` signature by `order.owner` | `order.owner`, in SELF mode |

Execution modes (`HubTypes.ExecutionMode`):

- **SELF**: the actor is the authenticated caller (or signer).
- **SAFE**: the actor is `safeParams.safeAddress`. The Safe must have the hub enabled as a Safe module. The caller must be the Safe itself, an owner of a Safe whose threshold is 1, or anyone who provides the owners' signatures (up to the threshold) over the `SafeOperation(safe, recipeHash, nonce)` digest. Each use of signatures increments the Safe's nonce in the hub (`safeNonces`).
- **CREATE_AND_EXECUTE_SAFE**: the hub first asks the SafeWalletFactory for the Safe with the given owners, threshold, salt and fallback handler (creating it if needed). The caller must be one of its owners. Then it continues as in SAFE mode.

Signatures:

- `executeWithSig` signs `Execute(uint8 mode, bytes32 safeParamsHash, bytes32 recipeHash, address signer, uint256 nonce, uint256 deadline)` in the EIP-712 domain `DeFiHub`, version `1`, chain id and hub address. `executeDigest` returns the digest to sign.
- `executeWithPermit2` asks Permit2 to move `order.permit` (one token and amount) from the owner to the hub. The Permit2 witness is computed by the hub, never supplied by the caller: `DeFiHubExecution(address hub, address executor, bytes32 recipeHash)`. A signature is therefore valid only for this hub, this executor (or any relayer when `executor` is zero) and this exact recipe. `permit2Witness` returns the value to sign. Replay protection and expiry come from the Permit2 nonce and deadline.
- `recipeHash` is always `keccak256(abi.encode(recipe))`.

## Execution

For every entry point the hub:

1. takes the reentrancy lock (a transient flag) and reverts if the registry is paused;
2. resolves and checks the actor;
3. runs the steps in order. For each step it applies the input bindings, then:
   - for the reserved flash-loan id, runs the flash-loan engine (below);
   - otherwise looks up the module in the registry (an unknown id reverts) and calls the module's `executeStep(data)` by `DELEGATECALL`, or, when `executeAsSafeDelegate` is set in SAFE mode, asks the Safe to run it (below);
   - stores the step's output in its register, if one is named;
4. checks that every flash-loan frame was consumed, clears the actor, the registers and the Safe commitment, and releases the lock;
5. emits `RecipeExecuted(caller, actor, mode, steps)`.

Because modules run by `DELEGATECALL`, their code runs in the hub's context: tokens they pull arrive at the hub, and their outgoing calls come from the hub's address.

### Running in a Safe

A step with `executeAsSafeDelegate` (SAFE mode only) makes the hub call the Safe's `execTransactionFromModuleReturnData` with a `DELEGATECALL` back into the hub's `executeAsSafeDelegate(moduleId, data)`. Inside the Safe, that function checks a one-time commitment the hub stored just before (Safe address, module id, hash of the data), then runs the module by `DELEGATECALL`, so the module acts as the Safe itself.

### Wallet context

`execute` can also run when a smart wallet calls the hub's code by `DELEGATECALL`. Then the wallet itself is the actor, only SELF mode is allowed, and flash loans and Safe mode are disabled. `executeWithSig` and `executeWithPermit2` work only at the hub's own address. Anyone who can make a wallet `DELEGATECALL` into the hub can act as that wallet; see [`SECURITY_MODEL.md`](SECURITY_MODEL.md).

## Modules

A module is a stateless contract with one entry point, `executeStep(bytes data)`, which `BaseModule` guards: it reverts unless it runs by `DELEGATECALL` and an actor is set. The first 4 bytes of `data` select the action.

What `BaseModule` provides:

- **Pulls from the actor only.** In SELF mode a pull is `token.transferFrom(actor, hub, amount)`: it spends the actor's allowance to the hub. In SAFE mode the Safe transfers the tokens to the hub through `execTransactionFromModule`. No module takes a `from` address from recipe data.
- **Calls as the actor** (`_callAsActor`, `_takerCall`) are refused unless the module allows that exact target and selector. The default allows nothing.
- **Target checks** (`_checkTarget`): generic call paths may not call the registry, the hub, a protected address or a registered module.
- **Exact approvals** that are reset after use.

## ModuleRegistry

The registry answers the hub's and the modules' questions: which module serves an id, whether a `(router, selector)` pair may be called by a swap, whether a flash-loan provider or a curated target is allowed, whether an address is protected, what the swap fee is, and whether execution is paused.

Rules enforced in the registry's code:

- A **module** must be a contract, not protected and not an allowed router.
- A **router function** (`setSwapSelector`) must be on a contract that is not protected and not a registered module, and its selector must not be one of 26 refused selectors: the ERC-20, ERC-721 and ERC-1155 transfer and approval functions, EIP-2612 and DAI permits, DAI `move` and `pull`, `burnFrom`, ERC-1363 `transferFromAndCall`, ERC-777 `operatorSend`, and the Permit2 transfer, approve and permit functions (`isForbiddenSwapSelector`).
- **Protected addresses** can never become routers or modules. The registry protects itself at construction; the admin protects others with `protectAddress`; setting a treasury protects it.
- The **swap fee** is at most 1% (100 bps) of a swap's output, and applies only when a treasury is set.
- `isAllowedSwap` and `isAllowedFlashloanProvider` return false while the registry is paused, and the hub refuses to start a recipe.

Roles:

- `admin`: everything above, plus `unpause`, `setGuardian`, `setUniV3Factory` and a two-step `transferAdmin` / `acceptAdmin`.
- `guardian` (or the admin): `pause`, `revokeModule`, `revokeRouterSelector`, `revokeFlashloanProvider`, `revokeTarget`. The guardian cannot add anything and cannot unpause.

## Flash loans

A step with the reserved id `keccak256("defihub.module.FLASHLOAN")` borrows from a provider and runs its inner steps inside the provider's callback (`src/core/libraries/FlashloanLib.sol`). Supported provider types: Morpho (1), Aave V3 and Spark (2), Balancer V2 (3), Balancer V3 (4), Uniswap V3 pools (5, checked against the Uniswap V3 factory set in the registry) and the Uniswap V4 PoolManager (6). Every other provider must be allowed in the registry for its type.

Before calling the provider, the hub pushes a frame hash on a transient stack: the expected caller, callback selector, initiator, tokens, amounts, payload hash and actor. The callback is accepted only if it matches the top frame, which it pops before any inner step runs. Fees are bounded by `maxFees`, repayment is exact, and approvals given to the provider are reset. Flash loans run only at the hub's own address.

The same frame mechanism lets a module receive a Uniswap V4 `unlockCallback` for its own action.

At block 26,656,357 no flash-loan provider is allowed and no Uniswap V3 factory is set, so flash-loan steps revert.

## Treasury

When a swap module charges a fee, it sends the fee to the Treasury and calls `notifyFee(token, partnerId)`. The Treasury credits only what arrived and was not yet accounted for: `balance - accounted[token]`. If `partnerId` is an active partner, the partner's share (`shareBps`, up to 100%) is credited to it and the rest to the protocol. ETH fees are booked under `address(0)`.

- `claimPartner(partnerId, token, to)`: by the partner's current account.
- `claimProtocol(token, to)` and `setPartner(...)`: by the owner (two-step ownership; `renounceOwnership` is disabled).

The registry's swap fee is 0 and no treasury is set at block 26,656,357, so the Treasury receives nothing today.

## Safe wallets

`SafeWalletFactory.createSafe(owners, threshold, saltNonce, fallbackHandler)` creates a Safe 1.4.1 proxy through the Safe proxy factory. Its `setup` call `DELEGATECALL`s `SafeModuleSetup.enableModules([hub])`, so the new Safe has the hub enabled as a Safe module from the start. The address depends on the full initializer and the salt; if someone else creates the same Safe first, it is identical and the factory returns it. `predictSafe` returns the address in advance.

A Safe with the hub enabled lets the hub act for it in SAFE mode, under the rules in "Entry points and the actor".

## Transient state

`src/core/libraries/TransientStorage.sol` keeps all per-transaction state in EIP-1153 transient storage: the lock, the actor and its Safe-mode flag, the 32 registers, the flash-loan frame stack (at most 8 deep) and the pending Safe commitment. The hub clears it at the end of every recipe. The only persistent storage of the hub is the two nonce mappings, `nonces` (for `executeWithSig`) and `safeNonces` (for Safe signatures).

## Events

| Contract | Events |
|---|---|
| DeFiHub | `RecipeExecuted(caller, actor, mode, steps)` |
| ModuleRegistry | `ModuleSet`, `ModuleNamed`, `ModuleRevoked`, `SwapSelectorSet`, `FlashloanProviderSet`, `TargetSet`, `UniV3FactorySet`, `AddressProtected`, `SwapFeeSet`, `PausedSet`, `GuardianSet`, `AdminTransferStarted`, `AdminTransferred` |
| Treasury | `FeeCredited`, `PartnerSet`, `PartnerClaimed`, `ProtocolClaimed`, and OpenZeppelin's ownership events |
| SafeWalletFactory | `SafeCreated(safe, creator, threshold, saltNonce)` |

The registry's events are its full configuration history.

## What is not in this repository

- The registered modules (token module and swap module). Their call format is described in [`docs/swap-integration.md`](docs/swap-integration.md).
- Optira's executor and strategies, which a swap step calls as an allowed router for Optira's routes.
- Optira's off-chain routing engine, which builds the recipes that Optira's app and API send.
