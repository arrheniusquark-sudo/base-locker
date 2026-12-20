// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BaseLocker} from "../src/BaseLocker.sol";

interface Vm {
function warp(uint256 newTimestamp) external;
function prank(address msgSender) external;
function expectRevert(bytes4 revertData) external;
}

contract MockERC20 {
mapping(address => uint256) public balanceOf;
mapping(address => mapping(address => uint256)) public allowance;
bool public failTransfers;

function setFailTransfers(bool value) external {
failTransfers = value;
}

function mint(address to, uint256 amount) external {
balanceOf[to] += amount;
}

function approve(address spender, uint256 amount) external returns (bool) {
allowance[msg.sender][spender] = amount;
return true;
}

function transfer(address to, uint256 amount) external returns (bool) {
if (failTransfers || balanceOf[msg.sender] < amount) return false;
balanceOf[msg.sender] -= amount;
balanceOf[to] += amount;
return true;
}

function transferFrom(address from, address to, uint256 amount) external returns (bool) {
if (failTransfers || balanceOf[from] < amount) return false;
if (allowance[from][msg.sender] < amount) return false;
allowance[from][msg.sender] -= amount;
balanceOf[from] -= amount;
balanceOf[to] += amount;
return true;
}
}

contract BaseLockerTest {
Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
MockERC20 internal token;
BaseLocker internal locker;
address internal alice = address(0xA11CE);
address internal bob = address(0xB0B);
address internal feeRecipient = address(0xFEE);
uint256 internal constant START_BALANCE = 1_000_000_000_000;

function setUp() public {
token = new MockERC20();
locker = new BaseLocker(address(token), feeRecipient);
token.mint(alice, START_BALANCE);
vm.prank(alice);
token.approve(address(locker), type(uint256).max);
}

function assertEq(uint256 a, uint256 b) internal pure {
if (a != b) revert("assertEq");
}

function assertTrue(bool value) internal pure {
if (!value) revert("assertTrue");
}

function testLockAndWithdraw() public {
vm.prank(alice);
uint256 id = locker.lock(100_000_000, 1 days);
assertEq(id, 0);
assertEq(locker.lockCount(), 1);
assertEq(token.balanceOf(feeRecipient), locker.FEE());
assertEq(token.balanceOf(address(locker)), 100_000_000);
assertEq(token.balanceOf(alice), START_BALANCE - 100_000_000 - locker.FEE());
vm.warp(block.timestamp + 1 days);
vm.prank(alice);
locker.withdraw(id);
assertEq(token.balanceOf(alice), START_BALANCE - locker.FEE());
assertEq(token.balanceOf(address(locker)), 0);
(address owner, uint256 amount,, bool withdrawn) = locker.locks(id);
assertTrue(owner == alice && amount == 100_000_000 && withdrawn);
}

function testReverts() public {
vm.prank(alice);
vm.expectRevert(BaseLocker.BadInput.selector);
locker.lock(0, 1 days);
vm.prank(alice);
vm.expectRevert(BaseLocker.BadInput.selector);
locker.lock(1, 0);
vm.prank(alice);
uint256 id = locker.lock(10_000_000, 1 days);
vm.prank(alice);
vm.expectRevert(BaseLocker.TooEarly.selector);
locker.withdraw(id);
vm.prank(bob);
vm.expectRevert(BaseLocker.NotOwner.selector);
locker.extend(id, 1 days);
vm.prank(alice);
vm.expectRevert(BaseLocker.BadInput.selector);
locker.extend(id, 0);
vm.warp(block.timestamp + 1 days);
vm.prank(bob);
vm.expectRevert(BaseLocker.NotOwner.selector);
locker.withdraw(id);
vm.prank(alice);
locker.withdraw(id);
vm.prank(alice);
vm.expectRevert(BaseLocker.Done.selector);
locker.withdraw(id);
vm.prank(alice);
vm.expectRevert(BaseLocker.Done.selector);
locker.extend(id, 1 days);
vm.expectRevert(BaseLocker.BadInput.selector);
locker.withdraw(999);
vm.expectRevert(BaseLocker.BadInput.selector);
locker.extend(999, 1 days);
token.setFailTransfers(true);
vm.prank(alice);
vm.expectRevert(BaseLocker.TransferFailed.selector);
locker.lock(1, 1 days);
token.setFailTransfers(false);
}

function testFuzzLock(uint256 amount, uint256 duration) public {
amount = 1 + (amount % 1_000_000_000);
duration = 1 + (duration % 365 days);
vm.prank(alice);
uint256 id = locker.lock(amount, duration);
assertEq(token.balanceOf(address(locker)), amount);
assertEq(token.balanceOf(feeRecipient), locker.FEE());
vm.warp(block.timestamp + duration);
vm.prank(alice);
locker.withdraw(id);
assertEq(token.balanceOf(alice), START_BALANCE - locker.FEE());
}

function testEdge() public {
vm.prank(alice);
uint256 id = locker.lock(1, 1);
vm.prank(alice);
locker.extend(id, 1);
(,, uint256 unlockTime,) = locker.locks(id);
assertEq(unlockTime, block.timestamp + 2);
vm.warp(unlockTime - 1);
vm.prank(alice);
vm.expectRevert(BaseLocker.TooEarly.selector);
locker.withdraw(id);
vm.warp(unlockTime);
vm.prank(alice);
locker.withdraw(id);
assertEq(token.balanceOf(alice), START_BALANCE - locker.FEE());
}

function testCtorRevert() public {
vm.expectRevert(BaseLocker.BadInput.selector);
new BaseLocker(address(0), feeRecipient);
vm.expectRevert(BaseLocker.BadInput.selector);
new BaseLocker(address(token), address(0));
}
}
