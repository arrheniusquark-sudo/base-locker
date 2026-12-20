// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseLocker} from "../src/BaseLocker.sol";

interface Vm {
    function warp(uint256 newTimestamp) external;
    function prank(address msgSender) external;
    function startPrank(address msgSender) external;
    function stopPrank() external;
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

    MockERC20 internal usdc;
    MockERC20 internal token;
    BaseLocker internal locker;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    // Fee wallet from the deployment spec.
    address internal feeRecipient = 0xC52A58dd1b94c5d66347ab57760B493bE8598310;

    uint256 internal constant START_BALANCE = 1_000_000_000_000;
    uint256 internal constant AMOUNT = 100_000_000;

    function setUp() public {
        usdc = new MockERC20();
        token = new MockERC20();
        locker = new BaseLocker(address(usdc), feeRecipient);
        usdc.mint(alice, START_BALANCE);
        token.mint(alice, START_BALANCE);
        vm.startPrank(alice);
        usdc.approve(address(locker), type(uint256).max);
        token.approve(address(locker), type(uint256).max);
        vm.stopPrank();
    }

    function assertEq(uint256 a, uint256 b) internal pure {
        require(a == b, "assertEq failed");
    }

    function assertEq(address a, address b) internal pure {
        require(a == b, "assertEq failed");
    }

    function _lock(uint256 unlockTime) internal returns (uint256 id) {
        vm.prank(alice);
        id = locker.lock(address(token), AMOUNT, unlockTime);
    }

    function test_lockAndWithdraw() public {
        uint256 unlockTime = block.timestamp + 1 days;
        uint256 id = _lock(unlockTime);
        assertEq(id, 0);
        assertEq(locker.lockCount(), 1);
        assertEq(token.balanceOf(address(locker)), AMOUNT);
        assertEq(token.balanceOf(alice), START_BALANCE - AMOUNT);
        (address owner, address lockedToken, uint256 amount, uint256 storedUnlock, bool withdrawn) = locker.locks(id);
        assertEq(owner, alice);
        assertEq(lockedToken, address(token));
        assertEq(amount, AMOUNT);
        assertEq(storedUnlock, unlockTime);
        require(!withdrawn, "withdrawn too soon");
        vm.warp(unlockTime);
        vm.prank(alice);
        locker.withdraw(id);
        assertEq(token.balanceOf(alice), START_BALANCE);
        assertEq(token.balanceOf(address(locker)), 0);
    }

    function test_lockChargesFiveUsdcFee() public {
        _lock(block.timestamp + 1 days);
        assertEq(locker.FEE(), 5_000_000);
        assertEq(usdc.balanceOf(feeRecipient), 5_000_000);
        assertEq(usdc.balanceOf(alice), START_BALANCE - 5_000_000);
        // The fee is paid in USDC, not taken from the locked token.
        assertEq(token.balanceOf(feeRecipient), 0);
        assertEq(token.balanceOf(address(locker)), AMOUNT);
    }

    function test_withdrawTooEarlyReverts() public {
        uint256 id = _lock(block.timestamp + 1 days);
        vm.startPrank(alice);
        vm.expectRevert(BaseLocker.TooEarly.selector);
        locker.withdraw(id);
        vm.stopPrank();
        // A non-owner cannot withdraw even after maturity.
        vm.warp(block.timestamp + 2 days);
        vm.startPrank(bob);
        vm.expectRevert(BaseLocker.NotOwner.selector);
        locker.withdraw(id);
        vm.stopPrank();
    }

    function test_extend() public {
        uint256 unlockTime = block.timestamp + 1 days;
        uint256 newTime = unlockTime + 7 days;
        uint256 id = _lock(unlockTime);
        vm.prank(alice);
        locker.extend(id, newTime);
        (,,, uint256 storedUnlock,) = locker.locks(id);
        assertEq(storedUnlock, newTime);
        // Extending to an earlier or equal time reverts.
        vm.startPrank(alice);
        vm.expectRevert(BaseLocker.BadInput.selector);
        locker.extend(id, newTime);
        vm.stopPrank();
        // Still locked at the original unlock time.
        vm.warp(unlockTime);
        vm.startPrank(alice);
        vm.expectRevert(BaseLocker.TooEarly.selector);
        locker.withdraw(id);
        vm.stopPrank();
        vm.warp(newTime);
        vm.prank(alice);
        locker.withdraw(id);
        assertEq(token.balanceOf(alice), START_BALANCE);
    }

    function test_badInputReverts() public {
        vm.startPrank(alice);
        vm.expectRevert(BaseLocker.BadInput.selector);
        locker.lock(address(token), 0, block.timestamp + 1 days);
        vm.expectRevert(BaseLocker.BadInput.selector);
        locker.lock(address(0), AMOUNT, block.timestamp + 1 days);
        vm.expectRevert(BaseLocker.BadInput.selector);
        locker.lock(address(token), AMOUNT, block.timestamp);
        vm.stopPrank();
        assertEq(locker.lockCount(), 0);
        assertEq(usdc.balanceOf(feeRecipient), 0);
    }
}
