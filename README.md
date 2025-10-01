# BitLend Protocol

**Bitcoin-Native P2P Lending Infrastructure**

BitLend is a decentralized peer-to-peer lending protocol built on **Stacks** and secured by **Bitcoin finality**. The protocol enables borrowers to collateralize loans using **STX, SIP-10 tokens, or NFTs**, while lenders earn yield through competitive and customizable loan terms.

By combining Bitcoin security with flexible lending primitives, BitLend bridges traditional lending mechanisms into decentralized finance.

---

## ✨ Key Features

* **Multi-asset collateral support**

  * Native STX
  * SIP-10 tokens (fungible tokens)
  * NFTs (with floor pricing enforcement)

* **Customizable loan terms**

  * Variable loan amounts
  * Interest rates (basis points per year)
  * Loan durations (up to ~1 year in blocks)

* **Automated loan lifecycle**

  * Funding and collateral management
  * Repayment with interest and platform fee handling
  * Liquidation of overdue loans

* **Reputation tracking**

  * Borrower and lender statistics (loans created, loans funded, total borrowed/lent)
  * Reputation scoring system to incentivize healthy participation

* **Protocol sustainability**

  * Configurable platform fees
  * Admin-controlled whitelisting for supported assets
  * Dynamic NFT floor price updates

---

## 🏛 System Overview

At its core, BitLend defines a **loan lifecycle**:

1. **Loan Creation**

   * Borrower specifies loan amount, collateral type, interest rate, and duration.
   * Collateral is transferred to the protocol contract (STX) or tracked for SIP-10/NFTs.

2. **Loan Funding**

   * A lender funds the loan in STX or SIP-10 tokens.
   * Loan status changes from `pending` → `active`.

3. **Repayment**

   * Borrower repays the principal plus accrued interest.
   * Lender receives repayment minus platform fee.
   * Collateral is returned to borrower.

4. **Liquidation**

   * If borrower fails to repay by loan maturity, lender may liquidate.
   * Lender claims the collateral.
   * Loan status changes to `liquidated`.

---

## 📐 Contract Architecture

The BitLend contract is structured into several logical layers:

### 1. **Constants & Configuration**

* Error codes for validation and access control.
* Asset type identifiers: STX, SIP-10, NFT.
* Protocol parameters (platform fee, loan duration, collateral ratio).

### 2. **Data Structures**

* **`loans` map**: Stores all loan metadata (borrower, lender, asset details, amounts, duration, status).
* **`user-stats` map**: Tracks per-user reputation and activity metrics.
* **`supported-sip10-tokens` map**: Whitelisted fungible tokens with decimals.
* **`supported-nft-collections` map**: Whitelisted NFT contracts with floor pricing.

### 3. **Core Logic**

* **Loan Creation**: Multiple entrypoints depending on collateral type (STX, SIP-10, NFT).
* **Loan Funding**: Separate flows for STX and SIP-10 token loans.
* **Repayment**: Handles principal, interest, fee distribution, and collateral release.
* **Liquidation**: Grants collateral to lender if loan is overdue.

### 4. **Reputation & Stats**

* Automatic updates to borrower/lender metrics after each loan action.
* Simple reputation scoring mechanism.

### 5. **Admin Controls**

* Whitelist/disable tokens and NFT collections.
* Update NFT floor pricing.
* Adjust protocol parameters (fees, collateral ratio).

---

## 🔄 Data Flow

```mermaid
flowchart TD

A[Borrower Creates Loan] -->|Collateral Locked| B[Loan Stored in Map]
B --> C[Lender Funds Loan]
C -->|STX/Token Transfer| D[Loan Status: Active]

D --> E[Borrower Repays Loan]
E -->|Interest + Fee| F[Lender Paid + Fee Sent to Protocol]
E --> G[Collateral Returned to Borrower]

D --> H[Loan Overdue]
H --> I[Lender Liquidates Loan]
I --> J[Collateral Transferred to Lender]
```

---

## ⚙️ Protocol Parameters

| Parameter              | Default Value | Description                              |
| ---------------------- | ------------- | ---------------------------------------- |
| `platform-fee`         | `u250` (2.5%) | Fee on repayment distributed to protocol |
| `max-loan-duration`    | `u52560`      | Max ~1 year in blocks                    |
| `min-collateral-ratio` | `u15000`      | 150% collateralization requirement       |

---

## 📖 Public Functions Overview

| Function                                | Description                                  |
| --------------------------------------- | -------------------------------------------- |
| `create-stx-loan`                       | Create STX loan backed by STX collateral     |
| `create-stx-loan-with-token-collateral` | Create STX loan with SIP-10 token collateral |
| `create-stx-loan-with-nft-collateral`   | Create STX loan with NFT collateral          |
| `create-token-loan`                     | Create SIP-10 token loan with STX collateral |
| `fund-stx-loan`                         | Lender funds an STX loan                     |
| `fund-token-loan`                       | Lender funds a token loan                    |
| `repay-loan`                            | Borrower repays loan with interest           |
| `liquidate-loan`                        | Lender liquidates overdue loan               |
| `get-loan`                              | Retrieve loan details by ID                  |
| `get-user-stats`                        | Retrieve borrower/lender statistics          |
| `is-loan-overdue`                       | Check if a loan is overdue                   |
| `add/remove-supported-sip10-token`      | Manage SIP-10 token whitelist                |
| `add/remove-supported-nft-collection`   | Manage NFT whitelist and floor pricing       |
| `set-platform-fee`                      | Update protocol fee                          |
| `set-min-collateral-ratio`              | Update minimum collateral ratio              |

---

## 🚀 Future Extensions

* Oracle integration for dynamic collateral valuations.
* DAO governance for parameter management.
* Cross-protocol composability with other DeFi primitives.
* Secondary market for loan trading.

---

## 📜 License

This project is released under the **MIT License**.
