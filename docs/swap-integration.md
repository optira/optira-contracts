# Swapping through DeFiHub: integration guide

This guide shows how to build the calldata for `DeFiHub.execute` that swaps through the registered swap module, and how users give DeFiHub access to their tokens. It describes the contracts deployed on Ethereum mainnet on 2026-12-16 (addresses in [`../DEPLOYMENT.md`](../DEPLOYMENT.md)). Examples use TypeScript and [viem](https://viem.sh); the encoding is plain ABI, so ethers.js or Solidity produce identical bytes.

The hub, the registry, the Treasury and the two modules a swap uses are in this repository. The modules are registered in the ModuleRegistry: TokenModule is [`../src/modules/asm/TokenModuleAsm.sol`](../src/modules/asm/TokenModuleAsm.sol) and GenericSwapModule is [`../src/modules/asm/GenericSwapModuleAsm.sol`](../src/modules/asm/GenericSwapModuleAsm.sol). This guide describes their call format and behaviour as deployed.

---

## 1. How it fits together

```
user ──execute(recipe)──▶ DeFiHub ──delegatecall──▶ token module: pullERC20 ──▶ token.transferFrom(user, hub)
                                  │                                                (spends the user's allowance to the hub)
                                  ├─delegatecall──▶ swap module: swap ──▶ router (allowed pair only)
                                  │                    fee, if one is set ─▶ Treasury.notifyFee(token, partnerId)
                                  │                    net output ─▶ recipient (the user)
                                  └─delegatecall──▶ token module: sweepToken (returns unspent input)
```

Rules that drive the encoding:

| Rule | Consequence for integrators |
|---|---|
| Users approve **DeFiHub**, never the router or a module. | `approve(DEFI_HUB, amount)`, or a Permit2 signature naming DeFiHub as spender. |
| The hub pulls only from the recipe's actor. | No `from` parameter anywhere. The actor is the transaction sender, or the signer of a relayed order (section 3.3.1). |
| The router must deliver the output **to the DeFiHub address**. | When requesting aggregator calldata, set `recipient` / `receiver` = DeFiHub. The module then sends the net amount to the recipient. |
| `(router, bytes4(swapData))` must be allowed in the ModuleRegistry. | Check `isAllowedSwap(router, selector)` before submitting. |
| `minAmountOut` is checked **after** the protocol fee. | Compute it from the quote minus slippage minus the fee (section 4.3). |
| Swaps expire at `deadline`. | Use a short deadline (for example now + 60 to 120 s), tied to the quote's validity. |
| Native ETH is `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` in the modules. | `address(0)` is not ETH for these modules: as a swap token it reverts with `InvalidToken`. |

---

## 2. Addresses and module ids

Ethereum mainnet:

| Name | Value | Notes |
|---|---|---|
| `DEFI_HUB` | `0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452` | Entry point, the **only** spender users approve, and the router's output recipient. |
| `MODULE_REGISTRY` | `0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0` | Read `swapFeeConfig()`, `isAllowedSwap()` and `getModule()`. |
| `PERMIT2` | `0x000000000022D473030F116dDEE9F6B43aC78BA3` | Uniswap's canonical Permit2. |
| `TOKEN_MODULE_ID` | `keccak256("TokenModule")` | Pull, send, sweep, wrap and unwrap actions. Module `0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c`. |
| `SWAP_MODULE_ID` | `keccak256("GenericSwapModule")` | The `swap` action. Module `0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1`. |
| `NATIVE` | `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` | ETH in `SwapParams` and in `sweepToken` / `sendToken`. |

Module ids are `bytes32` keys chosen at registration; these two were registered by name, so the id is `keccak256` of the name. Steps name the id, never the module address, and users never approve a module. Confirm on chain that `ModuleRegistry.getModule(id)` returns the module address above.

---

## 3. Giving DeFiHub access to tokens

Choose one of the methods below. All of them give **DeFiHub** the right to pull tokens. Never approve a router or a module.

### 3.1 Standard ERC-20 approval (simplest; one extra transaction)

```ts
import { erc20Abi } from "viem";

const allowance = await publicClient.readContract({
  address: tokenIn, abi: erc20Abi, functionName: "allowance",
  args: [user, DEFI_HUB],
});

if (allowance < amountIn) {
  // USDT-style tokens revert when changing a non-zero allowance: reset to 0 first.
  if (allowance > 0n && isUsdtLike(tokenIn)) {
    await walletClient.writeContract({ address: tokenIn, abi: erc20Abi, functionName: "approve",
      args: [DEFI_HUB, 0n] });
  }
  await walletClient.writeContract({ address: tokenIn, abi: erc20Abi, functionName: "approve",
    args: [DEFI_HUB, amountIn] });
}
```

The recipe then starts with a `pullERC20` step (section 5).

> **Approve exact amounts.** DeFiHub only ever pulls *from the recipe's actor* (the transaction sender, a verified signer, or the Permit2 order owner), so another user's recipe cannot spend your allowance. But an allowance to DeFiHub also trusts the ModuleRegistry admin: the admin can register a new module at once, with no timelock today, and a module runs with the hub's full authority over every approval given to it. The registry refuses 26 token-moving selectors as router functions, not every possible one. An approval for the exact amount of each swap is the safest choice. Never give the hub `setApprovalForAll` on an NFT collection. See [`../SECURITY_MODEL.md`](../SECURITY_MODEL.md).

### 3.2 EIP-2612 permit (gasless approval, same transaction)

For tokens that support standard EIP-2612 `permit` (DAI-style permits are **not** supported):

```ts
const nonce = await publicClient.readContract({ address: tokenIn, abi: permitAbi, functionName: "nonces", args: [user] });
const signature = await walletClient.signTypedData({
  account: user,
  domain: { name: tokenName, version: tokenVersion, chainId, verifyingContract: tokenIn },
  types: {
    Permit: [
      { name: "owner", type: "address" }, { name: "spender", type: "address" },
      { name: "value", type: "uint256" }, { name: "nonce", type: "uint256" },
      { name: "deadline", type: "uint256" },
    ],
  },
  primaryType: "Permit",
  message: { owner: user, spender: DEFI_HUB, value: amountIn, nonce, deadline: permitDeadline },
});
const { r, s, v } = parseSignature(signature);
```

Put an `eip2612Permit(token, value, deadline, v, r, s)` step **before** `pullERC20`. The step calls `permit(actor, DEFI_HUB, ...)` and ignores a failure (for example a permit that was already used or front-run); the pull still works as long as the allowance exists.

### 3.3 Permit2 signature transfer (one-time Permit2 approval, then signatures only)

1. Once per token: `approve(PERMIT2, amount)`.
2. Per swap, sign a `PermitTransferFrom` whose **spender is DeFiHub** (a signature naming any other spender is rejected by Permit2 with `InvalidSigner`):

```ts
const permit = {
  permitted: { token: tokenIn, amount: amountIn },
  nonce: randomUint248(),          // Permit2 nonces are unordered; any unused value works
  deadline: permitDeadline,
};
const permit2Sig = await walletClient.signTypedData({
  account: user,
  domain: { name: "Permit2", chainId, verifyingContract: PERMIT2 },
  types: {
    TokenPermissions: [{ name: "token", type: "address" }, { name: "amount", type: "uint256" }],
    PermitTransferFrom: [
      { name: "permitted", type: "TokenPermissions" }, { name: "spender", type: "address" },
      { name: "nonce", type: "uint256" }, { name: "deadline", type: "uint256" },
    ],
  },
  primaryType: "PermitTransferFrom",
  message: { ...permit, spender: DEFI_HUB },
});
```

Use a `permit2Transfer(permit, signature)` step **instead of** `pullERC20`. It always transfers the full `permit.permitted.amount` from the actor to the hub. Permit2 steps work only in `SELF` mode at the hub's own address, not with Safes (`Permit2SelfModeOnly`).

### 3.3.1 Gas-free swaps (`executeWithPermit2`)

The user signs once and pays no gas. Any relayer submits `hub.executeWithPermit2(order, recipe)`:

```solidity
struct Permit2Order {
    PermitTransferFrom permit; // token and amount pulled into the hub, Permit2 nonce, deadline
    address owner;             // signer; becomes the SELF actor (address(0) recipients resolve to the owner)
    address executor;          // only this address may submit; address(0) = any relayer
    bytes signature;           // Permit2 PermitWitnessTransferFrom signature, spender = DeFiHub
}
```

**The witness is never supplied by the caller.** The hub computes it from the recipe it is about to run:

```
witness = keccak256(abi.encode(
    keccak256("DeFiHubExecution(address hub,address executor,bytes32 recipeHash)"),
    hub, executor, keccak256(abi.encode(recipe))
))
witnessTypeString = hub.PERMIT2_WITNESS_TYPE_STRING()
```

So a copied signature cannot be reused with any other recipe, owner, executor, token, amount or hub. Read `hub.permit2Witness(executor, recipe)` to get the exact value to sign:

```ts
const witness = await hub.read.permit2Witness([executor, recipe]);
const signature = await wallet.signTypedData({
  domain: { name: "Permit2", chainId, verifyingContract: PERMIT2 },
  types: {
    PermitWitnessTransferFrom: [
      { name: "permitted", type: "TokenPermissions" }, { name: "spender", type: "address" },
      { name: "nonce", type: "uint256" }, { name: "deadline", type: "uint256" },
      { name: "witness", type: "DeFiHubExecution" },
    ],
    DeFiHubExecution: [
      { name: "hub", type: "address" }, { name: "executor", type: "address" }, { name: "recipeHash", type: "bytes32" },
    ],
    TokenPermissions: [{ name: "token", type: "address" }, { name: "amount", type: "uint256" }],
  },
  primaryType: "PermitWitnessTransferFrom",
  message: {
    permitted: { token: USDC, amount }, spender: DEFI_HUB, nonce, deadline,
    witness: { hub: DEFI_HUB, executor, recipeHash: keccak256(encodeAbiParameters([recipeAbi], [recipe])) },
  },
});
```

The recipe must **not** contain a pull step for the signed token, because the hub has already pulled it. Swap with `recipient: 0x000…000` so the output goes to the owner. Set `amountIn` to the exact amount and keep `patchOffset` as usual. Any fee for the relayer must be an explicit step in the signed recipe, for example a `sendToken` step to the relayer.

> **The signature authorises the whole recipe.** The owner is the recipe's actor, so the signed recipe can also pull other tokens the owner approved to the hub, not only the Permit2 amount. Wallets show the recipe only as a hash. Ask users to sign only on a front end they trust.

### 3.4 Native ETH input

No approval is needed. Send ETH as `msg.value` on `execute`, set `tokenIn = NATIVE` (`0xEeee…EEeE`), and skip the pull step.

---

## 4. Building the swap step

### 4.1 ABIs

```ts
import { parseAbi, encodeFunctionData, keccak256, toHex, zeroAddress, maxUint256 } from "viem";

export const hubAbi = parseAbi([
  "struct SafeCreateData { address[] owners; uint256 threshold; uint256 saltNonce; address fallbackHandler; }",
  "struct SafeParams { address safeAddress; SafeCreateData createData; bytes signatures; }",
  "struct InputBinding { uint8 source; uint8 index; address token; uint32 offset; }",
  "struct Step { bytes32 moduleId; bytes data; InputBinding[] inputs; uint8 outputRegister; bool executeAsSafeDelegate; }",
  "struct Recipe { Step[] steps; }",
  "function execute(uint8 mode, SafeParams safeParams, Recipe recipe) payable returns (address actor)",
]);

export const tokenActionsAbi = parseAbi([
  "struct TokenPermissions { address token; uint256 amount; }",
  "struct PermitTransferFrom { TokenPermissions permitted; uint256 nonce; uint256 deadline; }",
  "function pullERC20(address token, uint256 amount)",
  "function permit2Transfer(PermitTransferFrom permit, bytes signature)",
  "function eip2612Permit(address token, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s)",
  "function wrapETH(uint256 amount)",
  "function unwrapETH(uint256 amount)",
  "function sweepToken(address token, address recipient)",
  "function sweepETH(address recipient)",
  "function sendToken(address token, uint256 amount, address recipient)",
]);

export const swapActionsAbi = parseAbi([
  "struct SwapParams { address router; address tokenIn; address tokenOut; uint256 amountIn; uint256 maxAmountIn; uint256 minAmountOut; uint256 deadline; uint256 partnerId; address recipient; uint256 patchOffset; bytes swapData; }",
  "function swap(SwapParams params)",
]);

export const registryAbi = parseAbi([
  "function swapFeeConfig() view returns (uint16 feeBps, address treasury)",
  "function isAllowedSwap(address router, bytes4 selector) view returns (bool)",
  "function getModule(bytes32 moduleId) view returns (address)",
]);

export const TOKEN_MODULE_ID = keccak256(toHex("TokenModule"));
export const SWAP_MODULE_ID = keccak256(toHex("GenericSwapModule"));
export const NO_OUTPUT = 255;
export const ACTOR = zeroAddress;                                      // recipient sentinel: the user
export const THIS = "0x0000000000000000000000000000000000000001";     // recipient sentinel: keep in the hub
export const NATIVE = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";   // ETH in SwapParams, sweepToken, sendToken
export const NO_PATCH = maxUint256;
```

> Step `data` is `encodeFunctionData(...)` of an **action** ABI: a 4-byte action selector followed by the ABI-encoded arguments. It is identical to Solidity's `abi.encodeCall(ITokenActions.pullERC20, (token, amount))`. The action interfaces are never deployed; they only describe the encoding. `ITokenActions` is in [`../src/interfaces/IModuleActions.sol`](../src/interfaces/IModuleActions.sol); the swap action, `IGenericSwapActions`, is in [`../src/modules/common/GenericSwapModule.sol`](../src/modules/common/GenericSwapModule.sol) (section 6).

### 4.2 `SwapParams` fields

| Field | What to put |
|---|---|
| `router` | Router contract the calldata targets. The pair `(router, bytes4(swapData))` must be allowed in the registry. |
| `tokenIn` / `tokenOut` | ERC-20 addresses, or `NATIVE` for ETH. They must differ. `address(0)` reverts with `InvalidToken(address(0))`. |
| `amountIn` | Exact input amount, or `maxUint256` to use the hub's whole `tokenIn` balance (use this after a pull, combined with `patchOffset`). The module approves the router for exactly this amount and resets the approval to 0 after the call. |
| `maxAmountIn` | Upper bound on `amountIn` and on what the router actually spends. Usually the pulled amount. |
| `minAmountOut` | Minimum **net** output (after the protocol fee), checked on what the hub received. |
| `deadline` | Unix seconds. The step reverts with `SwapExpired` once `block.timestamp > deadline`. |
| `partnerId` | Referral partner id in the Treasury; `0` = none. An unknown or inactive id does not revert (the fee goes to the protocol). |
| `recipient` | `ACTOR` (`0x0`) sends the net output to the user. `THIS` (`0x…01`) keeps it in the hub for later steps. Any other address is paid directly. |
| `patchOffset` | Byte offset inside `swapData` where the module writes the final `amountIn`, or `NO_PATCH`. See 4.4. |
| `swapData` | Router calldata. **Its recipient must be `DEFI_HUB`.** |

The swap step's output (for `outputRegister`) is the net amount delivered.

### 4.3 Computing `minAmountOut`

```ts
const [feeBps, treasury] = await publicClient.readContract({
  address: MODULE_REGISTRY, abi: registryAbi, functionName: "swapFeeConfig",
});
const effectiveFeeBps = treasury === zeroAddress ? 0n : BigInt(feeBps);   // 0 today

const quotedOut = quote.amountOut;                               // gross router output
const slippageBps = 50n;                                         // 0.50 %
const minRouterOut = (quotedOut * (10_000n - slippageBps)) / 10_000n;
const minAmountOut = minRouterOut - (minRouterOut * effectiveFeeBps) / 10_000n; // what the user receives at worst
const expectedNet  = quotedOut - (quotedOut * effectiveFeeBps) / 10_000n;       // show this in the UI
```

Also pass `minRouterOut` (or the aggregator's own slippage setting) to the router, so the router reverts early on bad fills.

The minimum is checked on what the hub received, before the last transfer to the recipient. For an output token that charges a fee on transfer, the recipient receives less than that.

### 4.4 `patchOffset`: when and how

Use `NO_PATCH` when you pass an exact `amountIn` that already appears inside `swapData`. That covers most swaps.

Use patching when the real input amount is only known on chain. Examples are `amountIn = maxUint256` (spend the hub's balance after a pull or an earlier step) and fee-on-transfer input tokens. The module overwrites the 32-byte word at `swapData[patchOffset : patchOffset + 32]` with the resolved amount. The offset **includes** the 4-byte function selector and must be `>= 4`.

Find the offset by encoding with a unique sentinel:

```ts
const SENTINEL = 0xdeadbeefcafebabe0123456789abcdefn;
const probe = buildRouterCalldata({ ...routeArgs, amountIn: SENTINEL }); // same encoder you use for real
const word = SENTINEL.toString(16).padStart(64, "0");
const hex = probe.slice(2);
let patchOffset = NO_PATCH;
for (let off = 4; off + 32 <= hex.length / 2; off += 32) {
  if (hex.slice(off * 2, off * 2 + 64) === word) { patchOffset = BigInt(off); break; }
}
if (patchOffset === NO_PATCH) throw new Error("amountIn word not found: router cannot be patched");
```

Example: Uniswap `SwapRouter02.exactInput((path, recipient, amountIn, amountOutMinimum))` gives `patchOffset = 100`.

---

## 5. Full example: ERC-20 → ERC-20 swap (SELF mode)

```ts
const step = (moduleId: `0x${string}`, data: `0x${string}`) => ({
  moduleId, data, inputs: [], outputRegister: NO_OUTPUT, executeAsSafeDelegate: false,
});

// 1) Router calldata: recipient MUST be DEFI_HUB.
const swapData = quote.tx.data;                    // e.g. from a router or aggregator API called with receiver = DEFI_HUB
const router = quote.tx.to;

const ok = await publicClient.readContract({
  address: MODULE_REGISTRY, abi: registryAbi, functionName: "isAllowedSwap",
  args: [router, swapData.slice(0, 10) as `0x${string}`],
});
if (!ok) throw new Error("router/selector not allowed");

const now = BigInt(Math.floor(Date.now() / 1000));
const swapParams = {
  router,
  tokenIn,
  tokenOut,
  amountIn,                         // exact amount (also encoded inside swapData)
  maxAmountIn: amountIn,
  minAmountOut,                     // net of fee (section 4.3)
  deadline: now + 120n,
  partnerId: 0n,                    // or your partner id
  recipient: ACTOR,                 // net output goes straight to the user
  patchOffset: NO_PATCH,
  swapData,
};

// 2) Recipe: pull -> swap -> return any unspent input.
const steps = [
  step(TOKEN_MODULE_ID, encodeFunctionData({ abi: tokenActionsAbi, functionName: "pullERC20", args: [tokenIn, amountIn] })),
  step(SWAP_MODULE_ID,  encodeFunctionData({ abi: swapActionsAbi,  functionName: "swap",      args: [swapParams] })),
  step(TOKEN_MODULE_ID, encodeFunctionData({ abi: tokenActionsAbi, functionName: "sweepToken", args: [tokenIn, ACTOR] })),
];

// 3) SELF mode: SafeParams is all-zero.
const noSafe = {
  safeAddress: zeroAddress,
  createData: { owners: [], threshold: 0n, saltNonce: 0n, fallbackHandler: zeroAddress },
  signatures: "0x" as const,
};

const calldata = encodeFunctionData({
  abi: hubAbi, functionName: "execute",
  args: [0 /* ExecutionMode.SELF */, noSafe, { steps }],
});

// 4) Simulate first: revert reasons are precise (see section 7).
await publicClient.call({ account: user, to: DEFI_HUB, data: calldata });
const hash = await walletClient.sendTransaction({ account: user, to: DEFI_HUB, data: calldata });
```

### Variants

**Permit2 instead of an allowance.** Replace step 1 with:

```ts
step(TOKEN_MODULE_ID, encodeFunctionData({ abi: tokenActionsAbi, functionName: "permit2Transfer",
  args: [permit, permit2Sig] })),
```

**EIP-2612 permit.** Put this step in front of `pullERC20`:

```ts
step(TOKEN_MODULE_ID, encodeFunctionData({ abi: tokenActionsAbi, functionName: "eip2612Permit",
  args: [tokenIn, amountIn, permitDeadline, Number(v), r, s] })),
```

**Native ETH in.** No pull step. Use `tokenIn: NATIVE`, send `value: amountIn` with the transaction, and return unspent ETH with `sweepETH(ACTOR)` instead of `sweepToken`.

**Native ETH out.** Either use `tokenOut: NATIVE` (the router must send ETH to `DEFI_HUB`; a fee would be charged in ETH), or swap to WETH with `recipient: THIS`, then add `unwrapETH(maxUint256)` and `sweepETH(ACTOR)` steps.

**Spend the whole pulled balance (patched amount).** Use `amountIn: maxUint256`, `maxAmountIn: pulledAmount`, and `patchOffset` from section 4.4.

**Keep output for further steps.** Use `recipient: THIS`, set `outputRegister: 0` on the swap step (its output is the net amount), and bind register 0 into a later step (an `InputBinding` with `source = 0 /* REGISTER */`). End the recipe with sweeps of every token the recipe can leave in the hub: anything left there can be taken by anyone.

---

## 6. Solidity equivalent (scripts, tests, smart-wallet integrations)

The swap action is declared as `IGenericSwapActions` in [`../src/modules/common/GenericSwapModule.sol`](../src/modules/common/GenericSwapModule.sol); import it from there. Its comments say `address(0)` is native ETH: that holds only for the reference `GenericSwapModule` contract in the same file, which is not part of this deployment. With the deployed swap module, ETH is `NATIVE` and `address(0)` reverts. The interface is:

```solidity
interface IGenericSwapActions {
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

    function swap(SwapParams calldata params) external;
}
```

```solidity
import {HubTypes, IDeFiHub} from "src/interfaces/IDeFiHub.sol";
import {ITokenActions} from "src/interfaces/IModuleActions.sol";
import {IGenericSwapActions} from "src/modules/common/GenericSwapModule.sol";

IGenericSwapActions.SwapParams memory p = IGenericSwapActions.SwapParams({
    router: router, tokenIn: tokenIn, tokenOut: tokenOut,
    amountIn: amountIn, maxAmountIn: amountIn, minAmountOut: minOut,
    deadline: block.timestamp + 120, partnerId: 0, recipient: address(0),
    patchOffset: type(uint256).max, swapData: swapData
});

bytes32 TOKEN_ID = keccak256("TokenModule");
bytes32 SWAP_ID = keccak256("GenericSwapModule");

HubTypes.Step[] memory s = new HubTypes.Step[](3);
s[0] = HubTypes.Step(TOKEN_ID, abi.encodeCall(ITokenActions.pullERC20, (tokenIn, amountIn)),
                     new HubTypes.InputBinding[](0), HubTypes.NO_OUTPUT, false);
s[1] = HubTypes.Step(SWAP_ID, abi.encodeCall(IGenericSwapActions.swap, (p)),
                     new HubTypes.InputBinding[](0), HubTypes.NO_OUTPUT, false);
s[2] = HubTypes.Step(TOKEN_ID, abi.encodeCall(ITokenActions.sweepToken, (tokenIn, address(0))),
                     new HubTypes.InputBinding[](0), HubTypes.NO_OUTPUT, false);

IERC20(tokenIn).approve(address(hub), amountIn);
HubTypes.SafeParams memory none;
hub.execute(HubTypes.ExecutionMode.SELF, none, HubTypes.Recipe(s));
```

---

## 7. Troubleshooting (revert → cause)

| Revert | Cause / fix |
|---|---|
| The token's allowance error (for example `ERC20InsufficientAllowance(DEFI_HUB, …)`) | The user approved the wrong spender (a router or a module) or too little. Approve **DeFiHub**. |
| `PullFailed(token)` | The token's `transferFrom` returned `false`, or the token has no code. |
| `RouterNotAllowed(router, selector)` | `(router, selector)` is not allowed, `swapData` is shorter than 4 bytes, or the registry is paused. |
| `ForbiddenTarget(router)` | The router is protected infrastructure (hub, registry, Permit2, Treasury, factory) or a registered module. |
| `InvalidToken(0x0)` | `tokenIn` or `tokenOut` is `address(0)`. Use `NATIVE` for ETH. |
| `InvalidCalldata()` | The step data is not a valid ABI encoding of the action's arguments. |
| `SwapExpired(deadline, now)` | The quote is stale. Re-quote and rebuild. |
| `SameToken()` | `tokenIn == tokenOut`. |
| `OverSpent(spent, maxAmountIn)` | The resolved `amountIn` or the router's actual spend exceeds `maxAmountIn`. |
| `PatchOutOfBounds(offset)` | `patchOffset < 4` or the word runs past the end of `swapData`. |
| `InsufficientOutput(net, minAmountOut)` | The net output after the fee is below the minimum. The router may have sent the output somewhere other than `DEFI_HUB`, or the price moved. |
| `SwapFailed()` | The router reverted without data. Check the calldata, approvals inside the route, and liquidity. |
| `EthTransferFailed()` | The recipient of a `NATIVE` output did not accept ETH. |
| `UnknownAction(selector)` | The step data's first 4 bytes are not an action of the module named by the step's id. |
| `InvalidSigner()` (Permit2) | The Permit2 spender is not DeFiHub, the signer is not the actor, or the witness does not match. |
| `InvalidNonce()` (Permit2) | The Permit2 nonce was already used. Pick a new random nonce. |
| `Permit2SelfModeOnly()` | A Permit2 step was used in Safe mode. Safes transfer directly; use `pullERC20`. |
| `UnauthorizedExecutor(executor, caller)` | A Permit2 order names an `executor` and someone else submitted it. |
| `Expired()`, `InvalidNonce()`, `InvalidSignature()` (hub) | `executeWithSig`: the deadline passed, the nonce is not the signer's next nonce, or the signature does not match. |
| `Paused()` | Execution is paused by the guardian. |
| `UnknownModule(id)` | Wrong module id, or the module was revoked. |

---

## 8. Checklist before shipping

- [ ] Users approve `DEFI_HUB` (or Permit2 with spender = `DEFI_HUB`), never a router or a module, and for the amount of the swap.
- [ ] Router calldata sends the output to `DEFI_HUB`.
- [ ] `isAllowedSwap(router, selector)` returns true.
- [ ] ETH is `NATIVE` (`0xEeee…EEeE`) in `SwapParams`, never `address(0)`.
- [ ] `minAmountOut` accounts for slippage **and** `swapFeeConfig().feeBps`.
- [ ] `deadline` is short and matches the quote's validity.
- [ ] The recipe ends with a sweep of `tokenIn` (and of ETH, if used), so partial fills are refunded and nothing stays in the hub.
- [ ] `partnerId` is set if the integration earns referral fees.
- [ ] The transaction is simulated with `eth_call` before it is sent.
