// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title BaseLocker
/// @notice Beta / unaudited. Time-locks an ERC-20 token for a flat 5 USDC fee.
/// @dev The fee is charged in the same token as the locked amount, so the
/// caller must approve at least `amount + FEE` before calling `lock`.

interface IERC20 {
function transfer(address to, uint256 amount) external returns (bool);
function transferFrom(address from, address to, uint256 amount) external returns (bool);
function balanceOf(address account) external view returns (uint256);
}

contract BaseLocker {
uint256 public constant FEE = 5_000_000; // 5 USDC (6 decimals)
IERC20 public immutable token;
address public immutable feeRecipient;

struct Lock {
address owner;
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

event Locked(uint256 indexed id, address indexed owner, uint256 amount, uint256 unlockTime);
event Withdrawn(uint256 indexed id, address indexed owner, uint256 amount);
event Extended(uint256 indexed id, uint256 unlockTime);

constructor (address _token, address _feeRecipient) {
 if (_token == address(0) || _feeRecipient == address(0)) revert BadInput();
token = IERC20(_token);
feeRecipient = _feeRecipient;
}

function lockCount() external view returns (uint256) {
return locks.length;
}

function lock(uint256 amount, uint256 duration) external returns (uint256 id) {
if (amount == 0 || duration == 0) revert BadInput();
if (!token.transferFrom(msg.sender, feeRecipient, FEE)) revert TransferFailed();
if (!token.transferFrom(msg.sender, address(this), amount)) revert TransferFailed();
id = locks.length;
uint256 unlockTime = block.timestamp + duration;
locks.push(Lock(msg.sender, amount, unlockTime, false));
emit Locked(id, msg.sender, amount, unlockTime);
}


function withdraw(uint256 id) external {
Lock storage entry = _get(id);
if (msg.sender != entry.owner) revert NotOwner();
if (entry.withdrawn) revert Done();
if (block.timestamp < entry.unlockTime) revert TooEarly();
entry.withdrawn = true;
if (!token.transfer(entry.owner, entry.amount)) revert TransferFailed();
emit Withdrawn(id, entry.owner, entry.amount);
}

function extend(uint256 id, uint256 extraDuration) external {
if (extraDuration == 0) revert BadInput();
Lock storage entry = _get(id);
if (msg.sender != entry.owner) revert NotOwner();
if (entry.withdrawn) revert Done();
entry.unlockTime += extraDuration;
emit Extended(id, entry.unlockTime);
}

function _get(uint256 id) internal view returns (Lock storage entry) {
if (id >= locks.length) revert BadInput();
entry = locks[id];
}
}
