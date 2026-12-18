# Tests

```sh
forge test                          # every test in this repository (no RPC, no network)
FOUNDRY_PROFILE=ci forge test       # the same, without test/fork/ (there are no fork tests here)
forge test --match-contract DeployedCodeTest -vv
```

Last run (forge 1.7.1, `FOUNDRY_PROFILE=ci forge test`): **7 tests passed, 0 failed, 0 skipped, in 1 suite**.

The libraries must be checked out recursively first (`git submodule update --init --recursive`); see [`../README.md`](../README.md#4-installation).

## What is here

| File | What it is |
|---|---|
| `DeployedCode.t.sol` | Rebuilds DeFiHub, ModuleRegistry, Treasury, SafeWalletFactory, SafeModuleSetup, TokenModule and GenericSwapModule with their mainnet constructor arguments and checks them against the code deployed on 2026-12-16: the CREATE2 address (for the six created through the CREATE2 deployer) and the keccak256 of the runtime code (all seven). 7 tests. |
| `utils/Mocks.sol` | Helpers from DeFiHub's own test suite: mock ERC-20, ERC-721 and WETH tokens and mock flash-loan providers (Morpho, Aave, Balancer V2 and V3, Uniswap V3 and V4). No tests of their own. |
| `utils/TestModules.sol` | Helpers from DeFiHub's own test suite: `ProbeModule`, a test module built on `BaseModule` that reports its context, and `StrictSenderVault`. No tests of their own. |

## DeFiHub's own test suites: not included

DeFiHub's unit, security and fork test suites build the hub together with the sources of modules that are not part of this deployment (a reference token module, the guard and ERC-4626 modules and several protocol modules) and, for three fork tests, deployment scripts. Those sources are not in this repository, so these files cannot compile here and are left out. The two deployed modules and the swap module's reference implementation are in `src/`; the suites need more than that:

| File | What it tests | Why it is left out |
|---|---|---|
| `test/utils/HubTestBase.sol` | Shared setup of the suites (a helper, no tests) | Needs the reference token module and the guard module sources. |
| `test/unit/Core.t.sol` | Core hub behaviour | Uses `HubTestBase` and the guard module source. |
| `test/security/ActorCallSecurity.t.sol` | Calls made with the actor's authority | Uses `HubTestBase` and a protocol module source. |
| `test/security/AsmEquivalence.t.sol` | Equivalence of the deployed modules with their reference implementations | Uses `HubTestBase` and the reference token module source. |
| `test/security/FlashloanSecurity.t.sol` | Flash-loan callbacks and frames | Uses `HubTestBase`. |
| `test/security/LlamaLendSecurity.t.sol` | A protocol module's target checks | Uses `HubTestBase` and a protocol module source. |
| `test/security/SafeSecurity.t.sol` | Safe mode and Safe signatures | Uses `HubTestBase`. |
| `test/security/SwapFee.t.sol` | Swap fee and Treasury split | Uses `HubTestBase`. |
| `test/security/SwapSecurity.t.sol` | Swap module limits against hostile routers | Uses `HubTestBase` and the ERC-4626 module source. |
| `test/security/TargetAllowlistSecurity.t.sol` | Curated target allow lists | Uses `HubTestBase` and protocol module sources. |
| `test/fork/CurveFork.t.sol` | A protocol module against live pools (mainnet fork) | Uses `HubTestBase` and a protocol module source. |
| `test/fork/MainnetFork.t.sol` | Protocol modules against live protocols (mainnet fork) | Uses `HubTestBase` and protocol module sources. |
| `test/fork/Permit2Fork.t.sol` | Permit2 transfers against the live Permit2 (mainnet fork) | Uses `HubTestBase` and the reference token module source. |
| `test/fork/AsmMigrationFork.t.sol` | Deployment and module migration (mainnet fork) | Needs deployment scripts, which are not published. |
| `test/fork/DeployAsmHubFork.t.sol` | Deployment (mainnet fork) | Needs deployment scripts, which are not published. |
| `test/fork/DeployFork.t.sol` | Deployment (mainnet fork) | Needs deployment scripts, which are not published. |

[`../audits/README.md`](../audits/README.md) describes the internal checks that were run outside this repository.
