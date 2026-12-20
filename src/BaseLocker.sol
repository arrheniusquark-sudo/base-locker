// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title BaseLocker
/// @notice Beta / unaudited. Time-locks any ERC-20 token for a flat 5 USDC fee.
/// @dev The caller must approve the locker for 5 USDC (the fee, paid to
/// `feeRecipient`) and separately approve the locked `token` for `amount`
/// before calling `lock`.
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

contract BaseLocker {
    uint256 public constant FEE = 5_000_000; // 5 USDC (6 decimals)

    IERC20 public immutable usdc;
    address public immutable feeRecipient;

    struct Lock {
        address owner;
        address token;
        uint256 amount;
        uint256 unlockTime;
        bool withdrawn;
    }

    Lock[] public locks;

    error BadInput();
    error TooEarly();
    error NotOwner();
    error Done();
    error TransferFailed();

    event Locked(uint256 indexed id, address indexed owner, address indexed token, uint256 amount, uint256 unlockTime);
    event Withdrawn(uint256 indexed id, address indexed owner, uint256 amount);

    /// @param _usdc Address of the USDC token used to pay the fee.
    /// @param _fee Address that receives the 5 USDC fee.
    constructor(address _usdc, address _fee) {
        if (_usdc == address(0) || _fee == address(0)) revert BadInput();
        usdc = IERC20(_usdc);
        feeRecipient = _fee;
    }

    function lockCount() external view returns (uint256) {
        return locks.length;
    }

    /// @notice Lock `amount` of `token` until `unlockTime` (unix timestamp),
    /// paying the flat 5 USDC fee to `feeRecipient`.
    /// @return id The id of the created lock.
    function lock(address token, uint256 amount, uint256 unlockTime) external returns (uint256 id) {
        if (token == address(0) || amount == 0 || unlockTime <= block.timestamp) revert BadInput();
        if (!usdc.transferFrom(msg.sender, feeRecipient, FEE)) revert TransferFailed();
        if (!IERC20(token).transferFrom(msg.sender, address(this), amount)) revert TransferFailed();
        id = locks.length;
        locks.push(Lock(msg.sender, token, amount, unlockTime, false));
        emit Locked(id, msg.sender, token, amount, unlockTime);
    }

    /// @notice Withdraw a matured lock back to its owner.
    function withdraw(uint256 id) external {
        Lock storage entry = _get(id);
        if (msg.sender != entry.owner) revert NotOwner();
        if (entry.withdrawn) revert Done();
        if (block.timestamp < entry.unlockTime) revert TooEarly();
        entry.withdrawn = true;
        if (!IERC20(entry.token).transfer(entry.owner, entry.amount)) revert TransferFailed();
        emit Withdrawn(id, entry.owner, entry.amount);
    }

    /// @notice Move a lock's unlock time to `newTime` (unix timestamp),
    /// which must be later than the current unlock time.
    function extend(uint256 id, uint256 newTime) external {
        Lock storage entry = _get(id);
        if (msg.sender != entry.owner) revert NotOwner();
        if (entry.withdrawn) revert Done();
        if (newTime <= entry.unlockTime) revert BadInput();
        entry.unlockTime = newTime;
    }

    function _get(uint256 id) internal view returns (Lock storage) {
        if (id >= locks.length) revert BadInput();
        return locks[id];
    }
}
