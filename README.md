# Optira smart contracts: DeFiHub

The Solidity source of **DeFiHub**, the on-chain execution hub of Optira, a DEX aggregator on Ethereum mainnet. DeFiHub was written by the Optira team and is deployed and administered by Optira. This repository holds the exact source of the seven DeFiHub contracts deployed on Ethereum mainnet on 2026-12-16, the hub and the two modules it runs included: a build of this repository gives the code on chain byte for byte, compiler metadata included.

## Repository structure

| Item | Where |
|---|---|
| Source code | [`src/`](src/) |
| Tests | [`test/`](test/) (see [`test/README.md`](test/README.md)) |
| Swap integration guide | [`docs/swap-integration.md`](docs/swap-integration.md) |
| Architecture | [`ARCHITECTURE.md`](ARCHITECTURE.md) |
| Security model | [`SECURITY_MODEL.md`](SECURITY_MODEL.md) |
| Deployment record | [`DEPLOYMENT.md`](DEPLOYMENT.md) |
| Version | [`VERSION`](VERSION), [`CHANGELOG.md`](CHANGELOG.md) |
| Audits | [`audits/`](audits/) (no external audit yet; internal review summary) |
| Security policy | [`SECURITY.md`](SECURITY.md) |
| License | [`LICENSE`](LICENSE) |
| Libraries | [`lib/`](lib/) (git submodules) |

## 1. Overview

DeFiHub runs **recipes**. A recipe is an ordered list of steps that run in one transaction: all of them succeed, or the whole transaction reverts. Each step names a module by its id, and the hub runs that module's code with `DELEGATECALL`. The **ModuleRegistry** says which module serves each id, which router functions a swap step may call, and whether execution is paused.

A typical swap recipe has three steps: pull the input token from the user to the hub, swap it through an allowed router, and send any unused input back to the user. Users approve **the hub itself** (or sign a Permit2 transfer to it). The hub only ever pulls tokens from the account the recipe acts for: the sender of the transaction, the signer of an order that commits to that exact recipe, or a Safe whose owners authorised it. It is designed to hold no balances between transactions.

What is in this repository:

- the seven contracts deployed on 2026-12-16: DeFiHub, ModuleRegistry, Treasury, SafeWalletFactory, SafeModuleSetup, and the two modules registered in the ModuleRegistry, TokenModule and GenericSwapModule;
- the libraries and interfaces they are built from;
- `BaseModule`, the abstract base contract of DeFiHub modules, and the interfaces that describe the modules' actions;
- a test that rebuilds the seven contracts and checks them against the code on chain.

What is not in this repository: Optira's executor and its strategies (the swap target the swap module calls for Optira's routes), Optira's off-chain routing engine, and DeFiHub modules that are not part of this deployment. These are separate contracts and software. The registered modules run with the hub's full authority (see section 7).

## 2. Architecture

```mermaid
flowchart LR
    U[User, or a relayer with a user signature] -->|execute / executeWithSig / executeWithPermit2| H[DeFiHub]
    R[ModuleRegistry] -.->|pause flag, module for each id,<br/>allowed router functions| H
    H -->|DELEGATECALL, one per step| M[Registered module code<br/>runs inside the hub]
    M -->|transferFrom user to hub| T[Token]
    M -->|allowed router call| X[Swap target]
    M -.->|swap fee, when one is set| TR[Treasury]
    H -->|CREATE_AND_EXECUTE_SAFE mode| F[SafeWalletFactory]
    F -->|new Safe with the hub as a module| S[Safe]
    S -.->|DELEGATECALL during setup| MS[SafeModuleSetup]
```

