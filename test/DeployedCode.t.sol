// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {DeFiHub} from "../src/core/DeFiHub.sol";
import {ModuleRegistry} from "../src/core/ModuleRegistry.sol";
import {Treasury} from "../src/core/Treasury.sol";
import {SafeModuleSetup} from "../src/wallet/SafeModuleSetup.sol";
import {SafeWalletFactory} from "../src/wallet/SafeWalletFactory.sol";
import {TokenModuleAsm} from "../src/modules/asm/TokenModuleAsm.sol";
import {GenericSwapModuleAsm} from "../src/modules/asm/GenericSwapModuleAsm.sol";

/// @notice Rebuilds the seven contracts of this repository and compares them with the code deployed on Ethereum
///         mainnet on 2026-12-16. No network is needed.
/// @dev Two checks per contract:
///      - CREATE2 address: ModuleRegistry, Treasury, SafeModuleSetup, DeFiHub, TokenModule (TokenModuleAsm) and
///        GenericSwapModule (GenericSwapModuleAsm) were created through the CREATE2 deployer 0x4e59...956C. Their
///        address is a hash of the deployer, the salt and the init code (creation code plus constructor arguments,
///        compiler metadata included). The address computed from this build must be the mainnet address.
///      - Runtime code: the init code built here runs at the mainnet address with chain id 1, so the immutables get
///        their mainnet values. The keccak256 of the runtime code it returns must equal the keccak256 of the code on
///        chain (`cast keccak $(cast code <address>)`). SafeWalletFactory was created through CreateX (CREATE3),
///        whose address does not depend on the code, so it has this check only.
contract DeployedCodeTest is Test {
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    address constant HUB = 0xAaaBBbCcC4EC8eA482bab39818Ba71Aa5c01c452;
    address constant REGISTRY = 0x76b1D2b3D85EDCBD1e387708FAf5cB26af1174c0;
    address constant TREASURY = 0x326199d29668bc64db8e20eB7dEea4c346592F0e;
    address constant MODULE_SETUP = 0xfE1574f720dbEF73bB0012702d2DaA3797d7D5D2;
    address constant FACTORY = 0x1ce30d106e5277eD20c302BB2e6E7551d8b5E08c;
    address constant TOKEN_MODULE = 0xE2136B8a0d209ef8bbfF4429D8ADaB39941d441c;
    address constant SWAP_MODULE = 0xd020b093D9f4A9Cf4B85D42Fc4834E8bb8e670B1;

    address constant SAFE = 0xF929fACB36e835Ea4C9Cce43761EC3a0b42E9d10;
    address constant PERMIT2 = 0x000000000022D473030F116dDEE9F6B43aC78BA3;
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant SAFE_PROXY_FACTORY = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address constant SAFE_SINGLETON = 0x41675C099F32341bf84BFc5382aF534df5C7461a;

    bytes32 constant SALT_CORE = 0xc33f814bb471abc57aa883b06db86349d0a1dc1a2bbe1df9379969ce325200b5;
    bytes32 constant SALT_HUB = 0xe00df73ac8eed8ccd6b90b01485aebfc6db72677646e9630d83908a932fdd1d7;

    bytes32 constant HUB_RUNTIME = 0x537a1a0cf76f2e8a0863b02a69a2452214cff4b592051eefe2dae1a49acdf7f0;
    bytes32 constant REGISTRY_RUNTIME = 0x4b824d6c20c24650c4c7eeba00c7defa5ef5ced41ca7530a0d739aab73862974;
    bytes32 constant TREASURY_RUNTIME = 0x64bb12e748dd4ee4c99ec701e01600d5840c9aa33b4038974463135616120222;
    bytes32 constant MODULE_SETUP_RUNTIME = 0x14c64f327128b329586c6a2f96c08ad883ede6190a8ca1cb5ae5a2bfc7dd2253;
    bytes32 constant FACTORY_RUNTIME = 0x6729995b5efd2f776ffe176dcb52295ffb5f48bf99242cad69020aa882974a21;
    bytes32 constant TOKEN_MODULE_RUNTIME = 0x9795fe476a949dc8908d233930f1248c4e2fed7b627eab1676e9b4b26eba0add;
    bytes32 constant SWAP_MODULE_RUNTIME = 0x73a2a993ed03291d2584ec70cfc7839916c03aa994964ee954e3b0d15348aec2;

    function setUp() public {
        vm.chainId(1);
    }

    function test_ModuleRegistryIsTheMainnetCode() public {
        bytes memory initCode = abi.encodePacked(type(ModuleRegistry).creationCode, abi.encode(SAFE, SAFE));
        _checkCreate2(SALT_CORE, initCode, REGISTRY);
        _checkRuntime(REGISTRY, initCode, REGISTRY_RUNTIME);
    }

    function test_TreasuryIsTheMainnetCode() public {
        bytes memory initCode = abi.encodePacked(type(Treasury).creationCode, abi.encode(SAFE));
        _checkCreate2(SALT_CORE, initCode, TREASURY);
        _checkRuntime(TREASURY, initCode, TREASURY_RUNTIME);
    }

    function test_SafeModuleSetupIsTheMainnetCode() public {
        bytes memory initCode = type(SafeModuleSetup).creationCode;
        _checkCreate2(SALT_CORE, initCode, MODULE_SETUP);
        _checkRuntime(MODULE_SETUP, initCode, MODULE_SETUP_RUNTIME);
    }

    function test_DeFiHubIsTheMainnetCode() public {
        bytes memory initCode =
            abi.encodePacked(type(DeFiHub).creationCode, abi.encode(REGISTRY, PERMIT2, FACTORY));
        _checkCreate2(SALT_HUB, initCode, HUB);
        _checkRuntime(HUB, initCode, HUB_RUNTIME);
    }

    function test_SafeWalletFactoryIsTheMainnetCode() public {
        bytes memory initCode = abi.encodePacked(
            type(SafeWalletFactory).creationCode, abi.encode(HUB, SAFE_PROXY_FACTORY, SAFE_SINGLETON, MODULE_SETUP)
        );
        _checkRuntime(FACTORY, initCode, FACTORY_RUNTIME);
    }

    function test_TokenModuleIsTheMainnetCode() public {
        bytes memory initCode =
            abi.encodePacked(type(TokenModuleAsm).creationCode, abi.encode(HUB, REGISTRY, WETH, PERMIT2));
        _checkCreate2(SALT_CORE, initCode, TOKEN_MODULE);
        _checkRuntime(TOKEN_MODULE, initCode, TOKEN_MODULE_RUNTIME);
    }

    function test_GenericSwapModuleIsTheMainnetCode() public {
        bytes memory initCode = abi.encodePacked(type(GenericSwapModuleAsm).creationCode, abi.encode(HUB, REGISTRY));
        _checkCreate2(SALT_CORE, initCode, SWAP_MODULE);
        _checkRuntime(SWAP_MODULE, initCode, SWAP_MODULE_RUNTIME);
    }

    function _checkCreate2(bytes32 salt, bytes memory initCode, address mainnet) internal pure {
        assertEq(computeCreate2Address(salt, keccak256(initCode), CREATE2_DEPLOYER), mainnet, "CREATE2 address");
    }

    function _checkRuntime(address at, bytes memory initCode, bytes32 mainnetRuntimeHash) internal {
        vm.etch(at, initCode);
        (bool ok, bytes memory runtime) = at.call("");
        assertTrue(ok, "constructor reverted");
        assertEq(keccak256(runtime), mainnetRuntimeHash, "runtime code");
    }
}
