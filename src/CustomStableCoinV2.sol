// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CustomStableCoin} from "./CustomStableCoin.sol";

/// @title CustomStableCoinV2
/// @notice V2 of the upgradeable stablecoin. Adds two issuer controls on top
///         of V1:
///           1. A mint cap — total supply can never exceed `mintCap`.
///           2. A blacklist/freeze list — blacklisted accounts cannot send,
///              receive or be minted tokens (compliance freeze).
/// @dev STORAGE LAYOUT SAFETY: this contract inherits CustomStableCoin, so
///      every V1 variable keeps its exact original slot. The new variables
///      below are APPENDED after all V1 storage (including V1's __gap) and
///      nothing is reordered, renamed in a layout-affecting way, or removed.
///      That is what lets the proxy upgrade from V1 to V2 while preserving
///      balances, allowances, total supply, name, symbol and owner.
contract CustomStableCoinV2 is CustomStableCoin {
    // ------------------------------------------------------------------ //
    // New V2 storage (appended after V1 storage — append-only)            //
    // ------------------------------------------------------------------ //

    /// @notice Maximum total supply. 0 means "not set yet" (no cap) until
    ///         `initializeV2` runs; after that it is always > 0.
    uint256 public mintCap;

    /// @notice Frozen accounts: cannot send, receive or be minted tokens.
    mapping(address => bool) public blacklisted;

    /// @dev Reserved space for future V2-level variables.
    uint256[48] private __gapV2;

    // ------------------------------------------------------------------ //
    // Events / errors                                                     //
    // ------------------------------------------------------------------ //
    event MintCapUpdated(uint256 previousCap, uint256 newCap);
    event Blacklisted(address indexed account);
    event Unblacklisted(address indexed account);
    event InitializedV2(uint256 mintCap);

    error CapBelowTotalSupply();
    error MintCapExceeded();
    error AccountBlacklisted(address account);
    error CannotBlacklistOwner();

    // ------------------------------------------------------------------ //
    // V2 initialization (reinitializer)                                   //
    // ------------------------------------------------------------------ //

    /// @notice One-time V2 setup, normally called atomically through
    ///         `upgradeToAndCall(newImpl, abi.encodeCall(initializeV2, (cap)))`.
    /// @dev Acts as a reinitializer: it can only run once, after V1's
    ///      `initialize` (version 1 -> 2), and only through the proxy.
    function initializeV2(uint256 mintCap_) external onlyProxy onlyOwner {
        if (_initializedVersion != 1) revert AlreadyInitialized();
        if (mintCap_ == 0 || mintCap_ < totalSupply) revert CapBelowTotalSupply();

        _initializedVersion = 2;
        mintCap = mintCap_;

        emit InitializedV2(mintCap_);
        emit MintCapUpdated(0, mintCap_);
    }

    /// @notice Logic version after the upgrade.
    function version() public pure override returns (uint256) {
        return 2;
    }

    // ------------------------------------------------------------------ //
    // Mint cap                                                            //
    // ------------------------------------------------------------------ //

    /// @notice Updates the mint cap. It can never be set below the current
    ///         total supply (already-issued tokens stay valid).
    function setMintCap(uint256 newCap) external onlyOwner {
        if (newCap == 0 || newCap < totalSupply) revert CapBelowTotalSupply();
        emit MintCapUpdated(mintCap, newCap);
        mintCap = newCap;
    }

    /// @notice How many more tokens can still be minted under the cap.
    function remainingMintable() external view returns (uint256) {
        if (mintCap == 0) return type(uint256).max;
        return mintCap > totalSupply ? mintCap - totalSupply : 0;
    }

    // ------------------------------------------------------------------ //
    // Blacklist / freeze                                                  //
    // ------------------------------------------------------------------ //

    /// @notice Freezes an account: it can no longer send, receive or be
    ///         minted tokens. The owner itself cannot be blacklisted.
    function blacklist(address account) external onlyOwner {
        if (account == address(0)) revert ZeroAddress();
        if (account == owner) revert CannotBlacklistOwner();
        blacklisted[account] = true;
        emit Blacklisted(account);
    }

    function unblacklist(address account) external onlyOwner {
        if (account == address(0)) revert ZeroAddress();
        blacklisted[account] = false;
        emit Unblacklisted(account);
    }

    // ------------------------------------------------------------------ //
    // Transfer hook: pause (V1) + blacklist + mint cap (V2)               //
    // ------------------------------------------------------------------ //
    function _beforeTokenTransfer(address from, address to, uint256 amount) internal override {
        super._beforeTokenTransfer(from, to, amount); // pause check from V1

        if (from != address(0) && blacklisted[from]) revert AccountBlacklisted(from);
        if (to != address(0) && blacklisted[to]) revert AccountBlacklisted(to);

        // Minting (from == address(0)) must respect the cap once it is set.
        if (from == address(0) && mintCap != 0 && totalSupply + amount > mintCap) {
            revert MintCapExceeded();
        }
    }
}
