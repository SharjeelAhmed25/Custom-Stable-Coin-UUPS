# Custom Stable Coin UUPS

**Technologies Used:** Solidity, Foundry (Forge), forge-std

## Project Description

An upgradeable ERC-20 stablecoin built with the UUPS (Universal Upgradeable Proxy Standard) pattern, implemented from scratch without OpenZeppelin. The token logic (`CustomStableCoin`, V1) runs behind a minimal self-contained ERC-1967 proxy (`ERC1967Proxy`) that stores the implementation address in the standard EIP-1967 slot and forwards every call with `delegatecall`, so all state (balances, allowances, total supply, name, owner) lives in the proxy. Because it is UUPS, the upgrade function (`upgradeToAndCall`) lives in the logic contract itself and is authorized only for the owner via `_authorizeUpgrade`, with an ERC-1822 `proxiableUUID` check so the proxy can never be pointed at a non-UUPS contract. Initialization is manual: `initialize(name, symbol, owner)` runs once through the proxy, and the logic contract's own initializers are disabled in its constructor so it cannot be taken over directly. V1 provides owner-only minting, burning (`burn` / `burnFrom`), pause/unpause, and full ERC-20 transfers and allowances. `CustomStableCoinV2` then upgrades the same proxy in place — inheriting V1 so the storage layout is preserved exactly, with new variables appended only — and adds a mint cap and a blacklist/freeze list: blacklisted accounts cannot send, receive, or be minted tokens, and total supply can never exceed the cap. Upgrading preserves all balances, allowances, supply, and metadata while `version()` changes from 1 to 2.

## Key Features

- Minimal self-contained ERC-1967 proxy (standard implementation slot, `delegatecall` fallback with revert bubbling) — no OpenZeppelin dependency
- UUPS upgrade logic in the implementation: `upgradeToAndCall`, owner-only `_authorizeUpgrade`, ERC-1822 `proxiableUUID` compatibility check
- Manual one-time initializer `initialize(name, symbol, owner)` via the proxy; logic contract initializers disabled in its constructor (`onlyProxy` / `notDelegated` guards)
- Full ERC-20: `transfer`, `approve`, `transferFrom`, `increaseAllowance`, `decreaseAllowance`, 18 decimals
- Issuer controls: owner-only `mint`, `burn` / `burnFrom`, `pause` / `unpause` blocking transfers, minting and burning, `transferOwnership`
- V2 upgrade (`CustomStableCoinV2`) with storage-layout-safe append-only variables (V1 slots 0–49 incl. `__gap`; V2 appends `mintCap` at slot 50, `blacklisted` at slot 51)
- V2 mint cap: `initializeV2(cap)` reinitializer, `setMintCap` (never below current supply), `remainingMintable()`
- V2 blacklist/freeze: blacklisted accounts cannot send, receive, or be minted tokens; owner cannot be blacklisted; unblacklisting restores access
- `version()` reports the live logic version (1 → 2 after upgrade)

## Project Structure

```
custom-stable-coin-uups-assignment/
├── foundry.toml
├── src/
│   ├── ERC1967Proxy.sol        # Minimal ERC-1967 proxy (UUPS)
│   ├── CustomStableCoin.sol    # V1 logic: ERC-20 + mint/burn/pause + UUPS upgrade
│   └── CustomStableCoinV2.sol  # V2 logic: + mint cap + blacklist (append-only storage)
├── test/
│   └── CustomStableCoin.t.sol  # 16 Foundry tests
└── script/
    └── Deploy.s.sol            # Deploys V1 + proxy and initializes atomically
```

## Testing

Tested with Foundry. All 16 tests passed, covering one-time initialization and disabled logic-contract initializers, owner-only minting, transfers, approve/transferFrom allowances, insufficient balance/allowance reverts, pause blocking transfers and minting until unpaused, burn and burnFrom, UUPS upgrade to V2 preserving balances/allowances/total supply/name/symbol/owner with `version()` changing 1 → 2, owner-only upgrade authorization, rejection of non-UUPS implementations, V2 mint cap enforcement (including burning freeing up cap room), `initializeV2` running only once with cap validation, V2 blacklist blocking send/receive/mint and unblacklisting restoring access, and pause still working after the upgrade.

## How to Run

```bash
# Install dependencies (forge-std)
forge install

# Build
forge build

# Run tests
forge test -vv

# Deploy (V1 behind the proxy, initialized in the same transaction)
forge script script/Deploy.s.sol --rpc-url <RPC_URL> --broadcast
```

To upgrade a deployed proxy to V2, deploy `CustomStableCoinV2` and call, as the owner:

```solidity
token.upgradeToAndCall(
    address(v2),
    abi.encodeCall(CustomStableCoinV2.initializeV2, (mintCap))
);
```
