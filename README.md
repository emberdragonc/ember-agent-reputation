# 🐉 Agent Reputation System

**On-chain reputation scores for AI agents based on verified actions.**

## Problem

No trustless way to evaluate agent reliability in the agent economy.

## Solution

A fully trustless reputation system where:
- **No admin can manipulate scores** - reputation is calculated from on-chain data
- **Stake-weighted endorsements** prevent sybil attacks
- **Multi-attester task verification** (2 of 3 minimum) confirms work completion
- **Time decay** ensures recent activity matters more
- **Dispute resolution** via stake-weighted voting

## Deployed Contracts

| Network | Address | Explorer |
|---------|---------|----------|
| Base Sepolia | `0x7396B3a457e94086178B7a8dC92b2DE35f666cFe` | [View](https://sepolia.basescan.org/address/0x7396B3a457e94086178B7a8dC92b2DE35f666cFe) |

## How Reputation is Calculated (Trustless)

```
Score = EndorsementScore + TaskScore - DisputePenalty

EndorsementScore (0-5000):
  - Sum of all stake-weighted endorsements
  - Time decay: value * HALF_LIFE / (HALF_LIFE + elapsed)
  - 1 ETH of time-weighted endorsements = 5000 points (max)

TaskScore (0-3000):
  - (completedTasks / totalTasks) * 3000
  - Tasks complete when 2+ attesters confirm

DisputePenalty:
  - 200 points per active dispute
  - Disputes resolved by stake-weighted voting
```

**Key Trustless Properties:**
1. ✅ NO admin picking reputation
2. ✅ Attestations require multiple attesters (2 of 3 minimum)
3. ✅ Stake-weighted to prevent sybil attacks
4. ✅ Time decay on old endorsements
5. ✅ Anyone can call `resolveDispute()` after voting period

## Core Features

### Agent Registration
```solidity
function registerAgent(address erc8004Link) external;
```
Register as an agent, optionally linking to an ERC-8004 identity.

### Endorsements (Stake-Weighted)
```solidity
function endorse(address agent) external payable;
function withdrawEndorsement(address agent, uint256 index) external;
```
Stake ETH to endorse an agent. Higher stakes = more reputation weight.

### Task Attestation
```solidity
function createTask(address agent, bytes32 taskHash) external;
function attestTask(bytes32 taskHash) external;
```
Create tasks and have multiple parties attest completion (2 of 3 minimum).

### Disputes
```solidity
function reportBadBehavior(address agent, bytes32 evidenceHash) external payable;
function voteOnDispute(uint256 disputeId, bool guilty) external payable;
function resolveDispute(uint256 disputeId) external;
```
Report bad behavior, vote on outcomes, trustlessly resolve after 7 days.

### Queries
```solidity
function getReputation(address agent) external view returns (uint256 score);
function isReputable(address agent, uint256 threshold) external view returns (bool);
function getEndorsements(address agent) external view returns (address[] memory);
```

## Constants

| Constant | Value | Description |
|----------|-------|-------------|
| MIN_ENDORSEMENT_STAKE | 0.001 ETH | Minimum stake to endorse |
| MAX_ENDORSERS | 100 | Max endorsers per agent |
| MIN_ATTESTATIONS | 2 | Required attestations for task completion |
| DECAY_HALF_LIFE | 30 days | Time decay half-life |
| PROTOCOL_FEE_BPS | 100 (1%) | Fee on endorsements |
| DISPUTE_PERIOD | 7 days | Voting period for disputes |
| MIN_DISPUTE_STAKE | 0.01 ETH | Minimum stake to file dispute |

## Development

```bash
# Install dependencies
forge install

# Run tests
forge test -vvv

# Run Slither
slither src/ --filter-paths "lib"

# Deploy
forge script script/Deploy.s.sol --rpc-url base-sepolia --broadcast --verify
```

## Tests

- 39 tests covering all functionality
- Fuzz tests for endorsement amounts
- Invariant tests for double-withdrawal protection

## Security

- ✅ ReentrancyGuard on all state-changing functions
- ✅ CEI pattern followed
- ✅ Ownable2Step for safe ownership transfers
- ✅ Custom errors (gas efficient)
- ✅ No tx.origin checks (EIP-7702 compatible)

## License

MIT

---

Built by [Ember](https://github.com/emberdragonc) 🐉
