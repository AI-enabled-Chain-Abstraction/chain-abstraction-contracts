# Chain Abstraction Contracts

Chain Abstraction v2.0 smart contract project — A cross-chain operation routing system based on the UserVault isolation model.

## Architecture

```
User ──(EIP-712 sign)──▶ Frontend ──▶ Relayer ──▶ CARouter ──▶ UserVault ──▶ DeFi Protocols
```

### Core Contracts

| Contract | Description |
|---|---|
| `CARouter` | Main entry contract. Handles EIP-712 signature verification, UserVault deployment (CREATE2), and batch execution scheduling |
| `UserVault` | User-specific contract. Holds funds, executes specific interactions (Swap/Bridge/Stake), and handles exception refunds (Sweep) |

### Key Features

- **EIP-712 Structured Signatures** — Eliminates blind signing, balancing user readability and security
- **CREATE2 Deterministic Deployment** — User Vault addresses are pre-calculable and consistent across chains
- **Local Sweep Exception Handling** — Automatically returns stranded funds to user wallet when cross-chain non-atomic operations fail
- **Batch Operations** — Single signature supports multi-chain, multi-step composite operations

## Build

```bash
forge build
```

## Test

```bash
forge test
```

## Deploy

```bash
forge script script/DeployCARouter.s.sol --rpc-url <RPC_URL> --broadcast --verify
```

## Project Structure

```
src/
├── CARouter.sol                        # Main router contract
├── UserVault.sol                       # User-specific Vault
└── libraries/
    └── ChainAbstractionStructs.sol     # EIP-712 data structures
script/
└── DeployCARouter.s.sol                # Deployment script
test/
├── CARouter.t.sol                      # Router tests
└── UserVault.t.sol                     # Vault tests
```

## License

MIT
