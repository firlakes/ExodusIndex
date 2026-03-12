# ExodusIndex

A synthetic asset protocol on Stacks that tracks a climate displacement index. Users deposit STX as collateral to mint synthetic index tokens representing climate-driven displacement events worldwide. The protocol enforces collateralization ratios, supports liquidations, and accepts on-chain displacement data from authorized contributors.

---

## Features

- Collateralized synthetic token minting backed by STX
- Over-collateralization enforcement at 150% minimum ratio
- Liquidation mechanism triggered at 120% collateralization with penalty distribution
- On-chain displacement region data submission by authorized contributors
- Oracle-based index price feeds with staleness protection
- Per-user mint cooldown to prevent flash-minting abuse
- 0.30% protocol fee on minting and redemption forwarded to a configurable treasury
- Emergency freeze and withdrawal controls for the contract owner
- Maximum token supply cap of 1,000,000 tokens (with 6-decimal precision)

---

## Contract Functions

### Initialization

#### `initialize`
| Parameter | Type | Description |
|---|---|---|
| `initial-price` | `uint` | Starting index price in uSTX per token (6 decimals) |
| `treasury` | `principal` | Address to receive protocol fees |

Sets the initial index price, treasury address, and marks the contract as ready. Registers the deployer as the default oracle and data contributor. Can only be called once by the contract owner.

---

### Oracle and Data Functions

#### `update-index-price`
| Parameter | Type | Description |
|---|---|---|
| `new-price` | `uint` | New index price in uSTX (6 decimals) |

Updates the index price. Caller must be a whitelisted oracle. Rejected if the index is frozen or the price is zero.

#### `submit-region-data`
| Parameter | Type | Description |
|---|---|---|
| `region-id` | `uint` | Unique identifier for the displacement region |
| `region-name` | `string-ascii 64` | Human-readable region name |
| `displacement-score` | `uint` | Score from 0 to 1,000,000 representing displacement severity |
| `population-affected` | `uint` | Estimated number of people displaced |

Records displacement data for a region. Caller must be an authorized data contributor. Also updates the aggregate displacement score and region count.

---

### Collateral and Token Operations

#### `mint-tokens`
| Parameter | Type | Description |
|---|---|---|
| `collateral-amount` | `uint` | uSTX to deposit as collateral |
| `tokens-to-mint` | `uint` | Number of synthetic index tokens to mint |

Deposits STX collateral and mints synthetic tokens. Enforces the 150% minimum collateralization ratio, oracle freshness, mint cooldown, and max supply cap. A 0.30% fee on the collateral is forwarded to the treasury. Returns the number of tokens minted, fee paid, and resulting collateralization ratio.

#### `redeem-tokens`
| Parameter | Type | Description |
|---|---|---|
| `tokens-to-burn` | `uint` | Number of synthetic tokens to burn |

Burns synthetic tokens and returns proportional collateral minus a 0.30% fee. If the position is fully closed it is deleted; otherwise the remaining position must still meet the 150% minimum collateralization ratio.

#### `add-collateral`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Additional uSTX to deposit |

Deposits extra STX into an existing position without minting new tokens. Useful for improving collateralization ratio to avoid liquidation.

#### `transfer`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Number of tokens to transfer |
| `sender` | `principal` | Sending address (must match `tx-sender`) |
| `recipient` | `principal` | Receiving address |

Transfers synthetic index tokens between accounts. Does not affect collateral positions.

---

### Liquidation

#### `liquidate`
| Parameter | Type | Description |
|---|---|---|
| `account` | `principal` | Address of the undercollateralized position to liquidate |
| `tokens-to-liquidate` | `uint` | Number of tokens to burn from the liquidator's balance |

Liquidates a position whose collateralization ratio has fallen below 120%. The liquidator provides tokens and receives seized collateral plus a 10% penalty bonus. Half of the penalty goes to the treasury. Returns the tokens liquidated, collateral seized, liquidator reward, and treasury fee.

---

### Admin and Governance

#### `set-oracle`
| Parameter | Type | Description |
|---|---|---|
| `oracle` | `principal` | Address to whitelist or de-list |
| `authorized` | `bool` | `true` to whitelist, `false` to remove |

Grants or revokes oracle price-update privileges. Owner only.

#### `set-contributor`
| Parameter | Type | Description |
|---|---|---|
| `contributor` | `principal` | Address to authorize or deauthorize |
| `authorized` | `bool` | `true` to authorize, `false` to remove |

Grants or revokes displacement data submission privileges. Owner only.

#### `set-freeze`
| Parameter | Type | Description |
|---|---|---|
| `frozen` | `bool` | `true` to freeze all minting, redemption, and price updates |

Emergency pause for the protocol. Owner only.

#### `set-treasury`
| Parameter | Type | Description |
|---|---|---|
| `new-treasury` | `principal` | New fee recipient address |

Updates the address that receives protocol fees. Owner only.

#### `emergency-withdraw`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | uSTX amount to withdraw |
| `recipient` | `principal` | Destination address |

