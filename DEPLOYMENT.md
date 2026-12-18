# Deployment

Where the contracts of this repository are deployed, with what arguments, who holds their roles, and how to check all of it on chain yourself. All data is for Ethereum mainnet (chain id 1). Roles and settings were read at block 26,656,357 (2026-12-18); the registry configuration comes from its complete event history up to block 26,656,303.

## Summary

| Item | Value |
|---|---|
| Date | 2026-12-16, blocks 26,642,576 to 26,642,608 (11:26 to 11:32 UTC) |
| Compiler | solc 0.8.26 (`0.8.26+commit.8a97fa7a`), optimizer on, 200 runs, EVM version `cancun`, no via-IR, metadata hash `ipfs` (the settings in [`foundry.toml`](foundry.toml)) |
| Libraries | OpenZeppelin Contracts v5.1.0 (`lib/openzeppelin-contracts`, commit `69c8def5f222ff96f2b5beff05dfba996368aa79`) |
| Creation | ModuleRegistry, Treasury, SafeModuleSetup and DeFiHub through the CREATE2 deployer `0x4e59b44847b379578588920cA78FbF26c0B4956C`; SafeWalletFactory through CreateX `0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed` (CREATE3) |
| Bytecode | All five byte-exact with this repository, metadata included (see "Match proof") |

## Contracts

