# Security model

This document states what DeFiHub assumes, who can change what, how a user is protected, and the known limitations. Each statement refers to the code in [`src/`](src/) or to on-chain state read at block 26,656,357 (2026-12-18). No external audit has been performed (see [`audits/README.md`](audits/README.md)).

## Trust assumptions

A user who sends or signs a DeFiHub recipe trusts:

1. **The recipe.** Whoever builds the recipe (normally a front end, from Optira's off-chain routing engine) chooses the steps, the router call, the minimum output and the recipients. The contracts enforce the checks described below, but they cannot judge whether a route is a good one. Check the minimum output and the recipients before you sign or send.
2. **The ModuleRegistry admin.** The admin decides which module code the hub runs and which router functions a swap may call, with no delay. A module runs with the hub's full authority. Today the admin is Optira's Safe `0xF929…9d10` (2 of 4 signers), with no timelock. See "Roles and powers".
3. **The registered modules.** Every swap, and every pull except the `executeWithPermit2` order transfer that the hub makes itself, runs through TokenModule and GenericSwapModule, the two modules registered in the registry. Their source is in this repository (`src/modules/asm/`) and matches the code on chain, but the admin can replace either one at once (2).
4. **The allowed swap targets.** A swap step can call only the `(router, selector)` pairs the admin allowed. The router decides the trade; GenericSwapModule bounds the result by the spend limit and the minimum output.
5. **Outside contracts**: Uniswap's Permit2 (for Permit2 orders), the Safe contracts (for Safe mode), and the tokens themselves.

## Roles and powers

State read at block 26,656,357.

| Role | Holder | Powers | Worst case |
|---|---|---|---|
| ModuleRegistry `admin` | Safe `0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10` (Safe 1.4.1, 2 of 4 signers). No pending admin. No timelock. | `setModule`, `setSwapSelector`, `setAllowedTargets`, `setFlashloanProvider`, `setSwapFee` (at most 1%), `setUniV3Factory`, `protectAddress`, `unpause`, `setGuardian`, `transferAdmin` | Registers a module that, in the same block, moves every token any user approved to the hub (up to each user's balance and allowance), and takes full control of every Safe that has the hub enabled as a module: moves its assets, adds owners, changes the threshold. |
| ModuleRegistry `guardian` | The same Safe | `pause`, `revokeModule`, `revokeRouterSelector`, `revokeFlashloanProvider`, `revokeTarget` | Stops all recipes until the admin unpauses. Cannot add anything and cannot unpause. Because it is the same Safe as the admin, there is no independent party that can stop an admin action. |
| Treasury `owner` | The same Safe (two-step ownership; `renounceOwnership` is disabled). No pending owner. | `setPartner` (shares up to 100% of each fee), `claimProtocol` | No access to user funds. Unused today: the registry's swap fee is 0 and no treasury is set. |
| DeFiHub | No owner | None | Not upgradeable. It runs whatever module the registry holds for an id when a recipe runs. |
| SafeWalletFactory, SafeModuleSetup | No owner | None | Not applicable. |
| TokenModule, GenericSwapModule | No owner, no storage | None | They run only by `DELEGATECALL` through the hub (in the hub, or inside a Safe or wallet the hub acts as); a direct call reverts. The admin can replace them in the registry. |
| Anyone | | Call `execute` and the other entry points; call `Treasury.notifyFee` | In SELF mode a caller can spend only their own tokens. A recipe built against fake pools or routers can harm only its own actor. |

Upgrades: no contract in this repository is upgradeable and there are no proxies. The registry admin can replace the module behind a module id, which changes what the hub runs.

## User protections

- **Pulls only from the actor.** Modules built on `BaseModule` pull tokens only from the account the recipe acts for: in SELF mode `transferFrom(actor, hub, amount)`, in SAFE mode a transfer by the Safe itself. No module takes a `from` address from recipe data, so one user's approval cannot be spent by another user's recipe (`src/modules/BaseModule.sol`, and TokenModule's pull actions in `src/modules/asm/TokenModuleAsm.sol`).
- **Who the actor is.** The actor is the sender (`execute`), the signer of an EIP-712 order over the exact recipe with a nonce and a deadline (`executeWithSig`), the owner of a Permit2 order whose witness binds the hub, the executor and the exact recipe (`executeWithPermit2`), or a Safe that has the hub enabled and whose owners authorised the call (`src/core/DeFiHub.sol`). Forged, replayed and other-hub signatures fail.
- **Reentrancy lock.** Every entry point takes a transient lock for the whole recipe. Flash-loan callbacks are accepted only for a frame the hub itself pushed, and the Safe bridge only for the one call the hub committed to.
- **Registry limits.** The registry refuses 26 token-moving selectors as router functions, refuses protected addresses and registered modules as routers, and caps the swap fee at 1% (`src/core/ModuleRegistry.sol`).
- **Swap checks.** GenericSwapModule checks the deadline before the swap, calls only an allowed `(router, selector)` pair on a router that is not protected infrastructure or a module, approves the router for exactly the input amount and resets that approval after the call, bounds what the router spends by `maxAmountIn` (measured as a balance change), and checks the minimum output on the net amount after the fee; otherwise it reverts (`src/modules/asm/GenericSwapModuleAsm.sol`; call format in [`docs/swap-integration.md`](docs/swap-integration.md)).
- **No balances between transactions.** The hub holds nothing after a recipe that ends with sweeps of every token it touched.
- **Pause.** The guardian can stop all recipes at once.

## Token assumptions

- Swap amounts are measured as balance changes of the hub, so tokens that round (for example stETH) are handled by the minimum output. For an input token that charges a fee on transfer, swap the hub's whole balance instead of a fixed amount (see [`docs/swap-integration.md`](docs/swap-integration.md)).
- An output token that charges a fee on transfer delivers less than the minimum to the recipient: the minimum is checked on what the hub received, before the last transfer.
- A token that blocks transfers to an address can make a pull, a swap or a sweep revert; the recipe then reverts as a whole.
- The hub accepts ETH at any time (`receive`). It accepts safe transfers of ERC-721 tokens only during a recipe (`onERC721Received`), and it cannot receive ERC-1155 tokens.

## Known limitations

From Optira's internal review of this source ([`audits/defihub-review.md`](audits/defihub-review.md)) and the on-chain state.

| # | Limitation | Source |
|---|---|---|
| L1 | **Admin keys, no delay.** Any 2 of the 4 Safe signers can register a module at once. That module can use every approval given to the hub and take over every Safe with the hub enabled. Nothing in the code enforces a timelock. At block 26,656,303 no Safe had the hub enabled. | `ModuleRegistry.sol` (`setModule`), `DeFiHub.sol` (modules run by `DELEGATECALL`); on-chain state |
| L2 | **The registered modules can be replaced.** TokenModule and GenericSwapModule run with the hub's authority. This repository holds the code registered on 2026-12-16; if the admin registers other code under the same id, this source no longer describes what the hub runs. Compare `getModule` on the registry with the addresses in [`DEPLOYMENT.md`](DEPLOYMENT.md). | `ModuleRegistry.sol` (`setModule`) |
| L3 | **Leftovers in the hub can be taken by anyone.** TokenModule's `sweepToken` and `sweepETH` send the hub's whole balance of a token, or of ETH, to the recipient the caller chooses, and anyone can call them. Never send tokens or ETH to the hub directly; end your own recipes with sweeps. | `DeFiHub.sol` (`receive`); `TokenModuleAsm.sol` |
| L4 | **Never delegate an account to the hub.** When the hub's code runs by `DELEGATECALL` inside another account, it treats that account as the actor and does not check `msg.sender`. An account that delegates to the hub (EIP-7702, or a proxy or fallback that delegates to it) can then be used by anyone. | `DeFiHub.sol` (`_resolveAndVerifyActor`) |
| L5 | **Safe guards do not apply.** The hub acts on a Safe through module transactions, which a Safe 1.4.1 does not pass through its transaction guard. Spending limits or guards set on such a Safe do not limit hub recipes. | `BaseModule.sol`, `DeFiHub.sol` |
| L6 | **Signature properties.** Safe owner signatures cover (Safe, recipe hash, nonce) only: no expiry, mode or relayer. `executeWithSig` nonces are sequential and there is no cancel function: a signed order is cancelled only by using its nonce, or by its deadline. Wallets show the recipe as an opaque hash. For a smart account (ERC-1271, including EIP-7702 accounts), any key that the account's `isValidSignature` accepts, such as a session key, can authorise recipes. | `DeFiHub.sol` |
| L7 | **A signed recipe can spend other approvals.** In `executeWithSig` (SELF mode) and `executeWithPermit2` the signer is the actor, so the signed recipe can also pull other tokens the signer approved to the hub, not only the Permit2 amount. Sign only recipes from a front end you trust. | `DeFiHub.sol`, `BaseModule.sol` |
| L8 | **The refused-selector list is finite.** The registry refuses 26 selectors. Other functions that move tokens for an owner, for example ERC-4626 `withdraw` and `redeem` with an owner argument, or a Safe's `execTransactionFromModule`, are not refused by the code. Optira's rule for the admin: never allow a router function that takes an owner, `from` or payer argument, and never a token or a Safe as a router. | `ModuleRegistry.sol` (`isForbiddenSwapSelector`) |
| L9 | **Routers that trust the hub are open to every hub user.** Any actor can call an allowed `(router, selector)` pair with any arguments. A router whose only access check is "the caller is the hub" accepts calls from every hub user, so such a router must hold no funds or approvals between transactions, and the hub must never be given extra rights on it. | `ModuleRegistry.sol`; `GenericSwapModuleAsm.sol` |
| L10 | **Fees and partner ids are the caller's choice.** The fee is a share of the hub's output balance increase, and the partner id comes from the swap parameters. A caller can avoid the fee by having the router pay them directly, and can credit any active partner. No effect while the fee is 0. | `Treasury.sol`; `GenericSwapModuleAsm.sol` |
| L11 | **Treasury intake.** Anyone can call `notifyFee`, which credits any unaccounted balance, to any active partner named. If the Treasury's balance of a token falls below what it has accounted (a negative rebase, or tokens seized from it), `notifyFee` reverts for that token, so swaps paying a fee in it revert while a fee is on, and `claimProtocol` cannot pay the full credit. No effect today. | `Treasury.sol` (`notifyFee`); `GenericSwapModuleAsm.sol` (`_payFee`) |
| L12 | **Input binding offsets.** A comment in `IDeFiHub.sol` says a binding offset must be at least 4, but `DataPiping` checks only the upper bound, so a binding can overwrite a step's action selector. No security effect: the recipe's author controls the step data anyway. | `DataPiping.sol` |
| L13 | **Comments describe the intended setup, not the deployed one.** Comments in the source say the registry admin is a timelock, that the Treasury owner should be a timelock or multisig, and that no generic path can reach a token with an allowance-spending selector. On chain the admin and the owner are the Safe with no timelock, and the refused list is the 26 selectors above (L8). Likewise, the comments of `IGenericSwapActions` say `address(0)` is native ETH: that holds only for the reference `GenericSwapModule` in the same file, which is not part of this deployment; the deployed swap module uses `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` and reverts on `address(0)`. The source cannot change without changing the deployed code; this document states the facts. | `ModuleRegistry.sol`, `DeFiHub.sol`, `Treasury.sol`, `modules/common/GenericSwapModule.sol` |
| L14 | **Pause.** The guardian or the admin can pause at any time; every recipe then reverts. | `ModuleRegistry.sol` |

## Out of scope

- Optira's executor and its strategies (not in this repository).
- Code that is not part of this deployment: the reference `GenericSwapModule` contract in `src/modules/common/GenericSwapModule.sol`, the interfaces of modules that are not part of it, and the test helpers.
- Optira's off-chain routing engine, the website and the APIs.
- The Safe contracts, Permit2 and the tokens themselves.
- Front-running and MEV in general, beyond what the minimum output bounds.
- The key management of the Safe's signers.