Withdraws STX from the contract. Only callable by the owner and only when the index is frozen.

---

### Read-Only Functions

| Function | Returns |
|---|---|
| `get-index-price` | Current price, block, freshness, displacement score, region count |
| `get-balance (account)` | Token balance for the given principal |
| `get-total-supply` | Total synthetic tokens in circulation |
| `get-position (account)` | Collateral amount, tokens minted, last mint block, entry price |
| `get-user-collat-ratio (account)` | Collateralization ratio in basis points |
| `is-liquidatable (account)` | Whether the position is below the liquidation threshold |
| `get-region (region-id)` | Region name, displacement score, population, block, reporter |
| `get-protocol-stats` | Total supply, collateral, fees, freeze status, price, oracle freshness |
| `is-oracle (account)` | Whether the address is a whitelisted oracle |
| `is-contributor (account)` | Whether the address is an authorized data contributor |

---

## Error Codes

| Code | Constant | Meaning |
|---|---|---|
| u100 | `ERR-NOT-AUTHORIZED` | Caller lacks required permissions |
| u101 | `ERR-INVALID-AMOUNT` | Amount is zero or out of valid range |
| u102 | `ERR-INSUFFICIENT-BALANCE` | Caller does not hold enough tokens |
| u103 | `ERR-INSUFFICIENT-COLLAT` | Contract does not hold enough collateral for the operation |
| u104 | `ERR-POSITION-NOT-FOUND` | No position exists for the given account |
| u105 | `ERR-INDEX-FROZEN` | Protocol is paused |
| u106 | `ERR-ORACLE-STALE` | Price data is older than 144 blocks (~24 hours) |
| u107 | `ERR-BELOW-MIN-COLLAT` | Resulting position would fall below 150% collateralization |
| u108 | `ERR-ALREADY-INITIALIZED` | Contract has already been initialized |
| u109 | `ERR-NOT-INITIALIZED` | Contract has not been initialized yet |
| u110 | `ERR-LIQUIDATION-NOT-DUE` | Position is not below the liquidation threshold |
| u111 | `ERR-ZERO-PRICE` | Price cannot be zero |
| u112 | `ERR-COOLDOWN-ACTIVE` | Fewer than 6 blocks have passed since the last mint |
| u113 | `ERR-MAX-SUPPLY-REACHED` | Mint would exceed the 1,000,000 token cap |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org) 18+ (optional, for test scripts)

### Setup

```bash
# Install Clarinet via Homebrew (macOS/Linux)
brew install clarinet

# Or via the installer script
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin

# Verify installation
clarinet --version
```

### Project Initialization

```bash
# Create a new Clarinet project
clarinet new exodus-index
cd exodus-index

# Place the contract file
cp ExodusIndex.clar contracts/exodus-index.clar
```

Update `Clarinet.toml` to register the contract:

```toml
[contracts.exodus-index]
path = "contracts/exodus-index.clar"
clarity_version = 3
epoch = "3.0"
```

### Running Tests

```bash
# Check contract syntax
clarinet check

# Open an interactive console
clarinet console

# Run the test suite
clarinet test
```

---

## Deployment

### Local Devnet

```bash
# Start a local Stacks devnet
clarinet devnet start
```

Once devnet is running, deploy and initialize via the Clarinet console or a deployment script:

```bash
clarinet console
```

```clarity
;; Deploy is handled automatically by Clarinet in devnet.
;; Initialize the contract with an initial price and treasury address.
(contract-call? .exodus-index initialize u1000000 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

### Testnet Deployment

```bash
# Generate a deployment plan
clarinet deployments generate --testnet

# Deploy to testnet
clarinet deployments apply --testnet
```

After deployment, call `initialize` with your desired starting price and treasury principal before any user interactions are possible.

### Mainnet Deployment

```bash
# Generate a mainnet deployment plan
clarinet deployments generate --mainnet

# Review the generated plan in deployments/default.mainnet-plan.yaml
# Apply after thorough review and audit
clarinet deployments apply --mainnet
```

> Before mainnet deployment, ensure the contract has been audited, an oracle address is ready to submit live price data, and the treasury address is a secured multisig or controlled wallet.

---

## Protocol Parameters

| Parameter | Value | Description |
|---|---|---|
| Minimum collateralization | 150% (15000 bps) | Floor ratio to open or maintain a position |
| Liquidation threshold | 120% (12000 bps) | Ratio below which a position is liquidatable |
| Liquidation penalty | 10% (1000 bps) | Bonus collateral seized above token value |
| Protocol fee | 0.30% (30 bps) | Fee on collateral at mint and redemption |
| Max token supply | 1,000,000 tokens | Hard cap including 6 decimals of precision |
| Oracle staleness window | 144 blocks (~24 hours) | Maximum age of acceptable price data |
| Mint cooldown | 6 blocks (~1 hour) | Minimum blocks between mints per user |
| Precision | 1,000,000 | Decimal precision factor for price calculations |

---

## License

MIT