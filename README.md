# ImpactLens

ImpactLens is a Stacks blockchain smart contract that evaluates charitable organizations across three dimensions: financial transparency, fund utilization efficiency, and measurable outcome reporting. By combining on-chain audit trails, accredited verifier attestations, and community reviews, ImpactLens produces a composite impact score that donors and watchdog organizations can trust.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Scoring Model](#scoring-model)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Organization Management](#organization-management)
  - [Fund Utilization Reports](#fund-utilization-reports)
  - [Outcome Reporting](#outcome-reporting)
  - [Community Reviews](#community-reviews)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Constants and Configuration](#constants-and-configuration)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Features

- **Organization Registry** - Charitable organizations self-register and maintain an on-chain profile including name, mission, website, and legal registration number.
- **Fund Utilization Reporting** - Organizations submit annual, quarterly, or project-specific financial reports breaking down program expenses, administrative overhead, and fundraising costs.
- **Duplicate Report Prevention** - Each organization can submit only one report per fiscal period per report type.
- **Accredited Verifier Network** - Contract owner designates trusted auditors and watchdog organizations. Verifiers independently attest to the accuracy of fund reports and outcomes.
- **IPFS Document Anchoring** - Reports reference an IPFS content hash, linking immutable on-chain records to off-chain supporting documentation.
- **Outcome Tracking** - Organizations log measurable outcomes with target and achieved values. Achievement percentages are calculated automatically.
- **Composite Impact Score** - A weighted formula combines transparency (30%), efficiency (40%), and impact (30%) into a single 0-100 composite score.
- **Transparency Tier Classification** - Organizations are classified as Excellent, Good, Fair, or Poor based on overhead-to-total-funds ratio.
- **Community Reviews** - Any non-owner principal can submit a 1-5 star rating with a comment. Self-reviews are blocked. Ratings update in place so a reviewer can revise their rating without inflating the count.
- **Organization Status Lifecycle** - Contract owner can move an organization through Pending, Active, Suspended, and Revoked states.

---

## Architecture Overview

```
Contract Owner
    |
    +-- Manages Verifiers
    +-- Sets Organization Status

Organizations (one per principal)
    |
    +-- Submit Fund Reports (annual / quarterly / project)
    |       |
    |       +-- Verifiers attest reports
    |
    +-- Submit Outcomes (linked optionally to a report)
    |       |
    |       +-- Verifiers attest outcomes
    |
    +-- Community members submit reviews

Scores recalculate automatically on each write operation.
```

Data is stored in six maps:

| Map | Key | Purpose |
|-----|-----|---------|
| `organizations` | `org-id` | Full organization profile and aggregated scores |
| `principal-to-org` | `owner` | Reverse lookup from principal to org ID |
| `fund-reports` | `report-id` | Individual financial reports |
| `org-period-report` | `org-id + fiscal-period + report-type` | Deduplication index |
| `outcomes` | `outcome-id` | Measurable outcome entries |
| `verifiers` | `verifier principal` | Accredited auditor registry |
| `org-reviews` | `org-id + reviewer` | Community ratings |

---

## Scoring Model

### Transparency Score (0-100)

Rewards organizations that attach IPFS documentation and accumulate verified reports.

| Condition | Points |
|-----------|--------|
| IPFS hash present | 60 |
| No IPFS hash | 20 (base) |
| Report verified by accredited verifier | +30 |
| 2 or more reports on record | +5 |
| 4 or more reports on record | +10 |

### Efficiency Score (0-100)

Derived from the percentage of received funds spent on administrative and fundraising overhead.

| Overhead Percentage | Score |
|--------------------|-------|
| 10% or below | 100 (Excellent) |
| 11% - 20% | 80 (Good) |
| 21% - 35% | 55 (Fair) |
| Above 35% | 25 (Poor) |

### Impact Score (0-100)

A rolling average of all outcome achievement percentages. Each new outcome updates the running mean:

```
new_impact = ((old_impact * old_count) + achievement_pct) / (old_count + 1)
```

Achievement percentage for a single outcome is `(achieved_value * 100) / target_value`, clamped to 100.

### Composite Score

```
composite = (transparency * 30 + efficiency * 40 + impact * 30) / 100
```

The composite score is recalculated and stored on every fund report submission, report verification, and outcome submission.

---

## Contract Functions

### Admin Functions

#### `add-verifier`

Registers a new accredited verifier. Only the contract owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `verifier-principal` | `principal` | Stacks address of the verifier |
| `name` | `string-ascii 100` | Display name of the verifying entity |
| `credentials` | `string-ascii 300` | Description of qualifications or accreditation |

Returns `(ok uint)` with the new verifier ID on success.

---

#### `deactivate-verifier`

Marks a verifier as inactive, preventing them from performing further verifications. Only the contract owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `verifier-principal` | `principal` | Address of the verifier to deactivate |

Returns `(ok true)` on success.

---

#### `set-org-status`

Updates the lifecycle status of an organization. Only the contract owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | ID of the organization |
| `new-status` | `uint` | Status code: 0=Pending, 1=Active, 2=Suspended, 3=Revoked |

Returns `(ok true)` on success.

---

### Organization Management

#### `register-organization`

Registers a new charitable organization on-chain. Each principal can register only one organization. The organization starts in Pending status.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 100` | Legal name of the organization |
| `description` | `string-ascii 500` | Brief description of the organization |
| `website` | `string-ascii 200` | Organization website URL |
| `mission` | `string-ascii 300` | Mission statement |
| `registration-num` | `string-ascii 50` | Official charity registration or EIN number |

Returns `(ok uint)` with the new organization ID on success.

---

#### `update-org-profile`

Updates the mutable profile fields of an organization. Only the organization owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | ID of the organization to update |
| `description` | `string-ascii 500` | Updated description |
| `website` | `string-ascii 200` | Updated website URL |
| `mission` | `string-ascii 300` | Updated mission statement |

Returns `(ok true)` on success.

---

### Fund Utilization Reports

#### `submit-fund-report`

Submits a fund utilization report for a given fiscal period. Only the organization owner may submit. Duplicate reports for the same organization, period, and type are rejected. Total expenses must not exceed total received funds. Scores are recalculated automatically on submission.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | ID of the reporting organization |
| `report-type` | `uint` | 1=Annual, 2=Quarterly, 3=Project |
| `fiscal-period` | `string-ascii 20` | Period identifier, e.g. `"2025-Q1"` or `"FY2025"` |
| `total-received` | `uint` | Total funds received in the period (in microSTX or token units) |
| `program-expenses` | `uint` | Funds spent directly on programs |
| `admin-expenses` | `uint` | Administrative overhead expenses |
| `fundraising-expenses` | `uint` | Fundraising costs |
| `ipfs-hash` | `string-ascii 64` | IPFS CID of the supporting documentation. Pass empty string if unavailable |
| `notes` | `string-ascii 500` | Optional additional notes |

Returns `(ok uint)` with the new report ID on success.

---

#### `verify-fund-report`

Allows an accredited verifier to attest that a fund report is accurate. A report can only be verified once. Verification triggers a transparency score recalculation.

| Parameter | Type | Description |
|-----------|------|-------------|
| `report-id` | `uint` | ID of the fund report to verify |

Returns `(ok true)` on success.

---

### Outcome Reporting

#### `submit-outcome`

Records a measurable program outcome for an organization. Only the organization owner may submit. The achievement percentage is calculated automatically and contributes to the organization's rolling impact score.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | ID of the organization |
| `report-id` | `(optional uint)` | Optionally link to a specific fund report |
| `title` | `string-ascii 150` | Short title for the outcome |
| `description` | `string-ascii 500` | Full description |
| `metric-name` | `string-ascii 100` | Name of the measurement metric, e.g. `"Meals Served"` |
| `target-value` | `uint` | Planned target value (must be greater than zero) |
| `achieved-value` | `uint` | Actual achieved value |
| `unit` | `string-ascii 50` | Unit of measurement, e.g. `"meals"`, `"households"` |
| `period` | `string-ascii 20` | Reporting period for this outcome |

Returns `(ok uint)` with the new outcome ID on success.

---

#### `verify-outcome`

Allows an accredited verifier to confirm that a reported outcome is accurate. An outcome can only be verified once.

| Parameter | Type | Description |
|-----------|------|-------------|
| `outcome-id` | `uint` | ID of the outcome to verify |

Returns `(ok true)` on success.

---

### Community Reviews

#### `submit-review`

Submits or updates a community star rating and comment for an organization. Organization owners cannot review their own organization. If a reviewer has previously submitted a rating, the old rating is replaced and the review count remains unchanged.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | ID of the organization being reviewed |
| `rating` | `uint` | Integer star rating from 1 to 5 |
| `comment` | `string-ascii 400` | Text comment |

Returns `(ok true)` on success.

---

### Read-Only Functions

#### `get-organization`

Returns the full organization data map entry for the given ID, or `none` if not found.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |

---

#### `get-org-by-owner`

Returns the org-id associated with a given principal, or `none` if the principal has not registered an organization.

| Parameter | Type | Description |
|-----------|------|-------------|
| `owner` | `principal` | Stacks address to look up |

---

#### `get-fund-report`

Returns the full fund report entry for the given ID, or `none` if not found.

| Parameter | Type | Description |
|-----------|------|-------------|
| `report-id` | `uint` | Report ID |

---

#### `get-report-for-period`

Returns the report ID for a specific organization, fiscal period, and report type combination, or `none` if no report exists.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |
| `fiscal-period` | `string-ascii 20` | Fiscal period string |
| `report-type` | `uint` | Report type code |

---

#### `get-outcome`

Returns the full outcome entry for the given ID, or `none` if not found.

| Parameter | Type | Description |
|-----------|------|-------------|
| `outcome-id` | `uint` | Outcome ID |

---

#### `get-review`

Returns the review submitted by a specific principal for a specific organization, or `none` if none exists.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |
| `reviewer` | `principal` | Reviewer Stacks address |

---

#### `get-verifier`

Returns the verifier record for the given principal, or `none` if not registered.

| Parameter | Type | Description |
|-----------|------|-------------|
| `verifier-principal` | `principal` | Verifier Stacks address |

---

#### `get-counters`

Returns a tuple with global counters for all entity types.

```
{ orgs: uint, reports: uint, outcomes: uint, verifiers: uint }
```

No parameters.

---

#### `get-avg-rating`

Returns the average community rating for an organization, scaled by 100 for two decimal places of precision. For example, a return value of `425` represents an average rating of `4.25`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |

Returns `(ok uint)` or `ERR-ORG-NOT-FOUND`.

---

#### `get-impact-summary`

Returns a comprehensive summary tuple containing all scores, financial totals, and counts for an organization, plus a computed overhead percentage.

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |

Returns:

```
(ok {
  org-id, name, status,
  transparency-score, efficiency-score, impact-score, composite-score,
  total-funds-in, total-funds-out, overhead-spent,
  report-count, outcome-count, review-count,
  overhead-pct
})
```

---

#### `get-transparency-tier`

Returns a string label classifying the organization's overhead ratio.

| Return Value | Overhead Percentage |
|-------------|---------------------|
| `"Excellent"` | 10% or below |
| `"Good"` | 11% to 20% |
| `"Fair"` | 21% to 35% |
| `"Poor"` | Above 35% |

| Parameter | Type | Description |
|-----------|------|-------------|
| `org-id` | `uint` | Organization ID |

---

#### `is-report-verified`

Returns whether a specific fund report has been verified by an accredited verifier.

| Parameter | Type | Description |
|-----------|------|-------------|
| `report-id` | `uint` | Report ID |

Returns `(ok bool)` or `ERR-REPORT-NOT-FOUND`.

---

#### `is-outcome-verified`

Returns whether a specific outcome has been verified by an accredited verifier.

| Parameter | Type | Description |
|-----------|------|-------------|
| `outcome-id` | `uint` | Outcome ID |

Returns `(ok bool)` or `ERR-OUTCOME-NOT-FOUND`.

---

## Error Codes

| Constant | Code | Meaning |
|----------|------|---------|
| `ERR-NOT-AUTHORIZED` | u100 | Caller lacks permission for this action |
| `ERR-ORG-NOT-FOUND` | u101 | No organization exists with the given ID |
| `ERR-ORG-ALREADY-EXISTS` | u102 | Caller has already registered an organization |
| `ERR-REPORT-NOT-FOUND` | u103 | No fund report exists with the given ID |
| `ERR-OUTCOME-NOT-FOUND` | u104 | No outcome exists with the given ID |
| `ERR-INVALID-SCORE` | u105 | Score or status value is out of range |
| `ERR-INVALID-AMOUNT` | u106 | Financial amount is zero or expenses exceed income |
| `ERR-ALREADY-VERIFIED` | u107 | The report or outcome has already been verified |
| `ERR-NOT-REGISTERED` | u108 | Entity is not registered |
| `ERR-INVALID-PERIOD` | u109 | Report type code is not 1, 2, or 3 |
| `ERR-DUPLICATE-REPORT` | u110 | A report for this org, period, and type already exists |
| `ERR-VERIFIER-EXISTS` | u111 | A verifier with this principal is already registered |
| `ERR-VERIFIER-NOT-FOUND` | u112 | No verifier exists with the given principal |
| `ERR-INVALID-RATING` | u113 | Rating is not between 1 and 5 inclusive |
| `ERR-SELF-REVIEW` | u114 | Organization owner attempted to review their own organization |

---

## Constants and Configuration

| Constant | Value | Description |
|----------|-------|-------------|
| `MAX-SCORE` | 100 | Upper bound for all score fields |
| `MIN-SCORE` | 0 | Lower bound for all score fields |
| `MAX-RATING` | 5 | Maximum community star rating |
| `MIN-RATING` | 1 | Minimum community star rating |
| `OVERHEAD-EXCELLENT` | 10 | Overhead percentage threshold for Excellent tier |
| `OVERHEAD-GOOD` | 20 | Overhead percentage threshold for Good tier |
| `OVERHEAD-FAIR` | 35 | Overhead percentage threshold for Fair tier |
| `STATUS-PENDING` | 0 | Organization awaiting review |
| `STATUS-ACTIVE` | 1 | Organization in good standing |
| `STATUS-SUSPENDED` | 2 | Organization temporarily suspended |
| `STATUS-REVOKED` | 3 | Organization permanently revoked |
| `REPORT-ANNUAL` | 1 | Annual report type |
| `REPORT-QUARTERLY` | 2 | Quarterly report type |
| `REPORT-PROJECT` | 3 | Project-specific report type |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) version 2.0 or higher
- [Node.js](https://nodejs.org/) version 18 or higher (for test tooling)
- A Stacks wallet with STX for mainnet or testnet deployment

### Clone and Set Up

```bash
git clone https://github.com/your-org/impactlens.git
cd impactlens
clarinet check
```

`clarinet check` validates the contract syntax and prints any errors. A clean run produces no output.

### Project Structure

```
impactlens/
  contracts/
    impactlens.clar       # Main contract
  tests/
    impactlens_test.ts    # Vitest test suite
  Clarinet.toml           # Project configuration
  settings/
    Devnet.toml
    Testnet.toml
    Mainnet.toml
```

---

## Running Tests

Start a local Clarinet console session to interact with the contract manually:

```bash
clarinet console
```

Run the automated test suite:

```bash
clarinet test
```

### Example Console Interactions

Register an organization:

```clarity
(contract-call? .impactlens register-organization
  "Feed The Future"
  "Providing meals to underserved communities."
  "https://feedthefuture.org"
  "Ending hunger through community partnerships."
  "EIN-12-3456789")
```

Submit a fund report:

```clarity
(contract-call? .impactlens submit-fund-report
  u1
  u1
  "FY2025"
  u1000000
  u850000
  u80000
  u70000
  "QmXoypizjW3WknFiJnKLwHCnL72vedxjQkDDP1mXWo6uco"
  "Annual report for fiscal year 2025.")
```

Submit an outcome:

```clarity
(contract-call? .impactlens submit-outcome
  u1
  (some u1)
  "Meals Served Q1 2025"
  "Total meals provided to shelter residents in Q1."
  "Meals Served"
  u50000
  u48750
  "meals"
  "2025-Q1")
```

Submit a community review:

```clarity
(contract-call? .impactlens submit-review u1 u5 "Excellent transparency and accountability.")
```

Get an impact summary:

```clarity
(contract-call? .impactlens get-impact-summary u1)
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml`.
2. Ensure the deployer address holds enough STX for transaction fees.
3. Deploy using the Clarinet CLI:

```bash
clarinet deployments apply --devnet
```

For testnet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Record the deployed contract address. It will be referenced as `deployer-address.impactlens` in subsequent calls.

### Mainnet

1. Review and audit the contract thoroughly before mainnet deployment.
2. Configure `settings/Mainnet.toml` with your deployer principal.
3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. After deployment, use `add-verifier` to register accredited auditors before announcing the contract to organizations.

### Post-Deployment Checklist

- [ ] Verify the contract owner address matches the intended deployer
- [ ] Add at least one accredited verifier via `add-verifier`
- [ ] Confirm read-only functions return expected defaults using `get-counters`
- [ ] Register a test organization on testnet and walk through the full reporting and verification flow before promoting to mainnet

---

## Security Considerations

- **Single owner per principal.** Each Stacks address can register only one organization. Sybil resistance depends on off-chain identity verification during the status activation step performed by the contract owner.
- **Immutable financial history.** Once a fund report is submitted it cannot be deleted or edited. Organizations can only add new reports for new periods.
- **Verifier trust.** The security of the verification system depends on the integrity of the principals added via `add-verifier`. Treat verifier management with the same care as contract ownership.
- **Integer arithmetic.** All monetary values are unsigned integers. Callers should agree on a common denomination (such as microSTX) before interacting with the contract. There is no built-in denomination enforcement.
- **Score manipulation resistance.** Scores are calculated deterministically from submitted data. However, an organization could submit inflated figures. Third-party verifier attestation is the primary defense against misreported financials and outcomes.
- **Contract owner key.** The `CONTRACT-OWNER` constant is set at deploy time to `tx-sender`. Use a multisig or DAO-controlled address for production deployments to avoid a single point of failure.