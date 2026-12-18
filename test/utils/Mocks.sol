// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockERC20 is ERC20 {
    uint8 private immutable _dec;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _dec = d;
    }

    function decimals() public view override returns (uint8) {
        return _dec;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MockERC721 is ERC721 {
    constructor() ERC721("Mock NFT", "MNFT") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

contract MockWETH is MockERC20 {
    constructor() MockERC20("Wrapped Ether", "WETH", 18) {}

    function deposit() external payable {
        _mint(msg.sender, msg.value);
    }

    function withdraw(uint256 amount) external {
        _burn(msg.sender, amount);
        (bool ok,) = msg.sender.call{value: amount}("");
        require(ok);
    }
}

interface IMorphoCb {
    function onMorphoFlashLoan(uint256 assets, bytes calldata data) external;
}

interface IAaveCb {
    function executeOperation(address[] calldata, uint256[] calldata, uint256[] calldata, address, bytes calldata)
        external
        returns (bool);
}

interface IBalV2Cb {
    function receiveFlashLoan(address[] calldata, uint256[] calldata, uint256[] calldata, bytes calldata) external;
}

interface IUniV3Cb {
    function uniswapV3FlashCallback(uint256, uint256, bytes calldata) external;
}

interface IUnlockCb {
    function unlockCallback(bytes calldata) external returns (bytes memory);
}

/// @dev Morpho Blue flashloan semantics: transfer, callback, transferFrom.
contract MockMorpho {
    function flashLoan(address token, uint256 assets, bytes calldata data) external {
        IERC20(token).transfer(msg.sender, assets);
        IMorphoCb(msg.sender).onMorphoFlashLoan(assets, data);
        IERC20(token).transferFrom(msg.sender, address(this), assets);
    }
}

/// @dev Aave V3 flashloan semantics with a premium (bps) pulled after the callback.
contract MockAavePool {
    uint256 public premiumBps = 5;
    address public initiatorOverride;

    function setInitiatorOverride(address i) external {
        initiatorOverride = i;
    }

    function flashLoan(
        address receiver,
        address[] calldata assets,
        uint256[] calldata amounts,
        uint256[] calldata,
        address,
        bytes calldata params,
        uint16
    ) external {
        uint256[] memory premiums = new uint256[](assets.length);
        for (uint256 i; i < assets.length; ++i) {
            premiums[i] = amounts[i] * premiumBps / 10_000;
            IERC20(assets[i]).transfer(receiver, amounts[i]);
        }
        address initiator = initiatorOverride == address(0) ? msg.sender : initiatorOverride;
        require(IAaveCb(receiver).executeOperation(assets, amounts, premiums, initiator, params));
        for (uint256 i; i < assets.length; ++i) {
            IERC20(assets[i]).transferFrom(receiver, address(this), amounts[i] + premiums[i]);
        }
    }
}

/// @dev Balancer V2 vault semantics: push repayment checked by balance.
contract MockBalancerV2 {
    function flashLoan(address recipient, address[] calldata tokens, uint256[] calldata amounts, bytes calldata data)
        external
    {
        uint256[] memory before = new uint256[](tokens.length);
        for (uint256 i; i < tokens.length; ++i) {
            before[i] = IERC20(tokens[i]).balanceOf(address(this));
            IERC20(tokens[i]).transfer(recipient, amounts[i]);
        }
        IBalV2Cb(recipient).receiveFlashLoan(tokens, amounts, new uint256[](tokens.length), data);
        for (uint256 i; i < tokens.length; ++i) {
            require(IERC20(tokens[i]).balanceOf(address(this)) >= before[i], "BAL#602");
        }
    }
}

/// @dev Balancer V3 vault transient-accounting semantics (simplified).
contract MockBalancerV3 {
    mapping(address => int256) public delta;

    function unlock(bytes calldata data) external returns (bytes memory result) {
        (bool ok, bytes memory ret) = msg.sender.call(data);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
        result = ret;
    }

    function sendTo(address token, address to, uint256 amount) external {
        delta[token] -= int256(amount);
        IERC20(token).transfer(to, amount);
    }

    function settle(address token, uint256 hint) external returns (uint256) {
        delta[token] += int256(hint);
        require(delta[token] >= 0, "unsettled");
        return hint;
    }
}

/// @dev Uniswap V3 pool flash semantics.
contract MockUniV3Pool {
    address public token0;
    address public token1;
    uint24 public fee;

    constructor(address t0, address t1, uint24 f) {
        token0 = t0;
        token1 = t1;
        fee = f;
    }

    function flash(address recipient, uint256 a0, uint256 a1, bytes calldata data) external {
        uint256 b0 = IERC20(token0).balanceOf(address(this));
        uint256 b1 = IERC20(token1).balanceOf(address(this));
        uint256 f0 = a0 * fee / 1e6;
        uint256 f1 = a1 * fee / 1e6;
        if (a0 > 0) IERC20(token0).transfer(recipient, a0);
        if (a1 > 0) IERC20(token1).transfer(recipient, a1);
        IUniV3Cb(msg.sender).uniswapV3FlashCallback(f0, f1, data);
        require(IERC20(token0).balanceOf(address(this)) >= b0 + f0, "F0");
        require(IERC20(token1).balanceOf(address(this)) >= b1 + f1, "F1");
    }
}

contract MockUniV3Factory {
    mapping(bytes32 => address) public pools;

    function setPool(address a, address b, uint24 f, address pool) external {
        (address t0, address t1) = a < b ? (a, b) : (b, a);
        pools[keccak256(abi.encode(t0, t1, f))] = pool;
    }

    function getPool(address a, address b, uint24 f) external view returns (address) {
        (address t0, address t1) = a < b ? (a, b) : (b, a);
        return pools[keccak256(abi.encode(t0, t1, f))];
    }
}

/// @dev Uniswap V4 PoolManager unlock/take/sync/settle semantics (simplified delta accounting).
contract MockPoolManager {
    bool public unlocked;
    mapping(address => int256) public delta;
    address public synced;
    uint256 public syncedBalance;

    function unlock(bytes calldata data) external returns (bytes memory r) {
        require(!unlocked, "AlreadyUnlocked");
        unlocked = true;
        r = IUnlockCb(msg.sender).unlockCallback(data);
        unlocked = false;
    }

    function take(address c, address to, uint256 amount) external {
        require(unlocked, "locked");
        delta[c] -= int256(amount);
        if (c == address(0)) {
            (bool ok,) = to.call{value: amount}("");
            require(ok);
        } else {
            IERC20(c).transfer(to, amount);
        }
    }

    function sync(address c) external {
        synced = c;
        syncedBalance = c == address(0) ? 0 : IERC20(c).balanceOf(address(this));
    }

    function settle() external payable returns (uint256 paid) {
        address c = synced;
        if (c == address(0)) {
            paid = msg.value;
        } else {
            paid = IERC20(c).balanceOf(address(this)) - syncedBalance;
        }
        delta[c] += int256(paid);
        synced = address(0);
    }

    /// @dev Test helper: simulates a swap's balance delta for the caller.
    function accountDelta(address c, int256 d) external {
        require(unlocked, "locked");
        delta[c] += d;
    }

    receive() external payable {}
}