| Contract | Address | Block | Deploy transaction | Runtime size | Runtime keccak256 |
|---|---|---|---|---|---|
| ModuleRegistry | [`0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0`](https://etherscan.io/address/0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0) | 26,642,576 | [`0xa165f4e4…88d5`](https://etherscan.io/tx/0xa165f4e41f4ba3e54f1afe0d835e3a972bb38368c1370fc65bee3e4e408188d5) | 6,899 bytes | `0x4b824d6c20c24650c4c7eeba00c7defa5ef5ced41ca7530a0d739aab73862974` |
| Treasury | [`0x326199d29668bc64db8e20eB7dEea4c346592F0e`](https://etherscan.io/address/0x326199d29668bc64db8e20eB7dEea4c346592F0e) | 26,642,579 | [`0x279f5cd4…7e98`](https://etherscan.io/tx/0x279f5cd4e3263537a1d07b35c93b7be51cb75f682e26668f675db10003d27e98) | 3,610 bytes | `0x64bb12e748dd4ee4c99ec701e01600d5840c9aa33b4038974463135616120222` |
| SafeModuleSetup | [`0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2`](https://etherscan.io/address/0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2) | 26,642,581 | [`0xcea34d5c…9b76`](https://etherscan.io/tx/0xcea34d5c46cb8d20ea7567956166a2b80070e8bfc09bac0f5360602ca9b79b76) | 526 bytes | `0x14c64f327128b329586c6a2f96c08ad883ede6190a8ca1cb5ae5a2bfc7dd2253` |
| DeFiHub | [`0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452`](https://etherscan.io/address/0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452) | 26,642,583 | [`0xb49d13fc…7778`](https://etherscan.io/tx/0xb49d13fcc115763d7632ddc74f1b48393a894db1d7f587405a30733db9a77778) | 23,702 bytes | `0x537a1a0cf76f2e8a0863b02a69a2452214cff4b592051eefe2dae1a49acdf7f0` |
| SafeWalletFactory | [`0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c`](https://etherscan.io/address/0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c) | 26,642,584 | [`0x6b367fec…dc68`](https://etherscan.io/tx/0x6b367fecc85b279109e10eb39faad46993d7de3f89d7cb239516d5fc5fdbdc68) | 2,241 bytes | `0x6729995b5efd2f776ffe176dcb52295ffb5f48bf99242cad69020aa882974a21` |

Constructor arguments:

| Contract | Arguments |
|---|---|
| ModuleRegistry | `admin_` = Safe `0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10`, `guardian_` = the same Safe |
| Treasury | `owner_` = Safe `0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10` |
| SafeModuleSetup | none |
| DeFiHub | `registry` = ModuleRegistry `0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0`, `permit2` = Uniswap Permit2 `0x000000000022D473030F116dDEE9F6B43aC78BA3`, `safeFactory` = SafeWalletFactory `0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c` |
| SafeWalletFactory | `defiHub` = DeFiHub `0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452`, `proxyFactory` = Safe proxy factory 1.4.1 `0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67`, `singleton` = Safe 1.4.1 singleton `0x41675C099F32341bf84BFc5382aF534df5C7461a`, `moduleSetup` = SafeModuleSetup `0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2` |

CREATE2 salts (the first 32 bytes of each transaction's input to the CREATE2 deployer; the rest of the input is the init code, that is the creation code followed by the ABI-encoded constructor arguments):

| Contract | Salt |
|---|---|
| ModuleRegistry, Treasury, SafeModuleSetup | `0xc33f814bb471abc57aa883b06db86349d0a1dc1a2bbe1df9379969ce325200b5` |
| DeFiHub | `0xe00df73ac8eed8ccd6b90b01485aebfc6db72677646e9630d83908a932fdd1d7` |

The DeFiHub address is fixed in the SafeWalletFactory's code, and the SafeWalletFactory address in DeFiHub's code. CreateX's CREATE3 address does not depend on the code, so the factory's address was known before the hub was created.

## Roles

Read at block 26,656,357:

| Contract | Role | Holder |
|---|---|---|
| ModuleRegistry | `admin` | Safe `0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10` |
| ModuleRegistry | `pendingAdmin` | none (zero address) |
| ModuleRegistry | `guardian` | the same Safe |
| Treasury | `owner` | the same Safe |
| Treasury | `pendingOwner` | none (zero address) |
| DeFiHub, SafeWalletFactory, SafeModuleSetup | | no owner |

The Safe is a Safe 1.4.1 multisig with 4 owners and a threshold of 2. There is no timelock: the Safe acts on the registry and the Treasury directly. [`SECURITY_MODEL.md`](SECURITY_MODEL.md) says what each role can do.

## Registry configuration

From the registry's events (blocks 26,642,576 to 26,656,303) and its state at block 26,656,357:

| Setting | Value |
|---|---|
| Paused | no |
| Swap fee | 0 bps, no treasury set (so no fee is charged) |
| Modules | two: `keccak256("TokenModule")` and `keccak256("GenericSwapModule")`, registered at block 26,642,608. Their source is not in this repository. |
| Allowed swap targets | Uniswap SwapRouter02 `0x68b3465833fb72A70ecDF485E0e4C7bD8665Fc45` (`exactInput`, `exactInputSingle`), and Optira's executor contracts (not in this repository) |
| Flash-loan providers | none |
| Curated targets | none |
| Uniswap V3 factory | not set (Uniswap V3 flash loans are off) |
| Protected addresses | the registry, DeFiHub, Permit2, SafeWalletFactory, SafeModuleSetup, Treasury and the Safe |

The initial configuration was set by one Safe transaction, [`0x35ccc5c2…f5c2`](https://etherscan.io/tx/0x35ccc5c2ccd97726066d4eef46f0f58698e5a280c59edbe0d71fd09e9202f5c2) in block 26,642,608. The registry's events (`ModuleSet`, `SwapSelectorSet`, `AddressProtected` and the others in [`ARCHITECTURE.md`](ARCHITECTURE.md#events)) are its full configuration history.

## Not in this repository

The ModuleRegistry points to contracts that are not part of this repository: the two registered modules and Optira's executor contracts. Read the module addresses from the registry (`getModule`) and the allowed swap targets from its `SwapSelectorSet` events or with `isAllowedSwap`.

## Match proof

`test/DeployedCode.t.sol` rebuilds the five contracts from this repository with the constructor arguments above:

- For ModuleRegistry, Treasury, SafeModuleSetup and DeFiHub it computes the CREATE2 address from the deployer, the salt and the init code of this build, and requires it to be the mainnet address. The CREATE2 address is `keccak256(0xff ++ deployer ++ salt ++ keccak256(initCode))[12:]`, so equal addresses mean equal init code, including the compiler metadata hash, which covers every source file the contract imports (path and content).
- For all five it runs this build's init code at the mainnet address with chain id 1 (so the immutables, such as the hub's own address and its EIP-712 domain, get their mainnet values) and requires the keccak256 of the returned runtime code to equal the runtime keccak256 in the table above.

Last run (forge 1.7.1): all 5 tests passed.

## Verify it yourself

1. Clone this repository recursively, with LF line endings (see [`README.md`](README.md#4-installation)).
2. Build and run the reproduction test. No network is needed.

   ```sh
   forge build
   forge test --match-contract DeployedCodeTest -vv
   ```

3. Hash the code on chain and compare it with the table above:

   ```sh
   cast keccak $(cast code 0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452 --rpc-url <your mainnet RPC>)
   cast keccak $(cast code 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 --rpc-url <RPC>)
   cast keccak $(cast code 0x326199d29668bc64db8e20eB7dEea4c346592F0e --rpc-url <RPC>)
   cast keccak $(cast code 0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c --rpc-url <RPC>)
   cast keccak $(cast code 0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2 --rpc-url <RPC>)
   ```

4. Read the roles and the configuration:

   ```sh
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "admin()(address)" --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "pendingAdmin()(address)" --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "guardian()(address)" --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "paused()(bool)" --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "swapFeeConfig()(uint16,address)" --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "getModule(bytes32)(address)" $(cast keccak "TokenModule") --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "getModule(bytes32)(address)" $(cast keccak "GenericSwapModule") --rpc-url <RPC>
   cast call 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 "isAllowedSwap(address,bytes4)(bool)" <router> <selector> --rpc-url <RPC>
   cast call 0x326199d29668bc64db8e20eB7dEea4c346592F0e "owner()(address)" --rpc-url <RPC>
   cast call 0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10 "getThreshold()(uint256)" --rpc-url <RPC>
   cast call 0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10 "getOwners()(address[])" --rpc-url <RPC>
   ```

5. Read the registry's configuration history:

   ```sh
   cast logs --from-block 26642576 --address 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0 --rpc-url <RPC>
   ```

Block explorers: source verification has not been confirmed for these contracts. The steps above do not depend on it.
