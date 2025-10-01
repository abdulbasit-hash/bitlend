;; BitLend Protocol
;; Bitcoin-Native P2P Lending Infrastructure
;; 
;; BitLend revolutionizes decentralized finance on Bitcoin's Layer 2 by enabling
;; trustless peer-to-peer lending with unprecedented flexibility. Borrowers can
;; collateralize loans using STX, SIP-10 tokens, or NFTs, while lenders earn
;; competitive yields through customizable interest rates and loan terms.
;;
;; Core Features:
;; - Multi-asset collateral support (STX, SIP-10 tokens, NFTs)
;; - Flexible loan parameters with custom interest rates and durations
;; - Automated liquidation mechanism for overdue loans
;; - Reputation-based user statistics tracking
;; - Platform fee distribution to support protocol sustainability
;; - Admin controls for asset whitelisting and risk management
;;
;; Built on Stacks, secured by Bitcoin's finality, BitLend brings traditional
;; lending mechanisms to the decentralized economy while maintaining the security
;; and composability that DeFi users demand.

;; ========================================
;; CONSTANTS - Error Codes & Asset Types
;; ========================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-UNAUTHORIZED (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-LOAN-NOT-ACTIVE (err u104))
(define-constant ERR-LOAN-NOT-FUNDED (err u105))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u106))
(define-constant ERR-LOAN-OVERDUE (err u107))
(define-constant ERR-ALREADY-FUNDED (err u108))
(define-constant ERR-INVALID-DURATION (err u109))
(define-constant ERR-INVALID-INTEREST (err u110))
(define-constant ERR-UNSUPPORTED-ASSET (err u111))
(define-constant ERR-INVALID-COLLATERAL-TYPE (err u112))
(define-constant ERR-NFT-TRANSFER-FAILED (err u113))
(define-constant ERR-TOKEN-TRANSFER-FAILED (err u114))
(define-constant ERR-INVALID-TOKEN-CONTRACT (err u115))

;; Asset type identifiers
(define-constant ASSET-TYPE-STX u1)
(define-constant ASSET-TYPE-SIP10 u2)
(define-constant ASSET-TYPE-NFT u3)

;; ========================================
;; DATA VARIABLES - Protocol Configuration
;; ========================================

(define-data-var loan-counter uint u0)
(define-data-var platform-fee uint u250)              ;; 2.5% in basis points
(define-data-var max-loan-duration uint u52560)       ;; ~1 year in blocks (~10 min/block)
(define-data-var min-collateral-ratio uint u15000)    ;; 150% in basis points

;; ========================================
;; DATA MAPS - Asset Management
;; ========================================

;; Whitelist for supported SIP-10 token contracts
(define-map supported-sip10-tokens
  { contract: principal }
  { enabled: bool, decimals: uint }
)

;; Whitelist for supported NFT collections with floor pricing
(define-map supported-nft-collections
  { contract: principal }
  { enabled: bool, floor-price: uint }  ;; Floor price in STX microunits
)

;; ========================================
;; DATA MAPS - Loan & User Management
;; ========================================

;; Core loan data structure
(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    lender: (optional principal),
    amount: uint,
    loan-asset-type: uint,
    loan-asset-contract: (optional principal),
    collateral-amount: uint,
    collateral-asset-type: uint,
    collateral-asset-contract: (optional principal),
    collateral-nft-id: (optional uint),
    interest-rate: uint,                    ;; Basis points per year
    duration: uint,                          ;; Loan duration in blocks
    funded-at: (optional uint),
    repaid-at: (optional uint),
    status: (string-ascii 20)
  }
)

;; User activity and reputation tracking
(define-map user-stats
  { user: principal }
  {
    loans-created: uint,
    loans-funded: uint,
    total-borrowed-stx: uint,
    total-lent-stx: uint,
    reputation-score: uint
  }
)

;; ========================================
;; PRIVATE FUNCTIONS - Internal Operations
;; ========================================

;; Update user statistics and reputation score
(define-private (update-user-stats 
  (user principal) 
  (loans-created uint) 
  (loans-funded uint) 
  (borrowed uint) 
  (lent uint))
  (let (
    (current-stats (default-to
      { 
        loans-created: u0, 
        loans-funded: u0, 
        total-borrowed-stx: u0, 
        total-lent-stx: u0, 
        reputation-score: u0 
      }
      (map-get? user-stats { user: user })
    ))
    (new-reputation (+ (get reputation-score current-stats) (+ loans-created loans-funded)))
  )
    (map-set user-stats
      { user: user }
      {
        loans-created: (+ (get loans-created current-stats) loans-created),
        loans-funded: (+ (get loans-funded current-stats) loans-funded),
        total-borrowed-stx: (+ (get total-borrowed-stx current-stats) borrowed),
        total-lent-stx: (+ (get total-lent-stx current-stats) lent),
        reputation-score: new-reputation
      }
    )
  )
)

