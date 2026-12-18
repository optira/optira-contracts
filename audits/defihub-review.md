# DeFiHub: internal review summary

**This is not an external audit.** It summarises Optira's internal review of the DeFiHub source in this repository, as deployed on Ethereum mainnet on 2026-12-16. The full review notes and their proof-of-concept tests are not published. This page states the results as trust assumptions and warnings for users and integrators.

## Scope and method

- **Reviewed:** DeFiHub, ModuleRegistry, Treasury, the libraries, `BaseModule`, SafeWalletFactory and SafeModuleSetup in [`../src/`](../src/), against the configuration on chain. The source of the two registered modules was read where the hub's behaviour depends on it, from copies of their source (the token module's copy differs from the deployed text, but compiles to the same code apart from the metadata hash); their exact deployed source was added to this repository later the same day (version 2.1.0, `src/modules/asm/` and `src/modules/common/`).
- **Provenance:** the reviewed hub, registry, Treasury, library and wallet files are the deployed source, byte for byte, and so are the module files now in this repository (see [`README.md`](README.md#source-check-2026-12-18)).
- **Method:** code reading; proof-of-concept tests on a local build for the findings marked "confirmed by test" and for control cases (a stranger cannot act as another user's Safe, and cannot pause the registry or register a module); reads of the roles, the configuration and the event history on chain, at block 26,656,303.
- **Date:** 2026-12-18. No external auditor took part.

## Result

No critical or high finding. The review found no way for an outsider to take user funds or to block the hub.

What held up: the checks of who a recipe acts for (the sender, a verified signer, a Permit2-verified owner or an authorised Safe), the binding of every signature to the exact recipe, pulls only from that account, the reentrancy lock, the flash-loan frame checks, and the one-time commitment of the Safe bridge.

The main risk is **trust in the registry admin**. It is described first below.

## Trust assumptions and warnings

### R1 (trust). The registry admin controls every approval to the hub and every hub-enabled Safe. Confirmed by test

Modules run by `DELEGATECALL` inside the hub, so their calls come from the hub. The registry admin can register or replace a module at once (`setModule`). Such a module can therefore:

- spend every token approval that any user gave the hub, up to each user's balance and allowance;
- act for every Safe that has the hub enabled as a module (every Safe made by the SafeWalletFactory has it): move its assets, add owners and change its threshold, without the Safe owners' consent.

The registry admin, the guardian and the Treasury owner are the same Optira Safe, 2 of 4 signers, with no timelock. Because the guardian is the admin, no independent party can stop an admin action. At block 26,656,303 no Safe had the hub enabled.

What users should do: approve only what each swap needs, revoke approvals you no longer need, and watch the registry's `ModuleSet` and `SwapSelectorSet` events.

Recommended fix (not applied at block 26,656,357): move the registry admin to a timelock (for example 48 hours) with the Safe as proposer, and give the guardian role to a separate multisig.

### R2 (trust). Pulls and swaps run through the two registered modules

Every swap, and every pull except the `executeWithPermit2` order transfer that the hub makes itself, runs through TokenModule and GenericSwapModule, the modules registered today. Their exact deployed source is in this repository since version 2.1.0, and `test/DeployedCode.t.sol` checks it against the chain. Because of R1, the admin can replace either module at once; compare `getModule` on the registry with the addresses in [`../DEPLOYMENT.md`](../DEPLOYMENT.md).

### R3 (design). Anything left in the hub can be taken by anyone

The hub accepts ETH at any time, and the token module's sweeps send the hub's whole balance of a token or of ETH to a recipient the caller chooses. Never send tokens or ETH to the hub directly; end your own recipes with sweeps of every token they touch.

### R4 (design). Never delegate an account to the hub. Confirmed by test

When the hub's code runs by `DELEGATECALL` inside another account, it treats that account as the actor and does not check who called. An account that delegates to the hub (an EIP-7702 delegation, or a proxy or fallback that delegates to it) can then be used by anyone.

### R5 (design). Safe mode bypasses a Safe's transaction guard

The hub acts on a Safe through module transactions, which a Safe 1.4.1 does not pass through its transaction guard. Spending limits or guards on such a Safe do not apply to hub recipes.

### R6 (info). Signature properties users should know

- Safe owner signatures cover (Safe, recipe hash, nonce) only: no expiry, mode or relayer. They stay valid until that nonce is used.
- `executeWithSig` nonces are sequential, with no cancel function. A signed order is cancelled only by using its nonce, or by its deadline.
- Execute and Permit2 signatures commit to the hash of the recipe, so wallets show an opaque hash.
- For a smart account (ERC-1271, including EIP-7702 accounts), any key the account accepts, such as a session key, can authorise recipes over all the account's approvals to the hub.

### R7 (design). A signed recipe can spend the signer's other approvals

In the relayed modes (`executeWithSig` in SELF mode, `executeWithPermit2`) the signer is the actor. The signed recipe can therefore pull any token the signer approved to the hub, not only the Permit2 amount. It needs the signer's signature over that exact recipe. Sign only recipes from a front end you trust.

### R8 (low). The refused-selector list is finite

The registry refuses 26 selectors as router functions. Other functions that move tokens on behalf of an owner are not refused by the code, for example ERC-4626 `withdraw` and `redeem` with an owner argument, a Safe's `execTransactionFromModule` and `execTransactionFromModuleReturnData`, `increaseApproval` and `approveAndCall`. None of these is allowed today. Rule for the admin: never allow a router function that takes an owner, `from` or payer argument, and never a token or a Safe as a router.

### R9 (info). Routers that trust the hub are open to every hub user

Any actor can call an allowed `(router, selector)` pair with any arguments. A router whose only access check is "the caller is the hub" accepts calls from every hub user. Such a router must hold no funds or approvals between transactions, and the hub must never be given extra rights on it.

### R10 (low). Treasury intake. Confirmed by test

- Anyone can call `Treasury.notifyFee`. Any unaccounted balance can be credited to any active partner.
- `notifyFee` computes `balance - accounted` and reverts once the Treasury's balance of a token falls below what it has accounted (a negative rebase, or tokens seized from it). While a fee is on, swaps that pay the fee in that token then revert, and `claimProtocol` cannot pay the full credit.

No effect today: the swap fee is 0 and no treasury is set in the registry.

### R11 (info). Fees and partner ids are the caller's choice

The swap fee is a share of the hub's output balance increase, and the partner id comes from the swap parameters. A caller can avoid the fee by having the router pay them directly, and can credit any active partner.

### R12 (info). Input binding offsets

`IDeFiHub.sol` says a binding offset must be at least 4, but `DataPiping` checks only the upper bound, so a binding can overwrite a step's action selector. No security effect: the step's author controls the data anyway.

### R13 (low, documentation). Comments describe the intended setup, not the deployed one

Comments in `ModuleRegistry.sol`, `DeFiHub.sol` and `Treasury.sol` say the admin is a timelock, that the Treasury owner should be a timelock or multisig, and that no generic path can reach a token with an allowance-spending selector. On chain, the admin and the owner are the Safe with no timelock, and the refused list is the 26 selectors of R8. Likewise, the comments of `IGenericSwapActions` (in `src/modules/common/GenericSwapModule.sol`) say `address(0)` is native ETH. That holds only for the reference contract in that file, which is not part of this deployment; the deployed swap module uses `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` and reverts on `address(0)`. The source cannot change without changing the deployed code, so the documentation of this repository states the facts instead.

## Flash loans

Flash loans are off today: no provider is allowed in the registry and no Uniswap V3 factory is set, so flash-loan steps revert.
