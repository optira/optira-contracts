// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseModule} from "../../src/modules/BaseModule.sol";
import {TransientStorage} from "../../src/core/libraries/TransientStorage.sol";

interface IProbeActions {
    function whoAmI() external;
    function strictDeposit(address vault, address token, uint256 amount) external;
    function reenter(address hub, bytes calldata data) external;
    function echo(uint256 value) external;
    function add(uint256 a, uint256 b) external;
}

/// @dev Protocol that credits `msg.sender` only (like Liquity V1 BorrowerOperations).
contract StrictSenderVault {
    mapping(address => uint256) public deposits;

    function deposit(address token, uint256 amount) external {
        IERC20(token).transferFrom(msg.sender, address(this), amount);
        deposits[msg.sender] += amount;
    }
}

/// @dev Test module exposing context for assertions.
contract ProbeModule is BaseModule {
    event Context(address self, address actor, bool safeMode);

    constructor(address hub, address registry) BaseModule(hub, registry) {}

    function _dispatch(bytes4 a, bytes calldata args) internal override returns (bytes32) {
        if (a == IProbeActions.whoAmI.selector) {
            emit Context(address(this), TransientStorage.activeActor(), TransientStorage.isSafeMode());
            return bytes32(uint256(uint160(address(this))));
        }
        if (a == IProbeActions.strictDeposit.selector) {
            (address vault, address token, uint256 amount) = abi.decode(args, (address, address, uint256));
            IERC20(token).approve(vault, amount);
            StrictSenderVault(vault).deposit(token, amount);
            return bytes32(amount);
        }
        if (a == IProbeActions.reenter.selector) {
            (address target, bytes memory data) = abi.decode(args, (address, bytes));
            (bool ok, bytes memory ret) = target.call(data);
            if (!ok) _bubble(ret);
            return bytes32(0);
        }
        if (a == IProbeActions.echo.selector) return bytes32(abi.decode(args, (uint256)));
        if (a == IProbeActions.add.selector) {
            (uint256 x, uint256 y) = abi.decode(args, (uint256, uint256));
            return bytes32(x + y);
        }
        revert UnknownAction(a);
    }
}