;; Internal loan creation with comprehensive validation
(define-private (create-loan-internal 
  (amount uint) 
  (loan-asset-type uint) 
  (loan-asset-contract (optional principal))
  (collateral-amount uint) 
  (collateral-asset-type uint) 
  (collateral-asset-contract (optional principal)) 
  (collateral-nft-id (optional uint))
  (interest-rate uint) 
  (duration uint))
  (let (
    (loan-id (+ (var-get loan-counter) u1))
    (loan-key { loan-id: loan-id })
  )
    ;; Validate asset types
    (asserts! 
      (or (is-eq loan-asset-type ASSET-TYPE-STX) (is-eq loan-asset-type ASSET-TYPE-SIP10)) 
      ERR-UNSUPPORTED-ASSET)
    (asserts! 
      (or 
        (is-eq collateral-asset-type ASSET-TYPE-STX) 
        (is-eq collateral-asset-type ASSET-TYPE-SIP10) 
        (is-eq collateral-asset-type ASSET-TYPE-NFT)) 
      ERR-INVALID-COLLATERAL-TYPE)
    
    ;; Validate collateral amount
    (asserts! (> collateral-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Handle STX collateral transfer
    (if (is-eq collateral-asset-type ASSET-TYPE-STX)
      (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
      true
    )
    
    ;; Create loan record
    (map-set loans
      loan-key
      {
        borrower: tx-sender,
        lender: none,
        amount: amount,
        loan-asset-type: loan-asset-type,
        loan-asset-contract: loan-asset-contract,
        collateral-amount: collateral-amount,
        collateral-asset-type: collateral-asset-type,
        collateral-asset-contract: collateral-asset-contract,
        collateral-nft-id: collateral-nft-id,
        interest-rate: interest-rate,
        duration: duration,
        funded-at: none,
        repaid-at: none,
        status: "pending"
      }
    )
    
    ;; Update user statistics
    (update-user-stats tx-sender u1 u0 u0 u0)
    (var-set loan-counter loan-id)
    (ok loan-id)
  )
)

;; ========================================
;; PUBLIC FUNCTIONS - Loan Creation
;; ========================================

;; Create a standard STX loan with STX collateral
(define-public (create-stx-loan 
  (amount uint) 
  (collateral uint) 
  (interest-rate uint) 
  (duration uint))
  (begin
    ;; Validate input parameters
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> collateral u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= interest-rate u100) (<= interest-rate u10000)) ERR-INVALID-INTEREST)
    (asserts! (and (> duration u0) (<= duration (var-get max-loan-duration))) ERR-INVALID-DURATION)
    
    (create-loan-internal 
      amount 
      ASSET-TYPE-STX 
      none 
      collateral 
      ASSET-TYPE-STX 
      none 
      none 
      interest-rate 
      duration
    )
  )
)

;; Create STX loan with SIP-10 token as collateral
(define-public (create-stx-loan-with-token-collateral 
  (amount uint) 
  (collateral-amount uint) 
  (collateral-token-contract principal) 
  (interest-rate uint) 
  (duration uint))
  (begin
    ;; Validate input parameters
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> collateral-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= interest-rate u100) (<= interest-rate u10000)) ERR-INVALID-INTEREST)
    (asserts! (and (> duration u0) (<= duration (var-get max-loan-duration))) ERR-INVALID-DURATION)
    (asserts! (not (is-eq collateral-token-contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    
    (let (
      (token-info-result (map-get? supported-sip10-tokens { contract: collateral-token-contract }))
    )
      (asserts! (is-some token-info-result) ERR-UNSUPPORTED-ASSET)
      (let (
        (token-info (unwrap-panic token-info-result))
      )
        (asserts! (get enabled token-info) ERR-UNSUPPORTED-ASSET)
        
        ;; Note: Actual token transfer requires trait implementation
        (create-loan-internal 
          amount 
          ASSET-TYPE-STX 
          none 
          collateral-amount 
          ASSET-TYPE-SIP10 
          (some collateral-token-contract) 
          none 
          interest-rate 
          duration
        )
      )
    )
  )
)