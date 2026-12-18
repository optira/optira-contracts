# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Deployed contracts never change (there are no proxies). The current version is in [`VERSION`](VERSION). Addresses and transactions are in [`DEPLOYMENT.md`](DEPLOYMENT.md).

## 2.1.0 - 2026-12-18

The two modules registered in the ModuleRegistry are now in this repository. No contract changed on chain.

- `src/modules/asm/TokenModuleAsm.sol`, `src/modules/asm/GenericSwapModuleAsm.sol`, `src/modules/asm/AsmLib.sol` and `src/modules/common/GenericSwapModule.sol`: the source of TokenModule `0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c` and GenericSwapModule `0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1`, deployed on Ethereum mainnet on 2026-12-16, exactly as compiled. `GenericSwapModule.sol` declares the swap action (`IGenericSwapActions`) that the deployed swap module imports, and a reference implementation, `GenericSwapModule`, which is not part of this deployment.
- `test/DeployedCode.t.sol`: two more tests check both modules against the code on chain (CREATE2 address and runtime code), 7 tests in all.
- Documentation: the modules added to the README, the architecture, the security model, the deployment record, the security policy, the audit pages and the swap integration guide.

## 2.0.0 - 2026-12-18

This repository now holds only the DeFiHub contracts. Earlier versions (1.x) held other Optira contracts, which are no longer part of this repository.

- `src/`: the source of the DeFiHub contracts deployed on Ethereum mainnet on 2026-12-16, exactly as compiled: DeFiHub `0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452`, ModuleRegistry `0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0`, Treasury `0x326199d29668bc64db8e20eB7dEea4c346592F0e`, SafeWalletFactory `0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c` and SafeModuleSetup `0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2`, with their libraries, interfaces and the `BaseModule` base contract. In this version users approve DeFiHub itself.
- `test/DeployedCode.t.sol`: rebuilds the five contracts and checks them against the code on chain, metadata included.
- `lib/`: OpenZeppelin Contracts v5.1.0, Safe Smart Account v1.4.1 and forge-std as git submodules, at the versions the contracts were built with.
- Documentation: the architecture, the security model, the deployment record, the swap integration guide and the summary of the internal review.
