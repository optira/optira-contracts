# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Deployed contracts never change (there are no proxies). The current version is in [`VERSION`](VERSION). Addresses and transactions are in [`DEPLOYMENT.md`](DEPLOYMENT.md).

## 2.0.0 - 2026-12-18

This repository now holds only the DeFiHub contracts. Earlier versions (1.x) held other Optira contracts, which are no longer part of this repository.

- `src/`: the source of the DeFiHub contracts deployed on Ethereum mainnet on 2026-12-16, exactly as compiled: DeFiHub `0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452`, ModuleRegistry `0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0`, Treasury `0x326199d29668bc64db8e20eB7dEea4c346592F0e`, SafeWalletFactory `0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c` and SafeModuleSetup `0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2`, with their libraries, interfaces and the `BaseModule` base contract. In this version users approve DeFiHub itself.
- `test/DeployedCode.t.sol`: rebuilds the five contracts and checks them against the code on chain, metadata included.
- `lib/`: OpenZeppelin Contracts v5.1.0, Safe Smart Account v1.4.1 and forge-std as git submodules, at the versions the contracts were built with.
- Documentation: the architecture, the security model, the deployment record, the swap integration guide and the summary of the internal review.
