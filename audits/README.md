# Audits

**No external audit has been performed yet** on any contract in this repository.

This folder will hold external audit reports when there are any. Until then, this page lists the internal checks and where the known limitations are documented.

## Internal checks

The contracts were reviewed and tested internally by the Optira team. The internal review notes and proof-of-concept tests are not published; the results are summarised in [`defihub-review.md`](defihub-review.md).

### Reproduction of the deployed bytecode (in this repository)

`test/DeployedCode.t.sol` rebuilds the five contracts of this repository and checks them against the code deployed on Ethereum mainnet on 2026-12-16: the CREATE2 address for the four created through the CREATE2 deployer, and the runtime code hash for all five. All match, compiler metadata included. Last run: 5 tests passed. See [`../DEPLOYMENT.md`](../DEPLOYMENT.md#match-proof).

### Source check (2026-12-18)

- The source in `src/` compiles to the deployed code of DeFiHub, ModuleRegistry, Treasury, SafeWalletFactory and SafeModuleSetup byte for byte, including the metadata hash.
- The compiler metadata of each deployed contract records the keccak256 of every source file it was built from. Every file of this repository that a deployed contract was built from has exactly that hash. This includes `src/modules/BaseModule.sol`, which both registered modules were built with, and `src/interfaces/IModuleActions.sol`, which the token module was built with.
- Five files in `src/` are not part of any deployed contract: `src/interfaces/TargetKinds.sol` and `src/interfaces/external/{ICurve,IDex,IPendle,ISpecialized}.sol`.

### Internal review (2026-12-18)

A code review of this source against the deployed configuration, with proof-of-concept tests on a local build and reads of the on-chain roles and configuration. No critical or high finding. Summary: [`defihub-review.md`](defihub-review.md).

### Earlier checks

- 2026-12-16: a check of the deployed contracts right after deployment: rebuilt from source, the configuration read from the chain, and the main paths (pulls, swaps, sweeps, signatures, Safe mode, refusals) exercised on a mainnet fork. Those fork tests are not in this repository.
- 2026-12-06: an internal review of an earlier DeFiHub version, in which users approved a separate transfer contract instead of the hub. Its findings that still apply are carried into [`defihub-review.md`](defihub-review.md).

### DeFiHub's own test suites

DeFiHub has unit, security and fork test suites. They build the hub together with module sources that are not in this repository, so they are not included here; [`../test/README.md`](../test/README.md) lists them.

## Known limitations

The known limitations are listed in [`../SECURITY_MODEL.md`](../SECURITY_MODEL.md#known-limitations).

## Reporting

See [`../SECURITY.md`](../SECURITY.md).
