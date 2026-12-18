// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {ITreasury} from "../interfaces/ITreasury.sol";

/// @title Treasury
/// @notice Swap-fee sink. Splits each fee between the protocol and the referring partner, then lets both claim.
/// @dev Accounting invariant per token: `balanceOf(this) >= accounted[token]`, where
///      `accounted = protocolBalance + sum(partnerBalance)`. Credits come only from unaccounted balance, so fees
///      can be pushed permissionlessly without trusting the caller's numbers (fee-on-transfer tokens are credited
///      what actually arrived). Owner should be the protocol TimelockController / multisig.
contract Treasury is ITreasury, Ownable2Step, ReentrancyGuardTransient {
    using SafeERC20 for IERC20;

    uint16 internal constant BPS = 10_000;

    /// @notice Partner configuration by id (id 0 is reserved for "no partner").
    mapping(uint256 => Partner) public partners;
    /// @inheritdoc ITreasury
    mapping(uint256 => mapping(address => uint256)) public partnerBalance;
    /// @inheritdoc ITreasury
    mapping(address => uint256) public protocolBalance;
    /// @notice Total credited and not yet claimed, per token.
    mapping(address => uint256) public accounted;

    /// @param owner_ Protocol owner (timelock / multisig).
    constructor(address owner_) Ownable(owner_) {}

    // ------------------------------------------------------------------ fee intake

    /// @inheritdoc ITreasury
    function notifyFee(address token, uint256 partnerId) external payable nonReentrant returns (uint256 credited) {
        if (token != address(0) && msg.value != 0) revert EthTransferFailed();
        uint256 bal = token == address(0) ? address(this).balance : IERC20(token).balanceOf(address(this));
        credited = bal - accounted[token];
        if (credited == 0) return 0;
        accounted[token] = bal;

        uint256 partnerAmount;
        if (partnerId != 0) {
            Partner memory p = partners[partnerId];
            if (p.active) {
                partnerAmount = credited * p.shareBps / BPS;
                partnerBalance[partnerId][token] += partnerAmount;
            }
        }
        uint256 protocolAmount = credited - partnerAmount;
        protocolBalance[token] += protocolAmount;
        emit FeeCredited(token, partnerAmount == 0 ? 0 : partnerId, protocolAmount, partnerAmount);
    }

    // ------------------------------------------------------------------ claims

    /// @inheritdoc ITreasury
    function claimPartner(uint256 partnerId, address token, address to) external nonReentrant returns (uint256 amount) {
        // Partners keep their earned balance even if deactivated; only the current account may claim it.
        if (msg.sender != partners[partnerId].account) revert NotPartner(partnerId, msg.sender);
        amount = partnerBalance[partnerId][token];
        if (amount == 0) revert NothingToClaim();
        partnerBalance[partnerId][token] = 0;
        _payout(token, to, amount);
        emit PartnerClaimed(partnerId, token, to, amount);
    }

    /// @inheritdoc ITreasury
    function claimProtocol(address token, address to) external onlyOwner nonReentrant returns (uint256 amount) {
        amount = protocolBalance[token];
        if (amount == 0) revert NothingToClaim();
        protocolBalance[token] = 0;
        _payout(token, to, amount);
        emit ProtocolClaimed(token, to, amount);
    }

    // ------------------------------------------------------------------ admin

    /// @inheritdoc ITreasury
    function setPartner(uint256 partnerId, address account, uint16 shareBps, bool active) external onlyOwner {
        if (partnerId == 0) revert UnknownPartner(0);
        if (account == address(0)) revert ZeroAddress();
        if (shareBps > BPS) revert InvalidShare(shareBps);
        partners[partnerId] = Partner(account, shareBps, active);
        emit PartnerSet(partnerId, account, shareBps, active);
    }

    /// @notice Disabled: ownership can only be transferred, never renounced (protocol fees would be stuck).
    function renounceOwnership() public pure override {
        revert ZeroAddress();
    }

    // ------------------------------------------------------------------ internal

    function _payout(address token, address to, uint256 amount) private {
        if (to == address(0)) revert ZeroAddress();
        accounted[token] -= amount;
        if (token == address(0)) {
            (bool ok,) = to.call{value: amount}("");
            if (!ok) revert EthTransferFailed();
        } else {
            IERC20(token).safeTransfer(to, amount);
        }
    }
}