- **DeFiHub** (`src/core/DeFiHub.sol`) is the entry point and the contract users approve. It checks who the recipe acts for (the "actor"), runs the steps, and holds a reentrancy lock for the whole transaction. All per-transaction state lives in transient storage (EIP-1153). It has no owner and cannot be upgraded.
- **ModuleRegistry** (`src/core/ModuleRegistry.sol`) holds the configuration: modules by id, allowed `(router, selector)` pairs, flash-loan providers, curated protocol targets, protected addresses, the pause flag and the swap fee. It refuses 26 token-moving selectors as router functions. Its admin and guardian are described in section 3.
- **Treasury** (`src/core/Treasury.sol`) receives swap fees and splits them between the protocol and referral partners. The swap fee is 0 today and no treasury is set in the registry, so it receives nothing.
- **SafeWalletFactory** (`src/wallet/SafeWalletFactory.sol`) creates Safe 1.4.1 wallets with DeFiHub enabled as a Safe module; **SafeModuleSetup** (`src/wallet/SafeModuleSetup.sol`) enables the module during the Safe's setup.
- **Modules** are stateless contracts built on `BaseModule` (`src/modules/BaseModule.sol`). They run by `DELEGATECALL` inside the hub, so their calls come from the hub's address. Two are registered: **TokenModule** (`src/modules/asm/TokenModuleAsm.sol`) pulls tokens from the actor and sends, sweeps, wraps and unwraps them; **GenericSwapModule** (`src/modules/asm/GenericSwapModuleAsm.sol`) runs one swap through an allowed router function and checks the result by balance changes.

[`ARCHITECTURE.md`](ARCHITECTURE.md) explains the recipe format, the execution modes, the signatures, flash loans and the registry rules.

## 3. Smart Contracts

Deployed on Ethereum mainnet (chain id 1) on 2026-12-16:

