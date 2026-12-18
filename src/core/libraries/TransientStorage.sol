// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title TransientStorage
/// @notice EIP-1153 namespaced transient slots (ERC-7201 derivation: keccak256(abi.encode(uint256(keccak256(id)) - 1)) & ~0xff).
/// @dev Slots are written in whatever context executes the code. In hub context they live on DeFiHub; when DeFiHub code
///      runs via DELEGATECALL inside a wallet they live on the wallet and auto-clear at the end of the transaction, so
///      they can never collide with the wallet's persistent storage.
library TransientStorage {
    error RegisterOutOfBounds(uint256 index);
    error CallbackStackOverflow();
    error CallbackStackUnderflow();

    /// @dev "defihub.transient.lock"
    bytes32 internal constant LOCK_SLOT = 0xe16d70bed9878ca1a4e3ebcf26bc013fee45de19c2048398568c17efe17f0500;
    /// @dev "defihub.transient.activeActor"
    bytes32 internal constant ACTIVE_ACTOR_SLOT = 0xe68275856e04755a9621fcd4dcd632d6efa61c5cf03b312ffff3f7e32f4f2600;
    /// @dev "defihub.transient.isSafeMode"
    bytes32 internal constant IS_SAFE_MODE_SLOT = 0xd5fab6f4cb96e168697a2df983ad468f69ecbd2d5564efb6b426eabc879cec00;
    /// @dev "defihub.transient.callbackDepth"
    bytes32 internal constant CALLBACK_DEPTH_SLOT = 0x872b8e5cdaedeee106d2faadd4d40faa9be6f0e2158c5d65a88b812a8cae6c00;
    /// @dev "defihub.transient.callbackFrame" (base; frame i at base + i)
    bytes32 internal constant CALLBACK_FRAME_BASE = 0x0982e6c20840a5116c59673df9268fe159a15692c1ef207411390998819acf00;
    /// @dev "defihub.transient.register" (base; register i at base + i)
    bytes32 internal constant REGISTER_BASE = 0x449179918c2eb6dd2d7083ecd63864eb9d074fec32271d28749df02b428d8b00;
    /// @dev Commitment for the single pending `executeAsSafeDelegate` call (hub context only).
    bytes32 internal constant DELEGATE_COMMIT_SLOT = 0x449179918c2eb6dd2d7083ecd63864eb9d074fec32271d28749df02b428d8bff;

    uint256 internal constant MAX_REGISTERS = 32;
    uint256 internal constant MAX_CALLBACK_DEPTH = 8;

    function _tload(bytes32 slot) private view returns (uint256 v) {
        assembly ("memory-safe") {
            v := tload(slot)
        }
    }

    function _tstore(bytes32 slot, uint256 v) private {
        assembly ("memory-safe") {
            tstore(slot, v)
        }
    }

    // ---------------------------------------------------------------- lock

    /// @notice Whether the execution lock is held.
    function isLocked() internal view returns (bool) {
        return _tload(LOCK_SLOT) != 0;
    }

    /// @notice Set or clear the execution lock.
    function setLock(bool locked) internal {
        _tstore(LOCK_SLOT, locked ? 1 : 0);
    }

    // ---------------------------------------------------------------- actor

    /// @notice Authenticated actor of the current execution (zero outside execution).
    function activeActor() internal view returns (address) {
        return address(uint160(_tload(ACTIVE_ACTOR_SLOT)));
    }

    /// @notice Whether the active actor is a verified Safe driven through `execTransactionFromModule`.
    function isSafeMode() internal view returns (bool) {
        return _tload(IS_SAFE_MODE_SLOT) == 1;
    }

    /// @notice Set the actor context.
    function setActor(address actor, bool safeMode) internal {
        _tstore(ACTIVE_ACTOR_SLOT, uint256(uint160(actor)));
        _tstore(IS_SAFE_MODE_SLOT, safeMode ? 1 : 0);
    }

    /// @notice Clear the actor context.
    function clearActor() internal {
        _tstore(ACTIVE_ACTOR_SLOT, 0);
        _tstore(IS_SAFE_MODE_SLOT, 0);
    }

    // ---------------------------------------------------------------- callback frames

    /// @notice Current callback stack depth.
    function callbackDepth() internal view returns (uint256) {
        return _tload(CALLBACK_DEPTH_SLOT);
    }

    /// @notice Frame commitment at `index`.
    function frameAt(uint256 index) internal view returns (bytes32) {
        return bytes32(_tload(bytes32(uint256(CALLBACK_FRAME_BASE) + index)));
    }

    /// @notice Push a frame commitment; returns the depth before the push.
    function pushFrame(bytes32 frameHash) internal returns (uint256 depthBefore) {
        depthBefore = _tload(CALLBACK_DEPTH_SLOT);
        if (depthBefore >= MAX_CALLBACK_DEPTH) revert CallbackStackOverflow();
        _tstore(bytes32(uint256(CALLBACK_FRAME_BASE) + depthBefore), uint256(frameHash));
        _tstore(CALLBACK_DEPTH_SLOT, depthBefore + 1);
    }

    /// @notice Pop the top frame and return it.
    function popFrame() internal returns (bytes32 top) {
        uint256 depth = _tload(CALLBACK_DEPTH_SLOT);
        if (depth == 0) revert CallbackStackUnderflow();
        unchecked {
            --depth;
        }
        bytes32 slot = bytes32(uint256(CALLBACK_FRAME_BASE) + depth);
        top = bytes32(_tload(slot));
        _tstore(slot, 0);
        _tstore(CALLBACK_DEPTH_SLOT, depth);
    }

    /// @notice Reset the callback stack to `depth` (clears any unconsumed frames above it).
    function resetFrames(uint256 depth) internal {
        uint256 current = _tload(CALLBACK_DEPTH_SLOT);
        for (uint256 i = depth; i < current; ++i) {
            _tstore(bytes32(uint256(CALLBACK_FRAME_BASE) + i), 0);
        }
        _tstore(CALLBACK_DEPTH_SLOT, depth);
    }

    // ---------------------------------------------------------------- registers

    /// @notice Read register `index`.
    function getRegister(uint256 index) internal view returns (bytes32) {
        if (index >= MAX_REGISTERS) revert RegisterOutOfBounds(index);
        return bytes32(_tload(bytes32(uint256(REGISTER_BASE) + index)));
    }

    /// @notice Write register `index`.
    function setRegister(uint256 index, bytes32 value) internal {
        if (index >= MAX_REGISTERS) revert RegisterOutOfBounds(index);
        _tstore(bytes32(uint256(REGISTER_BASE) + index), uint256(value));
    }

    /// @notice Zero all registers.
    function clearRegisters() internal {
        for (uint256 i; i < MAX_REGISTERS; ++i) {
            _tstore(bytes32(uint256(REGISTER_BASE) + i), 0);
        }
    }

    // ---------------------------------------------------------------- delegate commitment

    /// @notice Pending `executeAsSafeDelegate` commitment.
    function delegateCommit() internal view returns (bytes32) {
        return bytes32(_tload(DELEGATE_COMMIT_SLOT));
    }

    /// @notice Set the pending `executeAsSafeDelegate` commitment (zero clears).
    function setDelegateCommit(bytes32 commit) internal {
        _tstore(DELEGATE_COMMIT_SLOT, uint256(commit));
    }
}
