# Canopy

Timber origin and sustainable forestry verification on the Stacks blockchain. Canopy links every board or lumber unit to a GPS-tagged harvest event and a corresponding replanting record, creating an immutable, fully auditable chain of custody from forest to end consumer.

---

## Table of Contents

- [Overview](#overview)
- [How It Works](#how-it-works)
- [Features](#features)
- [Data Model](#data-model)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Admin: Operator Management](#admin-operator-management)
  - [Admin: Auditor Management](#admin-auditor-management)
  - [Operator: Harvest Registration](#operator-harvest-registration)
  - [Auditor: Harvest Verification](#auditor-harvest-verification)
  - [Operator: Replanting Records](#operator-replanting-records)
  - [Auditor: Replant Verification](#auditor-replant-verification)
  - [Operator: Mint Board Records](#operator-mint-board-records)
  - [Auditor: Certify Board](#auditor-certify-board)
  - [Board Transfer](#board-transfer)
  - [Read-Only Functions](#read-only-functions)
- [GPS Coordinate Encoding](#gps-coordinate-encoding)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Workflow Reference](#workflow-reference)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

Canopy is a Clarity smart contract deployed on the Stacks blockchain. It provides a permissioned, role-based registry for forestry operators and independent auditors to collaboratively record, verify, and certify the full lifecycle of timber — from GPS-tagged harvest site through replanting confirmation and finally to the individual board or lumber unit sold to a buyer.

Every record written to the contract is permanent and publicly verifiable, enabling retailers, regulators, and consumers to trace any piece of lumber back to the exact forest plot where it was felled and to the seedlings planted in its place.

---

## How It Works

The lifecycle of a board on Canopy follows a strict sequence enforced at the contract level:

1. The contract owner registers licensed **forestry operators** and certified **auditors**.
2. An operator submits a **harvest event** with GPS coordinates, species, and volume.
3. An auditor reviews the evidence off-chain and either **verifies or rejects** the harvest on-chain.
4. The operator registers a **replanting record** linked to the verified harvest, proving ecological restoration.
5. An auditor **verifies the replanting** and assigns a sustainability rating from 1 to 5.
6. The operator **mints board records**, each cryptographically linked to both the harvest and the replanting.
7. An auditor **issues a chain-of-custody certificate** for each board.
8. Boards can be **transferred** between owners, with full transfer history recorded on-chain.
9. Anyone can call `trace-board-provenance` to retrieve the complete provenance chain for any board ID.

A board cannot be minted until both the harvest is verified and a verified replanting record exists. A certificate cannot be issued until the board is linked to a replanting record. These invariants are enforced in code and cannot be bypassed.

---

## Features

- **Role-based access control** — contract owner, operators, and auditors have distinct, non-overlapping permissions.
- **GPS-tagged harvest records** — latitude and longitude stored as signed microdegrees for integer precision without floating-point issues.
- **Harvest verification workflow** — auditors approve or reject harvests with an optional rejection note.
- **Replanting proof requirement** — boards cannot be minted unless a verified replanting record is linked to the harvest.
- **Sustainability ratings** — auditors assign a score from 1 (low) to 5 (highest) to each replanting event.
- **Board minting with physical metadata** — each board record stores species, dimensions in millimetres, and lumber grade.
- **On-chain certification** — auditors issue an immutable chain-of-custody certificate stored in a dedicated certification log.
- **Transfer tracking** — full transfer history including previous owner and block-height timestamp.
- **Provenance trace** — a single read-only call returns the complete record tree for any board: board, harvest, replanting, and certificate.
- **Global statistics** — running totals for harvests, replants, and boards minted.
- **Batch limit enforcement** — a maximum of 10,000 boards may be minted from a single harvest.

---

## Data Model

### operators

Registered companies or individuals licensed to log and replant timber.

| Field | Type | Description |
|---|---|---|
| name | string-ascii 80 | Legal name of the operator |
| license-number | string-ascii 40 | Government-issued forestry license |
| registered-at | uint | Block height at registration |
| active | bool | Whether the operator may submit records |

### auditors

Certified third-party auditors authorised to verify harvests, replants, and boards.

| Field | Type | Description |
|---|---|---|
| name | string-ascii 80 | Name of the auditing organisation or individual |
| certified-at | uint | Block height at certification |
| active | bool | Whether the auditor may take actions |

### harvests

One record per GPS-tagged logging operation.

| Field | Type | Description |
|---|---|---|
| operator | principal | Operator who submitted the record |
| latitude | int | Signed microdegrees (-90000000 to 90000000) |
| longitude | int | Signed microdegrees (-180000000 to 180000000) |
| location-name | string-ascii 120 | Human-readable location description |
| species | string-ascii 60 | Tree species harvested |
| volume-cubic-m | uint | Volume in cubic metres x1000 (three decimal places) |
| harvest-date | uint | Block height when submitted |
| status | uint | 0 = pending, 1 = verified, 2 = rejected |
| auditor | optional principal | Auditor who reviewed the harvest |
| verified-at | optional uint | Block height of verification or rejection |
| rejection-note | optional string-ascii 200 | Reason for rejection, if applicable |
| board-count | uint | Number of boards minted from this harvest |
| replant-id | optional uint | Linked replanting record |

### replants

One record per replanting event, always linked to a specific harvest.

| Field | Type | Description |
|---|---|---|
| harvest-id | uint | The harvest this replanting responds to |
| operator | principal | Operator who submitted the record |
| latitude | int | Signed microdegrees of replanting site |
| longitude | int | Signed microdegrees of replanting site |
| location-name | string-ascii 120 | Human-readable location |
| species | string-ascii 60 | Species of seedlings planted |
| seedlings-planted | uint | Number of seedlings planted |
| replant-date | uint | Block height when submitted |
| sustainability-rating | uint | Auditor-assigned score 1-5 (0 until verified) |
| auditor | optional principal | Auditor who verified the replanting |
| verified | bool | Whether the replanting has been verified |
| notes | string-ascii 200 | Additional field notes |

### boards

Individual board or lumber unit records.

| Field | Type | Description |
|---|---|---|
| harvest-id | uint | Source harvest |
| replant-id | optional uint | Linked replanting record |
| owner | principal | Current owner |
| species | string-ascii 60 | Wood species (inherited from harvest) |
| length-mm | uint | Length in millimetres |
| width-mm | uint | Width in millimetres |
| thickness-mm | uint | Thickness in millimetres |
| grade | string-ascii 20 | Lumber grade (e.g., FAS, Select, No.1 Common) |
| minted-at | uint | Block height when minted |
| certified | bool | Whether a certificate has been issued |
| cert-issued-at | optional uint | Block height of certification |
| transferred-at | optional uint | Block height of most recent transfer |
| previous-owner | optional principal | Owner prior to most recent transfer |

### certification-log

Immutable certificate record per board.

| Field | Type | Description |
|---|---|---|
| certified-by | principal | Auditor who issued the certificate |
| harvest-id | uint | Source harvest at time of certification |
| replant-id | optional uint | Linked replanting record |
| issued-at | uint | Block height of issuance |

### transfer-log

Most recent transfer receipt per board.

| Field | Type | Description |
|---|---|---|
| from | principal | Sender |
| to | principal | Recipient |
| transferred-at | uint | Block height of transfer |

---

## Error Codes

| Constant | Code | Meaning |
|---|---|---|
| ERR-NOT-AUTHORIZED | u100 | Caller lacks permission for this action |
| ERR-NOT-FOUND | u101 | Referenced record does not exist |
| ERR-ALREADY-EXISTS | u102 | Record with this key already registered |
| ERR-INVALID-PARAMS | u103 | One or more parameters failed validation |
| ERR-INVALID-STATUS | u104 | Record is in a state that does not allow this action |
| ERR-HARVEST-NOT-VERIFIED | u105 | Harvest must be verified before this action |
| ERR-REPLANT-REQUIRED | u106 | A verified replanting record is required |
| ERR-ALREADY-CERTIFIED | u107 | Board has already been certified |
| ERR-BATCH-FULL | u108 | Harvest has reached the 10,000-board limit |

---

## Contract Functions

### Admin: Operator Management

#### register-operator

```clarity
(define-public (register-operator
    (operator principal)
    (name (string-ascii 80))
    (license-number (string-ascii 40))))
```

Registers a new forestry operator. Only callable by the contract owner. The operator principal must not already exist in the operators map. Both `name` and `license-number` must be non-empty strings.

**Parameters**

| Name | Type | Description |
|---|---|---|
| operator | principal | Stacks address of the operator |
| name | string-ascii 80 | Legal name of the operator |
| license-number | string-ascii 40 | Government-issued forestry licence number |

**Returns** `(ok principal)` on success.

---

#### deactivate-operator

```clarity
(define-public (deactivate-operator (operator principal)))
```

Sets the `active` flag of an existing operator to `false`, preventing them from submitting new harvest or replanting records. Only callable by the contract owner.

**Parameters**

| Name | Type | Description |
|---|---|---|
| operator | principal | Stacks address of the operator to deactivate |

**Returns** `(ok principal)` on success, `ERR-NOT-FOUND` if the operator does not exist.

---

### Admin: Auditor Management

#### register-auditor

```clarity
(define-public (register-auditor
    (auditor principal)
    (name (string-ascii 80))))
```

Registers a new certified auditor. Only callable by the contract owner. The auditor principal must not already exist in the auditors map.

**Parameters**

| Name | Type | Description |
|---|---|---|
| auditor | principal | Stacks address of the auditor |
| name | string-ascii 80 | Name of the auditing organisation or individual |

**Returns** `(ok principal)` on success.

---

#### deactivate-auditor

```clarity
(define-public (deactivate-auditor (auditor principal)))
```

Sets the `active` flag of an existing auditor to `false`. Only callable by the contract owner.

**Parameters**

| Name | Type | Description |
|---|---|---|
| auditor | principal | Stacks address of the auditor to deactivate |

**Returns** `(ok principal)` on success, `ERR-NOT-FOUND` if the auditor does not exist.

---

### Operator: Harvest Registration

#### register-harvest

```clarity
(define-public (register-harvest
    (latitude int)
    (longitude int)
    (location-name (string-ascii 120))
    (species (string-ascii 60))
    (volume-cubic-m uint)))
```

Records a new harvest event on-chain. The caller must be an active operator. Latitude and longitude are supplied as signed microdegrees (see [GPS Coordinate Encoding](#gps-coordinate-encoding)). Volume is expressed in cubic metres multiplied by 1,000 to achieve three decimal places of precision using integer arithmetic (e.g., 12.500 m3 is submitted as `12500`).

The harvest is created with `status = STATUS-PENDING` (u0) and must be reviewed by an auditor before boards can be minted.

**Parameters**

| Name | Type | Description |
|---|---|---|
| latitude | int | Harvest site latitude in microdegrees |
| longitude | int | Harvest site longitude in microdegrees |
| location-name | string-ascii 120 | Human-readable description of the harvest site |
| species | string-ascii 60 | Primary tree species harvested |
| volume-cubic-m | uint | Volume in cubic metres x1000 |

**Returns** `(ok uint)` where the uint is the new harvest ID.

---

### Auditor: Harvest Verification

#### verify-harvest

```clarity
(define-public (verify-harvest (harvest-id uint)))
```

Approves a pending harvest. The caller must be an active auditor. The harvest must currently have `status = STATUS-PENDING`. Sets status to `STATUS-VERIFIED` (u1) and records the auditor and block height.

**Parameters**

| Name | Type | Description |
|---|---|---|
| harvest-id | uint | ID of the harvest to verify |

**Returns** `(ok uint)` with the harvest ID on success.

---

#### reject-harvest

```clarity
(define-public (reject-harvest
    (harvest-id uint)
    (rejection-note (string-ascii 200))))
```

Rejects a pending harvest with a mandatory reason note. The caller must be an active auditor. The harvest must currently have `status = STATUS-PENDING`. Sets status to `STATUS-REJECTED` (u2).

**Parameters**

| Name | Type | Description |
|---|---|---|
| harvest-id | uint | ID of the harvest to reject |
| rejection-note | string-ascii 200 | Non-empty explanation of the rejection reason |

**Returns** `(ok uint)` with the harvest ID on success.

---

### Operator: Replanting Records

#### register-replant

```clarity
(define-public (register-replant
    (harvest-id uint)
    (latitude int)
    (longitude int)
    (location-name (string-ascii 120))
    (species (string-ascii 60))
    (seedlings-planted uint)
    (notes (string-ascii 200))))
```

Registers a replanting event linked to a verified harvest. The caller must be the active operator who originally submitted the referenced harvest. The harvest must already be in `STATUS-VERIFIED`. Latitude and longitude encode the replanting site coordinates.

After insertion the replanting record is linked back to the harvest by setting the harvest's `replant-id` field.

**Parameters**

| Name | Type | Description |
|---|---|---|
| harvest-id | uint | ID of the harvest being responded to |
| latitude | int | Replanting site latitude in microdegrees |
| longitude | int | Replanting site longitude in microdegrees |
| location-name | string-ascii 120 | Human-readable description of the replanting site |
| species | string-ascii 60 | Species of seedlings planted |
| seedlings-planted | uint | Number of seedlings, must be greater than zero |
| notes | string-ascii 200 | Field notes (may be empty string) |

**Returns** `(ok uint)` where the uint is the new replant ID.

---

### Auditor: Replant Verification

#### verify-replant

```clarity
(define-public (verify-replant
    (replant-id uint)
    (sustainability-rating uint)))
```

Verifies a replanting record and assigns a sustainability score. The caller must be an active auditor. The replanting record must not already be verified. The sustainability rating must be an integer between 1 and 5 inclusive.

**Parameters**

| Name | Type | Description |
|---|---|---|
| replant-id | uint | ID of the replanting record to verify |
| sustainability-rating | uint | Score from 1 (low) to 5 (highest) |

**Returns** `(ok uint)` with the replant ID on success.

---

### Operator: Mint Board Records

#### mint-board

```clarity
(define-public (mint-board
    (harvest-id uint)
    (length-mm uint)
    (width-mm uint)
    (thickness-mm uint)
    (grade (string-ascii 20))))
```

Mints a single board or lumber unit record and links it to a harvest and its replanting record. The caller must be the active operator who submitted the referenced harvest. All of the following conditions must be satisfied before a board can be minted:

- The harvest exists and has `status = STATUS-VERIFIED`.
- The harvest has a linked `replant-id`.
- The linked replanting record has `verified = true`.
- The harvest has not yet reached the 10,000-board limit.

The board inherits its species from the harvest record. Dimensions are in millimetres. Grade is a free-form string representing standard lumber grading designations such as `FAS`, `Select`, or `No.1 Common`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| harvest-id | uint | Source harvest ID |
| length-mm | uint | Board length in millimetres |
| width-mm | uint | Board width in millimetres |
| thickness-mm | uint | Board thickness in millimetres |
| grade | string-ascii 20 | Lumber grade designation |

**Returns** `(ok uint)` where the uint is the new board ID.

---

### Auditor: Certify Board

#### certify-board

```clarity
(define-public (certify-board (board-id uint)))
```

Issues a chain-of-custody sustainability certificate for a board. The caller must be an active auditor. The board must not already be certified and must have a linked replanting record. An immutable entry is written to `certification-log`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| board-id | uint | ID of the board to certify |

**Returns** `(ok uint)` with the board ID on success.

---

### Board Transfer

#### transfer-board

```clarity
(define-public (transfer-board (board-id uint) (new-owner principal)))
```

Transfers ownership of a board to another principal. The caller must be the current owner. The new owner must be a different principal from the sender. Ownership indexes are updated atomically, and a transfer receipt is written to `transfer-log`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| board-id | uint | ID of the board to transfer |
| new-owner | principal | Stacks address of the recipient |

**Returns** `(ok uint)` with the board ID on success.

---

### Read-Only Functions

All read-only functions are free to call and do not require any permissions.

#### get-operator

```clarity
(define-read-only (get-operator (operator principal)))
```

Returns the full operator record or `none` if not found.

---

#### get-auditor

```clarity
(define-read-only (get-auditor (auditor principal)))
```

Returns the full auditor record or `none` if not found.

---

#### is-operator-active

```clarity
(define-read-only (is-operator-active (operator principal)))
```

Returns `true` if the operator exists and is active, otherwise `false`.

---

#### is-auditor-active

```clarity
(define-read-only (is-auditor-active (auditor principal)))
```

Returns `true` if the auditor exists and is active, otherwise `false`.

---

#### get-harvest

```clarity
(define-read-only (get-harvest (harvest-id uint)))
```

Returns the full harvest record or `none` if not found.

---

#### get-harvest-status

```clarity
(define-read-only (get-harvest-status (harvest-id uint)))
```

Returns `(ok uint)` with the status code (0, 1, or 2), or `ERR-NOT-FOUND`.

---

#### harvest-is-verified

```clarity
(define-read-only (harvest-is-verified (harvest-id uint)))
```

Returns `true` if the harvest exists and has `status = STATUS-VERIFIED`, otherwise `false`.

---

#### get-replant

```clarity
(define-read-only (get-replant (replant-id uint)))
```

Returns the full replanting record or `none` if not found.

---

#### replant-is-verified

```clarity
(define-read-only (replant-is-verified (replant-id uint)))
```

Returns `true` if the replanting record exists and has `verified = true`, otherwise `false`.

---

#### get-board

```clarity
(define-read-only (get-board (board-id uint)))
```

Returns the full board record or `none` if not found.

---

#### get-board-owner

```clarity
(define-read-only (get-board-owner (board-id uint)))
```

Returns `(ok principal)` with the current owner, or `ERR-NOT-FOUND`.

---

#### is-board-certified

```clarity
(define-read-only (is-board-certified (board-id uint)))
```

Returns `true` if the board exists and has been certified, otherwise `false`.

---

#### get-certification-log

```clarity
(define-read-only (get-certification-log (board-id uint)))
```

Returns the certification log entry for the given board or `none` if not yet certified.

---

#### get-transfer-log

```clarity
(define-read-only (get-transfer-log (board-id uint)))
```

Returns the most recent transfer receipt for the given board or `none` if never transferred.

---

#### owns-board

```clarity
(define-read-only (owns-board (owner principal) (board-id uint)))
```

Returns `true` if the given principal currently owns the given board.

---

#### board-in-harvest

```clarity
(define-read-only (board-in-harvest (harvest-id uint) (board-id uint)))
```

Returns `true` if the given board was minted from the given harvest.

---

#### trace-board-provenance

```clarity
(define-read-only (trace-board-provenance (board-id uint)))
```

Returns a tuple containing the complete provenance chain for a board:

```
{
  board:       <board record>,
  harvest:     <harvest record or none>,
  replant:     <replanting record or none>,
  certificate: <certification log entry or none>
}
```

This is the primary endpoint for consumer-facing verification tools. Returns `ERR-NOT-FOUND` if the board does not exist.

---

#### get-stats

```clarity
(define-read-only (get-stats))
```

Returns a tuple of global counters:

```
{
  total-harvests:  uint,
  total-replants:  uint,
  total-boards:    uint,
  next-harvest-id: uint,
  next-replant-id: uint,
  next-board-id:   uint
}
```

---

#### get-contract-owner

```clarity
(define-read-only (get-contract-owner))
```

Returns the principal that deployed the contract.

---

## GPS Coordinate Encoding

Clarity does not support floating-point numbers. Canopy represents GPS coordinates as signed integers in microdegrees, where the actual decimal degree value is multiplied by 1,000,000.

**Examples**

| Decimal Degree | Microdegrees |
|---|---|
| 47.123456 N | 47123456 |
| -122.654321 W | -122654321 |
| -33.868820 S | -33868820 |
| 151.209296 E | 151209296 |

**Valid ranges**

- Latitude: -90000000 to 90000000 (representing -90.000000 to 90.000000)
- Longitude: -180000000 to 180000000 (representing -180.000000 to 180.000000)

These ranges are validated at the contract level. Submissions outside the valid ranges are rejected with `ERR-INVALID-PARAMS`.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for off-chain tooling)
- [Git](https://git-scm.com/)

### Install Clarinet

On macOS via Homebrew:

```bash
brew install clarinet
```

On Linux or Windows via the installer script:

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/canopy.git
cd canopy
```

### Project Structure

```
canopy/
  contracts/
    canopy.clar          # Main contract
  tests/
    canopy.test.ts       # Test suite
  Clarinet.toml          # Project configuration
  settings/
    Devnet.toml          # Local devnet configuration
    Testnet.toml         # Testnet configuration
    Mainnet.toml         # Mainnet configuration
```

### Check the Project

```bash
clarinet check
```

This validates the Clarity syntax and all contract references without deploying.

---

## Running Tests

```bash
clarinet test
```

To run tests with verbose output:

```bash
clarinet test --reporter verbose
```

To run a specific test file:

```bash
clarinet test tests/canopy.test.ts
```

### Using the Clarinet Console

The Clarinet console provides an interactive REPL for manual testing:

```bash
clarinet console
```

Inside the console you can simulate the full workflow:

```clarity
;; Register an operator (as contract owner)
(contract-call? .canopy register-operator
  'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5
  "Pacific Timber Co."
  "BC-FOR-2024-001")

;; Register an auditor (as contract owner)
(contract-call? .canopy register-auditor
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG
  "Green Audit Ltd.")

;; Register a harvest (as operator)
(contract-call? .canopy register-harvest
  49123456
  -122654321
  "Fraser Valley Block 7"
  "Douglas Fir"
  u50000)

;; Verify the harvest (as auditor)
(contract-call? .canopy verify-harvest u1)

;; Check provenance for a board
(contract-call? .canopy trace-board-provenance u1)
```

---

## Deployment

### Devnet (Local)

Start a local Stacks devnet:

```bash
clarinet integrate
```

This spins up a local Stacks node, Bitcoin node, and API server. Contracts are automatically deployed to the addresses defined in `settings/Devnet.toml`.

### Testnet

1. Ensure you have a testnet STX wallet and sufficient testnet STX. You can obtain testnet STX from the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Configure your deployer address in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word seed phrase goes here"
```

3. Deploy to testnet:

```bash
clarinet deployments apply --testnet
```

4. Confirm the deployment using the Stacks Explorer:

```
https://explorer.hiro.so/txid/<transaction-id>?chain=testnet
```

### Mainnet

1. Ensure your deployer account holds sufficient STX to cover the deployment transaction fee.

2. Configure your deployer address in `settings/Mainnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word seed phrase goes here"
```

3. Generate a deployment plan for review before broadcasting:

```bash
clarinet deployments generate --mainnet
```

4. Review the generated plan in `deployments/`, then apply:

```bash
clarinet deployments apply --mainnet
```

5. Confirm the deployment on the Stacks Explorer:

```
https://explorer.hiro.so/txid/<transaction-id>?chain=mainnet
```

---

## Workflow Reference

The table below summarises which role may call each public function.

| Function | Contract Owner | Active Operator | Active Auditor |
|---|:---:|:---:|:---:|
| register-operator | Yes | | |
| deactivate-operator | Yes | | |
| register-auditor | Yes | | |
| deactivate-auditor | Yes | | |
| register-harvest | | Yes | |
| verify-harvest | | | Yes |
| reject-harvest | | | Yes |
| register-replant | | Yes (own harvests) | |
| verify-replant | | | Yes |
| mint-board | | Yes (own harvests) | |
| certify-board | | | Yes |
| transfer-board | | Any board owner | |

All read-only functions are publicly accessible with no restrictions.

---

## Security Considerations

**Contract owner key management.** The `CONTRACT-OWNER` constant is set to `tx-sender` at deployment time. This principal has exclusive authority to register and deactivate operators and auditors. The deploying wallet's private key must be kept secure. Consider using a multisig or hardware wallet for mainnet deployments.

**Operator and auditor deactivation.** Deactivating an operator or auditor does not alter existing records. Boards, harvests, and replanting records previously created by or verified by a deactivated party remain valid and unchanged on-chain.

**Replanting linkage is one-to-one.** Each harvest can hold only one replanting record reference. If a replanting submission is rejected off-chain and a correction is needed, a new replanting record must be submitted by contacting the contract owner to verify the process, as there is no on-chain mechanism to unlink an existing replant from a harvest.

**No on-chain oracle.** GPS coordinates, volume figures, and seedling counts are provided by operators and verified by auditors. The contract enforces workflow sequencing but cannot independently verify the accuracy of off-chain measurements. The integrity of the system depends on the trustworthiness of registered auditors.

**Board dimensions are not validated for physical plausibility.** The contract only checks that dimension values are greater than zero. Applications consuming this data should apply domain-specific validation for displayed values.

**Transfer log stores only the most recent transfer.** The `transfer-log` map holds one entry per board and is overwritten on each transfer. Full transfer history reconstruction requires indexing transaction events off-chain via the Stacks API.

---

## License

This project is released under the MIT License.