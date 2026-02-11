# 🗳️ Private Voting with ZK

🔐 Secure, anonymous voting on the Stacks blockchain using commit-reveal schemes

## 📋 Overview

This smart contract implements a privacy-preserving voting system that enables anonymous voting through cryptographic commitments. Voters submit encrypted commitments during a commit phase, then reveal their actual votes during a reveal phase, ensuring vote privacy until the final tally.

## ✨ Features

- 🔒 **Private Voting**: Commit-reveal scheme protects vote privacy
- ⏰ **Time-bounded Phases**: Separate commit and reveal periods
- 👥 **Access Control**: Eligible voter lists per poll
- 📊 **Transparent Tallying**: Public vote counts after finalization
- 🛡️ **Admin Controls**: Poll creation and emergency stop functionality
- 🎯 **Multiple Choice**: Support for up to 10 options per poll

## 🚀 Quick Start

### Creating a Poll

Only the contract owner can create polls:

```clarity
(contract-call? .private-voting-with-zk create-poll
    "Should we implement feature X?"
    (list "Yes" "No" "Need more info")
    u144  ;; 144 blocks for commit phase (~24 hours)
    u144  ;; 144 blocks for reveal phase (~24 hours)
    (list 'SP1ABC... 'SP2DEF... 'SP3GHI...)) ;; eligible voters
```

### 📝 Voting Process

#### Phase 1: Commit Vote 🔐
```clarity
;; Generate commitment locally: keccak256(vote_option + nonce + voter_address)
;; For vote option 1, nonce 12345, generate commitment hash
(contract-call? .private-voting-with-zk submit-commitment 
    u1  ;; poll-id
    0x1234567890abcdef...)  ;; commitment hash
```

#### Phase 2: Reveal Vote 🔓
```clarity
(contract-call? .private-voting-with-zk reveal-vote
    u1      ;; poll-id
    u1      ;; vote option (0-based index)
    u12345) ;; nonce used in commitment
```

### 📊 Getting Results

```clarity
;; Get poll information
(contract-call? .private-voting-with-zk get-poll u1)

;; Get final results (after finalization)
(contract-call? .private-voting-with-zk get-poll-results u1)

;; Check current phase
(contract-call? .private-voting-with-zk get-poll-phase u1)
```

## 🔧 Contract Functions

### 📋 Poll Management
- `create-poll` - Create a new poll with options and eligible voters
- `finalize-poll` - Finalize poll after reveal period ends
- `emergency-stop` - Emergency poll termination (owner only)

### 🗳️ Voting Functions
- `submit-commitment` - Submit encrypted vote commitment
- `reveal-vote` - Reveal actual vote with nonce
- `has-voted` - Check if address has submitted commitment
- `has-revealed` - Check if address has revealed vote

### 📊 Query Functions
- `get-poll` - Get poll details and metadata
- `get-poll-results` - Get final tallied results
- `get-poll-phase` - Get current phase (commit/reveal/finalized)
- `get-active-polls` - List all active polls
- `is-eligible-voter` - Check voter eligibility

## 🔐 Privacy Model

The contract uses a **commit-reveal scheme**:

1. **Commit Phase** 🔒: Voters submit `keccak256(vote_option + nonce + voter_address)`
2. **Reveal Phase** 🔓: Voters provide original `vote_option` and `nonce`  
3. **Verification** ✅: Contract verifies commitment matches revealed data
4. **Tallying** 📊: Only valid reveals are counted in final results

This ensures:
- ✅ Vote privacy during commit phase
- ✅ Verifiable reveals without exposing other votes
- ✅ Prevention of vote buying/coercion
- ✅ Transparent final tallies

## 🏗️ Development

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js for testing utilities

### Testing
```bash
clarinet test
```

### Deployment
```bash
clarinet deploy --testnet
```

## 📖 Example Usage

```clarity
;; 1. Create poll (owner only)
(contract-call? .private-voting-with-zk create-poll
    "Community Treasury Allocation"
    (list "Development" "Marketing" "Operations" "Hold")
    u288  ;; 2 day commit
    u288  ;; 2 day reveal  
    (list 'SP1... 'SP2... 'SP3...))

;; 2. Voters commit (during commit phase)
;; commitment = keccak256(2 + 54321 + SP1ABC...)
(contract-call? .private-voting-with-zk submit-commitment 
    u1 0xabcdef123...)

;; 3. Voters reveal (during reveal phase)  
(contract-call? .private-voting-with-zk reveal-vote u1 u2 u54321)

;; 4. Finalize poll (after reveal ends)
(contract-call? .private-voting-with-zk finalize-poll u1)

;; 5. View results
(contract-call? .private-voting-with-zk get-poll-results u1)
```

## 🛡️ Security Considerations

- 🔐 Commitments use cryptographic hashing for privacy
- ⏰ Time-bounded phases prevent manipulation  
- 👥 Eligible voter lists prevent unauthorized participation
- 🛡️ Owner controls for emergency situations
- ✅ Reveal verification prevents vote manipulation

## 📄 License

MIT License - See LICENSE file for details

## 🤝 Contributing

1. Fork the repository
2. Create your feature branch
3. Add tests for new functionality  
4. Submit a pull request

---

*Built with ❤️ on the Stacks blockchain*
