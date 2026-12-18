// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {HubTypes} from "../../interfaces/IDeFiHub.sol";
import {TransientStorage} from "./TransientStorage.sol";

/// @title DataPiping
/// @notice Resolves step input bindings by patching 32-byte words into a copy of the step calldata.
library DataPiping {
    error BindingOutOfBounds(uint256 offset, uint256 length);

    /// @notice Returns a copy of `data` with every binding applied (or `data` itself when there are none).
    /// @param data Raw step data.
    /// @param inputs Bindings to apply in order.
    /// @param actor Current active actor (for BALANCE_OF_ACTOR).
    function resolve(bytes memory data, HubTypes.InputBinding[] memory inputs, address actor)
        internal
        view
        returns (bytes memory out)
    {
        uint256 n = inputs.length;
        if (n == 0) return data;
        out = bytes.concat(data); // never mutate the caller's copy (it may be committed in a frame hash)
        uint256 len = out.length;
        for (uint256 i; i < n; ++i) {
            HubTypes.InputBinding memory b = inputs[i];
            uint256 offset = b.offset;
            if (offset + 32 > len) revert BindingOutOfBounds(offset, len);
            bytes32 value = _value(b, actor);
            assembly ("memory-safe") {
                mstore(add(add(out, 32), offset), value)
            }
        }
    }

    function _value(HubTypes.InputBinding memory b, address actor) private view returns (bytes32) {
        if (b.source == HubTypes.InputSource.REGISTER) {
            return TransientStorage.getRegister(b.index);
        }
        address account = b.source == HubTypes.InputSource.BALANCE_OF_HUB ? address(this) : actor;
        if (b.token == address(0)) return bytes32(account.balance);
        return bytes32(IERC20(b.token).balanceOf(account));
    }
}
