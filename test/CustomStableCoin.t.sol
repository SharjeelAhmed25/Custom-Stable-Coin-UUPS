// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "../src/ERC1967Proxy.sol";
import {CustomStableCoin} from "../src/CustomStableCoin.sol";
import {CustomStableCoinV2} from "../src/CustomStableCoinV2.sol";

/// @dev A contract that is NOT UUPS-compatible (no proxiableUUID).
contract NotUUPS {
    function version() external pure returns (uint256) {
        return 99;
    }
}

contract CustomStableCoinTest is Test {
    CustomStableCoin internal implementation;
    ERC1967Proxy internal proxy;
    CustomStableCoin internal token; // V1 view of the proxy

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal attacker = makeAddr("attacker");

    uint256 internal constant CAP = 10_000 ether;

    function setUp() public {
        implementation = new CustomStableCoin();
        bytes memory initData =
            abi.encodeCall(CustomStableCoin.initialize, ("Custom USD", "cUSD", owner));
        proxy = new ERC1967Proxy(address(implementation), initData);
        token = CustomStableCoin(address(proxy));
    }

    /// @dev Upgrades the proxy to V2 (with initializeV2) and returns the V2 view.
    function _upgradeToV2(uint256 cap) internal returns (CustomStableCoinV2 tokenV2) {
        CustomStableCoinV2 v2 = new CustomStableCoinV2();
        vm.prank(owner);
        token.upgradeToAndCall(
            address(v2), abi.encodeCall(CustomStableCoinV2.initializeV2, (cap))
        );
        tokenV2 = CustomStableCoinV2(address(proxy));
    }

    // ------------------------------------------------------------------ //
    // Initialization                                                      //
    // ------------------------------------------------------------------ //

    function testInitializeSetsState() public view {
        assertEq(token.name(), "Custom USD");
        assertEq(token.symbol(), "cUSD");
        assertEq(token.decimals(), 18);
        assertEq(token.owner(), owner);
        assertEq(token.version(), 1);
        assertEq(token.totalSupply(), 0);
        assertFalse(token.paused());
        assertEq(proxy.implementation(), address(implementation));
    }

    function testCannotInitializeTwiceAndLogicIsDisabled() public {
        // Second initialize through the proxy reverts.
        vm.expectRevert(CustomStableCoin.AlreadyInitialized.selector);
        token.initialize("Evil USD", "eUSD", attacker);

        // The logic contract itself can never be initialized directly.
        vm.expectRevert(CustomStableCoin.OnlyProxy.selector);
        implementation.initialize("Evil USD", "eUSD", attacker);

        // State is untouched.
        assertEq(token.name(), "Custom USD");
        assertEq(token.owner(), owner);
    }

    // ------------------------------------------------------------------ //
    // Mint / transfer / allowance                                         //
    // ------------------------------------------------------------------ //

    function testOwnerCanMint() public {
        vm.prank(owner);
        token.mint(alice, 1_000 ether);

        assertEq(token.balanceOf(alice), 1_000 ether);
        assertEq(token.totalSupply(), 1_000 ether);
    }

    function testNonOwnerCannotMint() public {
        vm.prank(attacker);
        vm.expectRevert(CustomStableCoin.NotOwner.selector);
        token.mint(attacker, 1_000 ether);
        assertEq(token.totalSupply(), 0);
    }

    function testTransfer() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        vm.prank(alice);
        assertTrue(token.transfer(bob, 200 ether));

        assertEq(token.balanceOf(alice), 300 ether);
        assertEq(token.balanceOf(bob), 200 ether);
        assertEq(token.totalSupply(), 500 ether);
    }

    function testApproveAndTransferFrom() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        vm.prank(alice);
        assertTrue(token.approve(bob, 150 ether));
        assertEq(token.allowance(alice, bob), 150 ether);

        vm.prank(bob);
        assertTrue(token.transferFrom(alice, bob, 100 ether));

        assertEq(token.balanceOf(alice), 400 ether);
        assertEq(token.balanceOf(bob), 100 ether);
        assertEq(token.allowance(alice, bob), 50 ether);
    }

    function testInsufficientBalanceAndAllowanceRevert() public {
        vm.prank(owner);
        token.mint(alice, 100 ether);

        vm.prank(alice);
        vm.expectRevert(CustomStableCoin.InsufficientBalance.selector);
        token.transfer(bob, 101 ether);

        vm.prank(bob);
        vm.expectRevert(CustomStableCoin.InsufficientAllowance.selector);
        token.transferFrom(alice, bob, 1 ether);
    }

    // ------------------------------------------------------------------ //
    // Pause / burn                                                        //
    // ------------------------------------------------------------------ //

    function testPauseBlocksTransferAndMintUntilUnpaused() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        // Only the owner can pause.
        vm.prank(attacker);
        vm.expectRevert(CustomStableCoin.NotOwner.selector);
        token.pause();

        vm.prank(owner);
        token.pause();
        assertTrue(token.paused());

        vm.prank(alice);
        vm.expectRevert(CustomStableCoin.ContractPaused.selector);
        token.transfer(bob, 1 ether);

        vm.prank(owner);
        vm.expectRevert(CustomStableCoin.ContractPaused.selector);
        token.mint(alice, 1 ether);

        vm.prank(owner);
        token.unpause();
        assertFalse(token.paused());

        vm.prank(alice);
        assertTrue(token.transfer(bob, 100 ether));
        assertEq(token.balanceOf(bob), 100 ether);
    }

    function testBurnAndBurnFrom() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        vm.prank(alice);
        token.burn(200 ether);
        assertEq(token.balanceOf(alice), 300 ether);
        assertEq(token.totalSupply(), 300 ether);

        vm.prank(alice);
        token.approve(bob, 100 ether);
        vm.prank(bob);
        token.burnFrom(alice, 100 ether);

        assertEq(token.balanceOf(alice), 200 ether);
        assertEq(token.totalSupply(), 200 ether);
        assertEq(token.allowance(alice, bob), 0);
    }

    // ------------------------------------------------------------------ //
    // UUPS upgrade                                                        //
    // ------------------------------------------------------------------ //

    function testUpgradeToV2PreservesState() public {
        vm.prank(owner);
        token.mint(alice, 1_000 ether);
        vm.prank(alice);
        token.transfer(bob, 250 ether);
        vm.prank(alice);
        token.approve(bob, 123 ether);

        CustomStableCoinV2 tokenV2 = _upgradeToV2(CAP);

        // New logic is live...
        assertEq(tokenV2.version(), 2);
        assertEq(tokenV2.mintCap(), CAP);
        assertTrue(proxy.implementation() != address(implementation));

        // ...and all V1 state survived the upgrade (same proxy storage).
        assertEq(tokenV2.name(), "Custom USD");
        assertEq(tokenV2.symbol(), "cUSD");
        assertEq(tokenV2.owner(), owner);
        assertEq(tokenV2.totalSupply(), 1_000 ether);
        assertEq(tokenV2.balanceOf(alice), 750 ether);
        assertEq(tokenV2.balanceOf(bob), 250 ether);
        assertEq(tokenV2.allowance(alice, bob), 123 ether);

        // Token still works after the upgrade.
        vm.prank(bob);
        assertTrue(tokenV2.transfer(alice, 50 ether));
        assertEq(tokenV2.balanceOf(alice), 800 ether);
    }

    function testOnlyOwnerCanUpgrade() public {
        CustomStableCoinV2 v2 = new CustomStableCoinV2();

        vm.prank(attacker);
        vm.expectRevert(CustomStableCoin.NotOwner.selector);
        token.upgradeToAndCall(address(v2), "");

        assertEq(token.version(), 1);
        assertEq(proxy.implementation(), address(implementation));
    }

    function testUpgradeToNonUUPSImplementationReverts() public {
        NotUUPS bad = new NotUUPS();

        vm.prank(owner);
        vm.expectRevert(CustomStableCoin.NotUUPSCompatible.selector);
        token.upgradeToAndCall(address(bad), "");

        vm.prank(owner);
        vm.expectRevert(CustomStableCoin.InvalidImplementation.selector);
        token.upgradeToAndCall(address(0), "");

        assertEq(token.version(), 1);
    }

    // ------------------------------------------------------------------ //
    // V2: mint cap                                                        //
    // ------------------------------------------------------------------ //

    function testV2MintCapIsEnforced() public {
        vm.prank(owner);
        token.mint(alice, 1_000 ether);

        CustomStableCoinV2 tokenV2 = _upgradeToV2(1_500 ether);
        assertEq(tokenV2.remainingMintable(), 500 ether);

        // Minting up to the cap works.
        vm.prank(owner);
        tokenV2.mint(bob, 500 ether);
        assertEq(tokenV2.totalSupply(), 1_500 ether);
        assertEq(tokenV2.remainingMintable(), 0);

        // One wei over the cap reverts.
        vm.prank(owner);
        vm.expectRevert(CustomStableCoinV2.MintCapExceeded.selector);
        tokenV2.mint(bob, 1);

        // Burning frees up room under the cap again.
        vm.prank(bob);
        tokenV2.burn(100 ether);
        vm.prank(owner);
        tokenV2.mint(bob, 100 ether);
        assertEq(tokenV2.totalSupply(), 1_500 ether);
    }

    function testInitializeV2OnlyOnceAndCapValidation() public {
        vm.prank(owner);
        token.mint(alice, 1_000 ether);

        // Upgrade without initializeV2 data first.
        CustomStableCoinV2 v2 = new CustomStableCoinV2();
        vm.prank(owner);
        token.upgradeToAndCall(address(v2), "");
        CustomStableCoinV2 tokenV2 = CustomStableCoinV2(address(proxy));
        assertEq(tokenV2.version(), 2);

        // Cap below current supply is rejected...
        vm.prank(owner);
        vm.expectRevert(CustomStableCoinV2.CapBelowTotalSupply.selector);
        tokenV2.initializeV2(999 ether);

        // ...a valid cap works exactly once...
        vm.prank(owner);
        tokenV2.initializeV2(CAP);
        assertEq(tokenV2.mintCap(), CAP);

        vm.prank(owner);
        vm.expectRevert(CustomStableCoin.AlreadyInitialized.selector);
        tokenV2.initializeV2(CAP);

        // ...and the cap can be raised but never lowered below supply.
        vm.prank(owner);
        tokenV2.setMintCap(20_000 ether);
        assertEq(tokenV2.mintCap(), 20_000 ether);

        vm.prank(owner);
        vm.expectRevert(CustomStableCoinV2.CapBelowTotalSupply.selector);
        tokenV2.setMintCap(1 ether);
    }

    // ------------------------------------------------------------------ //
    // V2: blacklist / freeze                                              //
    // ------------------------------------------------------------------ //

    function testV2BlacklistBlocksSendReceiveAndMint() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        CustomStableCoinV2 tokenV2 = _upgradeToV2(CAP);

        // Only the owner can blacklist, and never the owner itself.
        vm.prank(attacker);
        vm.expectRevert(CustomStableCoin.NotOwner.selector);
        tokenV2.blacklist(alice);

        vm.prank(owner);
        vm.expectRevert(CustomStableCoinV2.CannotBlacklistOwner.selector);
        tokenV2.blacklist(owner);

        vm.prank(owner);
        tokenV2.blacklist(alice);
        assertTrue(tokenV2.blacklisted(alice));

        // Blacklisted account cannot send...
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(CustomStableCoinV2.AccountBlacklisted.selector, alice)
        );
        tokenV2.transfer(bob, 1 ether);

        // ...cannot receive...
        vm.prank(owner);
        tokenV2.mint(bob, 100 ether);
        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(CustomStableCoinV2.AccountBlacklisted.selector, alice)
        );
        tokenV2.transfer(alice, 1 ether);

        // ...and cannot be minted to.
        vm.prank(owner);
        vm.expectRevert(
            abi.encodeWithSelector(CustomStableCoinV2.AccountBlacklisted.selector, alice)
        );
        tokenV2.mint(alice, 1 ether);

        // Unblacklisting restores normal behaviour; funds were never lost.
        vm.prank(owner);
        tokenV2.unblacklist(alice);
        assertFalse(tokenV2.blacklisted(alice));

        vm.prank(alice);
        assertTrue(tokenV2.transfer(bob, 200 ether));
        assertEq(tokenV2.balanceOf(alice), 300 ether);
    }

    function testV2PauseStillWorksAfterUpgrade() public {
        vm.prank(owner);
        token.mint(alice, 500 ether);

        CustomStableCoinV2 tokenV2 = _upgradeToV2(CAP);

        vm.prank(owner);
        tokenV2.pause();

        vm.prank(alice);
        vm.expectRevert(CustomStableCoin.ContractPaused.selector);
        tokenV2.transfer(bob, 1 ether);

        vm.prank(owner);
        tokenV2.unpause();

        vm.prank(alice);
        assertTrue(tokenV2.transfer(bob, 100 ether));
        assertEq(tokenV2.balanceOf(bob), 100 ether);
    }
}