| Contract | Source | Purpose | Address |
|---|---|---|---|
| DeFiHub | [`src/core/DeFiHub.sol`](src/core/DeFiHub.sol) | Entry point. Runs recipes of registered modules; the spender users approve. No owner. | [`0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452`](https://etherscan.io/address/0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452) |
| ModuleRegistry | [`src/core/ModuleRegistry.sol`](src/core/ModuleRegistry.sol) | Modules, allowed router functions, flash-loan providers, targets, pause, swap fee. | [`0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0`](https://etherscan.io/address/0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0) |
| Treasury | [`src/core/Treasury.sol`](src/core/Treasury.sol) | Swap-fee sink with partner shares. Unused today (fee 0). | [`0x326199d29668bc64db8e20eB7dEea4c346592F0e`](https://etherscan.io/address/0x326199d29668bc64db8e20eB7dEea4c346592F0e) |
| SafeWalletFactory | [`src/wallet/SafeWalletFactory.sol`](src/wallet/SafeWalletFactory.sol) | Creates Safe 1.4.1 wallets with the hub enabled as a module. No owner. | [`0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c`](https://etherscan.io/address/0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c) |
| SafeModuleSetup | [`src/wallet/SafeModuleSetup.sol`](src/wallet/SafeModuleSetup.sol) | Helper the Safe runs during setup to enable the hub. Works only by `DELEGATECALL`. | [`0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2`](https://etherscan.io/address/0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2) |
| TokenModule (contract `TokenModuleAsm`) | [`src/modules/asm/TokenModuleAsm.sol`](src/modules/asm/TokenModuleAsm.sol) | Module id `keccak256("TokenModule")`. Pulls from the actor (ERC-20, ERC-721, Permit2 transfer), submits EIP-2612 permits, sends and sweeps tokens and ETH, wraps and unwraps ETH. Runs only by `DELEGATECALL`. No owner. | [`0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c`](https://etherscan.io/address/0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c) |
| GenericSwapModule (contract `GenericSwapModuleAsm`) | [`src/modules/asm/GenericSwapModuleAsm.sol`](src/modules/asm/GenericSwapModuleAsm.sol) | Module id `keccak256("GenericSwapModule")`. One swap through an allowed `(router, selector)` pair: deadline, spend limit and minimum output checked on balance changes; charges the swap fee when one is set; delivers the net output. Runs only by `DELEGATECALL`. No owner. | [`0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1`](https://etherscan.io/address/0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1) |

All seven are byte-exact: the code built from this repository equals the code on chain, including the metadata hash at its end, which covers the compiler settings and every source file (path and content). `test/DeployedCode.t.sol` checks this (section 5).

Other source files:

| Files | What they are |
|---|---|
| `src/core/libraries/` | `DataPiping`, `FlashloanLib`, `TransientStorage`: internal libraries compiled into DeFiHub (and, for `TransientStorage`, into modules). |
| `src/interfaces/` | Interfaces and shared types (`IDeFiHub` holds the `HubTypes` library with the recipe structs). `IModuleActions.sol` describes the call format of module actions (for example the token module's `pullERC20` and `sweepToken`). |
| `src/interfaces/external/` | Interfaces of outside contracts the hub talks to: Safe, Permit2, flash-loan providers, lending, DEX and other protocols. |
| `src/modules/BaseModule.sol` | Abstract base of every module: who the actor is, how tokens are pulled from the actor, checks on targets. Both registered modules are built on it. |
| `src/modules/asm/AsmLib.sol` | Internal library compiled into both modules: token balance, transfer and approval calls with OpenZeppelin `SafeERC20` semantics, ETH transfers, and the native ETH marker `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE`. |
| `src/modules/common/GenericSwapModule.sol` | Declares `IGenericSwapActions`, the swap action's call format, which the deployed swap module imports. It also holds `GenericSwapModule`, a reference implementation of the same action that is **not part of this deployment** (it treats `address(0)` as ETH; the deployed module does not). The file is here byte for byte because it is part of the deployed swap module's metadata. |

`src/interfaces/TargetKinds.sol` and `src/interfaces/external/{ICurve,IDex,IPendle,ISpecialized}.sol` are not part of any deployed contract. They are interfaces for protocol modules that are not part of this deployment.

Roles today (read at block 26,656,357 on 2026-12-18):

- ModuleRegistry `admin` and `guardian`, and Treasury `owner`: Optira's Safe [`0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10`](https://etherscan.io/address/0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10), a Safe 1.4.1 multisig with 2 of 4 signers. There is **no timelock**. No admin or ownership transfer is pending.
- DeFiHub, SafeWalletFactory, SafeModuleSetup, TokenModule and GenericSwapModule have no owner.

The registry holds two modules today: `keccak256("TokenModule")` is TokenModule `0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c` and `keccak256("GenericSwapModule")` is GenericSwapModule `0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1`, both in the table above. The registry admin can replace a module at any time, so check `getModule(bytes32)` on the registry against these addresses before you rely on this source.

## 4. Installation

Prerequisites:

- [Foundry](https://book.getfoundry.sh/getting-started/installation) (`forge`). The reproduction was checked with forge 1.7.1. Forge downloads the compiler, solc 0.8.26, on the first build.
- Git.

Clone **with submodules, recursively**:

```sh
git clone --recursive https://github.com/optira/optira-contracts.git
cd optira-contracts
forge build
```

If you cloned without `--recursive`, run `git submodule update --init --recursive` before building.

The libraries are git submodules in `lib/`, pinned to the exact versions the deployed contracts were built with:

| Submodule | Version | Commit | Used by |
|---|---|---|---|
| `lib/openzeppelin-contracts` | OpenZeppelin Contracts v5.1.0 | `69c8def5f222ff96f2b5beff05dfba996368aa79` | the contracts |
| `lib/safe-smart-account` | Safe Smart Account v1.4.1 | `bf943f80fec5ac647159d26161446ac5d716a294` | no file here imports it; its remapping is part of the compiler metadata (the contracts use their own Safe interfaces) |
| `lib/forge-std` | forge-std 1.17.0 (11 commits after the v1.17.0 tag) | `15b2df92a05d4d2f76a06653872fefb287e0e01c` | tests only |

Why recursive matters: the compiler writes the list of import remappings into the metadata whose hash ends the bytecode. Forge builds that list from `foundry.toml`, `remappings.txt` and the folders under `lib/`, including the libraries nested inside OpenZeppelin Contracts. Without them the code still builds, but its metadata hash no longer matches the chain and the reproduction test fails.

Keep the files LF. `.gitattributes` sets `eol=lf`. A checkout with CRLF line endings builds, but it does not reproduce the deployed bytecode, because the source text is part of the metadata hash.

## 5. Build & Testing

```sh
forge build
forge test
```

`FOUNDRY_PROFILE=ci forge test` runs the same tests without `test/fork/` (there are no fork tests in this repository). No test needs an RPC URL or a network.

Result of the last run (forge 1.7.1, `FOUNDRY_PROFILE=ci forge test`): **7 tests passed, 0 failed, 0 skipped, in 1 suite**.

`test/DeployedCode.t.sol` rebuilds the seven contracts with their mainnet constructor arguments and checks:

- for DeFiHub, ModuleRegistry, Treasury, SafeModuleSetup, TokenModule and GenericSwapModule, which were created through the CREATE2 deployer `0x4e59b44847b379578588920cA78FbF26c0B4956C`, that the CREATE2 address computed from the mainnet salt and this build's init code is the mainnet address (equal addresses mean equal init code, metadata included);
- for all seven, that the runtime code produced by this build's constructor at the mainnet address equals the code on chain (its keccak256).

To compare with the chain yourself, hash the code at an address and compare it with [`DEPLOYMENT.md`](DEPLOYMENT.md):

```sh
cast keccak $(cast code 0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452 --rpc-url <your mainnet RPC>)
```

DeFiHub's own unit, security and fork test suites also use module sources that are not in this repository (modules that are not part of this deployment), so they are not included. [`test/README.md`](test/README.md) lists them and says why.

Do not change any file under `src/`, `foundry.toml`, `remappings.txt` or the library versions: any change, even a comment or a line ending, breaks the reproduction.

## 6. Deployments

| Contract | Address | Block | Date (UTC) |
|---|---|---|---|
| ModuleRegistry | `0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0` | 26,642,576 | 2026-12-16 11:26 |
| Treasury | `0x326199d29668bc64db8e20eB7dEea4c346592F0e` | 26,642,579 | 2026-12-16 11:26 |
| SafeModuleSetup | `0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2` | 26,642,581 | 2026-12-16 11:27 |
| DeFiHub | `0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452` | 26,642,583 | 2026-12-16 11:27 |
| SafeWalletFactory | `0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c` | 26,642,584 | 2026-12-16 11:27 |
| TokenModule | `0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c` | 26,642,589 | 2026-12-16 11:28 |
| GenericSwapModule | `0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1` | 26,642,602 | 2026-12-16 11:31 |

[`DEPLOYMENT.md`](DEPLOYMENT.md) lists each contract's deploy transaction, constructor arguments and runtime code hash, the roles and the registry configuration, and how to check all of it on chain yourself.

TokenModule's source is verified on Sourcify (exact match) and on Blockscout. For the other six contracts, source verification on block explorers has not been confirmed. This repository and its reproduction test are the reference.

## 7. Security & Audits

**No external audit has been performed yet.** The contracts were reviewed and tested internally; [`audits/README.md`](audits/README.md) lists what was checked, and [`audits/defihub-review.md`](audits/defihub-review.md) summarises the internal review. That is not a substitute for an independent audit.

What a user of DeFiHub should know:

- **The registry admin can change what the hub runs, at once.** The hub itself has no owner and cannot be upgraded, but the ModuleRegistry decides which modules and router functions it runs. The admin can register a new module immediately, and a module runs with the hub's full authority: it can use every token approval given to the hub and act for every Safe that has the hub enabled as a module. Today the admin, the guardian and the Treasury owner are the same Optira Safe (2 of 4 signers), with no timelock.
- **Approve only what each swap needs.** Never give the hub `setApprovalForAll` on an NFT collection, and revoke approvals you no longer need.
- **Never send tokens or ETH to the hub directly.** Anything left in the hub can be taken by anyone.
- **Never delegate an account to the hub** (EIP-7702, or a proxy that delegates to it). Anyone could then run recipes as that account.
- **Every swap, and every pull except the `executeWithPermit2` order transfer that the hub makes itself, runs through the two registered modules.** Their source is in [`src/modules/asm/`](src/modules/asm/). The admin can replace a module at once, so compare `getModule` on the registry with the addresses in section 3.
- **Native ETH is `0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE` in the modules.** `address(0)` is not ETH there: as a swap token it reverts.

- [`SECURITY_MODEL.md`](SECURITY_MODEL.md): trust assumptions, roles and their powers, user protections, known limitations.
- [`SECURITY.md`](SECURITY.md): how to report a vulnerability. Report privately to team@optira.finance, never in a public issue.

## 8. License & Contact

The contracts and tests in this repository (`SPDX-License-Identifier: MIT` in each file) are released under the MIT License: see [`LICENSE`](LICENSE).

The libraries in `lib/` keep their own licenses: OpenZeppelin Contracts (MIT), Safe Smart Account (LGPL-3.0-only; no file in this repository imports it) and forge-std (MIT or Apache-2.0).

Website: https://optira.finance
Contact: team@optira.finance
