// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title ITreasury
/// @notice Receives protocol swap fees, splits them between the protocol and referral partners, and holds them
///         until claimed.
interface ITreasury {
    error ZeroAddress();
    error InvalidShare(uint16 shareBps);
    error UnknownPartner(uint256 partnerId);
    error NotPartner(uint256 partnerId, address caller);
    error NothingToClaim();
    error EthTransferFailed();

    /// @notice A fee was credited. `partnerAmount` goes to `partnerId` (0 if none), the rest to the protocol.
    event FeeCredited(address indexed token, uint256 indexed partnerId, uint256 protocolAmount, uint256 partnerAmount);
    /// @notice A partner was created or updated.
    event PartnerSet(uint256 indexed partnerId, address indexed account, uint16 shareBps, bool active);
    /// @notice A partner claimed `amount` of `token`.
    event PartnerClaimed(uint256 indexed partnerId, address indexed token, address indexed to, uint256 amount);
    /// @notice Protocol fees were claimed.
    event ProtocolClaimed(address indexed token, address indexed to, uint256 amount);

    /// @notice Partner configuration.
    struct Partner {
        address account; // claims the partner's balances
        uint16 shareBps; // share of each credited fee (10_000 = 100%)
        bool active;
    }

    /// @notice Credit every not-yet-accounted unit of `token` (`address(0)` = ETH, sent as `msg.value`) as a fee.
    /// @dev Permissionless and balance-based: callers transfer the fee first (or attach ETH), then notify. Credit
    ///      can never exceed what the treasury actually received, so nobody can mint balances. Unknown or inactive
    ///      `partnerId`s credit everything to the protocol (a swap never reverts because of a referral code).
    /// @return credited Amount credited (protocol + partner).
    function notifyFee(address token, uint256 partnerId) external payable returns (uint256 credited);

    /// @notice Partner claims its full balance of `token` to `to`. Caller must be the partner's account.
    function claimPartner(uint256 partnerId, address token, address to) external returns (uint256 amount);

    /// @notice Owner claims the protocol's full balance of `token` to `to`.
    function claimProtocol(address token, address to) external returns (uint256 amount);

    /// @notice Create or update a partner (owner only).
    function setPartner(uint256 partnerId, address account, uint16 shareBps, bool active) external;

    /// @notice Claimable partner balance.
    function partnerBalance(uint256 partnerId, address token) external view returns (uint256);

    /// @notice Claimable protocol balance.
    function protocolBalance(address token) external view returns (uint256);
}
