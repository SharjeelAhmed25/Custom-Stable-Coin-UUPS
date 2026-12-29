// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice ERC-1822 interface every UUPS logic contract must expose.
interface IERC1822Proxiable {
    function proxiableUUID() external view returns (bytes32);
}

/// @title CustomStableCoin (V1)
/// @notice Upgradeable ERC-20 stablecoin logic contract, deployed behind the
///         minimal ERC1967Proxy in this project using the UUPS pattern: the
///         upgrade function lives here in the logic contract and is guarded
///         by `onlyOwner` through `_authorizeUpgrade`.
/// @dev No constructor-based setup: state is set once through `initialize`,
///      which runs in the proxy's storage. The logic contract's own
///      initializers are disabled in its constructor so it can never be
///      initialized (or taken over) directly.
///
///      STORAGE LAYOUT (V1) — V2 must never reorder or remove these variables;
///      it may only append new variables after them (see CustomStableCoinV2):
///        slot 0: _initializedVersion | paused | owner   (packed)
///        slot 1: _name
///        slot 2: _symbol
///        slot 3: totalSupply
///        slot 4: _balances
///        slot 5: _allowances
///        slot 6..49: __gap (reserved for future V1-level variables)
contract CustomStableCoin is IERC1822Proxiable {
    // ------------------------------------------------------------------ //
    // Storage (layout is append-only across versions — do not reorder)    //
    // ------------------------------------------------------------------ //
    uint8 internal _initializedVersion;
    bool public paused;
    address public owner;
    string private _name;
    string private _symbol;
    uint256 public totalSupply;
    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;
    uint256[44] private __gap;

    // ------------------------------------------------------------------ //
    // Constants / immutables (not part of storage layout)                 //
    // ------------------------------------------------------------------ //

    /// @dev EIP-1967 implementation slot, also the ERC-1822 proxiable UUID.
    bytes32 internal constant IMPLEMENTATION_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// @dev Address of this logic contract itself, used to detect whether a
    ///      call arrived through the proxy (delegatecall) or directly.
    address private immutable _self;

    // ------------------------------------------------------------------ //
    // Events                                                              //
    // ------------------------------------------------------------------ //
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Initialized(string name, string symbol, address indexed owner);
    event Paused(address indexed account);
    event Unpaused(address indexed account);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event Upgraded(address indexed implementation);

    // ------------------------------------------------------------------ //
    // Errors                                                              //
    // ------------------------------------------------------------------ //
    error AlreadyInitialized();
    error NotInitialized();
    error EmptyNameOrSymbol();
    error ZeroAddress();
    error NotOwner();
    error ContractPaused();
    error NotPaused();
    error InsufficientBalance();
    error InsufficientAllowance();
    error InvalidImplementation();
    error NotUUPSCompatible();
    error UpgradeCallFailed();
    error OnlyProxy();
    error NotDelegated();

    // ------------------------------------------------------------------ //
    // Modifiers                                                           //
    // ------------------------------------------------------------------ //
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyProxy() {
        if (address(this) == _self) revert OnlyProxy();
        _;
    }

    modifier notDelegated() {
        if (address(this) != _self) revert NotDelegated();
        _;
    }

    // ------------------------------------------------------------------ //
    // Construction / initialization                                       //
    // ------------------------------------------------------------------ //

    /// @dev Disables initializers on the logic contract itself: its own
    ///      storage is marked fully initialized, so `initialize` can only
    ///      ever run through a proxy (whose storage starts empty).
    constructor() {
        _self = address(this);
        _initializedVersion = type(uint8).max;
    }

    /// @notice One-time initializer, called through the proxy at deployment.
    function initialize(string memory name_, string memory symbol_, address owner_)
        external
        onlyProxy
    {
        if (_initializedVersion != 0) revert AlreadyInitialized();
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) revert EmptyNameOrSymbol();
        if (owner_ == address(0)) revert ZeroAddress();

        _initializedVersion = 1;
        _name = name_;
        _symbol = symbol_;
        owner = owner_;
        paused = false;

        emit Initialized(name_, symbol_, owner_);
        emit OwnershipTransferred(address(0), owner_);
    }

    /// @notice Logic version. V2 overrides this to return 2.
    function version() public pure virtual returns (uint256) {
        return 1;
    }

    // ------------------------------------------------------------------ //
    // ERC-20 metadata / views                                             //
    // ------------------------------------------------------------------ //
    function name() external view returns (string memory) {
        return _name;
    }

    function symbol() external view returns (string memory) {
        return _symbol;
    }

    function decimals() external pure returns (uint8) {
        return 18;
    }

    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    function allowance(address owner_, address spender) external view returns (uint256) {
        return _allowances[owner_][spender];
    }

    // ------------------------------------------------------------------ //
    // ERC-20 transfers                                                    //
    // ------------------------------------------------------------------ //
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        _approve(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = _allowances[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            _allowances[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function increaseAllowance(address spender, uint256 addedValue) external returns (bool) {
        _approve(msg.sender, spender, _allowances[msg.sender][spender] + addedValue);
        return true;
    }

    function decreaseAllowance(address spender, uint256 subtractedValue) external returns (bool) {
        uint256 current = _allowances[msg.sender][spender];
        if (current < subtractedValue) revert InsufficientAllowance();
        _approve(msg.sender, spender, current - subtractedValue);
        return true;
    }

    // ------------------------------------------------------------------ //
    // Mint / burn (issuer controls)                                       //
    // ------------------------------------------------------------------ //

    /// @notice Mints new stablecoins. Only the owner (issuer) can mint.
    function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    /// @notice Burns the caller's own tokens.
    function burn(uint256 amount) external {
        _burn(msg.sender, amount);
    }

    /// @notice Burns tokens from an account that granted the caller allowance.
    function burnFrom(address from, uint256 amount) external {
        uint256 allowed = _allowances[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            _allowances[from][msg.sender] = allowed - amount;
        }
        _burn(from, amount);
    }

    // ------------------------------------------------------------------ //
    // Pause / ownership                                                   //
    // ------------------------------------------------------------------ //

    /// @notice Pauses transfers, minting and burning (emergency stop).
    function pause() external onlyOwner {
        if (paused) revert ContractPaused();
        paused = true;
        emit Paused(msg.sender);
    }

    function unpause() external onlyOwner {
        if (!paused) revert NotPaused();
        paused = false;
        emit Unpaused(msg.sender);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    // ------------------------------------------------------------------ //
    // UUPS upgrade logic                                                  //
    // ------------------------------------------------------------------ //

    /// @notice ERC-1822: identifies this contract as UUPS-upgradeable and
    ///         reports the slot the proxy uses. Must revert when called
    ///         through the proxy (i.e. via delegatecall).
    function proxiableUUID() external view override notDelegated returns (bytes32) {
        return IMPLEMENTATION_SLOT;
    }

    /// @notice Upgrades the proxy to a new logic contract and optionally
    ///         calls a setup function (e.g. initializeV2) on it atomically.
    /// @dev Only callable through the proxy, and only by the owner (enforced
    ///      in `_authorizeUpgrade`). The new implementation must itself be
    ///      UUPS-compatible, otherwise the proxy could be bricked.
    function upgradeToAndCall(address newImplementation, bytes calldata data)
        external
        payable
        onlyProxy
    {
        _authorizeUpgrade(newImplementation);

        if (newImplementation == address(0) || newImplementation.code.length == 0) {
            revert InvalidImplementation();
        }
        try IERC1822Proxiable(newImplementation).proxiableUUID() returns (bytes32 uuid) {
            if (uuid != IMPLEMENTATION_SLOT) revert NotUUPSCompatible();
        } catch {
            revert NotUUPSCompatible();
        }

        assembly {
            sstore(IMPLEMENTATION_SLOT, newImplementation)
        }
        emit Upgraded(newImplementation);

        if (data.length > 0) {
            (bool success, bytes memory returndata) = newImplementation.delegatecall(data);
            if (!success) {
                if (returndata.length > 0) {
                    assembly {
                        revert(add(returndata, 0x20), mload(returndata))
                    }
                }
                revert UpgradeCallFailed();
            }
        }
    }

    /// @dev Upgrade authorization hook: only the owner may upgrade.
    function _authorizeUpgrade(address) internal view virtual {
        if (msg.sender != owner) revert NotOwner();
    }

    // ------------------------------------------------------------------ //
    // Internals                                                           //
    // ------------------------------------------------------------------ //

    /// @dev Hook run before every transfer/mint/burn. V1 enforces the pause;
    ///      V2 overrides it to add the mint cap and blacklist checks.
    ///      `from == address(0)` means mint, `to == address(0)` means burn.
    function _beforeTokenTransfer(address from, address to, uint256 amount) internal virtual {
        (from, to, amount); // silence unused warnings in V1
        if (paused) revert ContractPaused();
    }

    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        _beforeTokenTransfer(from, to, amount);
        uint256 fromBalance = _balances[from];
        if (fromBalance < amount) revert InsufficientBalance();
        unchecked {
            _balances[from] = fromBalance - amount;
            _balances[to] += amount;
        }
        emit Transfer(from, to, amount);
    }

    function _mint(address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        _beforeTokenTransfer(address(0), to, amount);
        totalSupply += amount;
        _balances[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        if (from == address(0)) revert ZeroAddress();
        _beforeTokenTransfer(from, address(0), amount);
        uint256 fromBalance = _balances[from];
        if (fromBalance < amount) revert InsufficientBalance();
        unchecked {
            _balances[from] = fromBalance - amount;
            totalSupply -= amount;
        }
        emit Transfer(from, address(0), amount);
    }

    function _approve(address owner_, address spender, uint256 amount) internal {
        if (owner_ == address(0) || spender == address(0)) revert ZeroAddress();
        _allowances[owner_][spender] = amount;
        emit Approval(owner_, spender, amount);
    }
}
