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

;; Create STX loan with NFT as collateral
(define-public (create-stx-loan-with-nft-collateral 
  (amount uint) 
  (nft-contract principal) 
  (nft-id uint) 
  (interest-rate uint) 
  (duration uint))
  (begin
    ;; Validate input parameters
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> nft-id u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= interest-rate u100) (<= interest-rate u10000)) ERR-INVALID-INTEREST)
    (asserts! (and (> duration u0) (<= duration (var-get max-loan-duration))) ERR-INVALID-DURATION)
    (asserts! (not (is-eq nft-contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    
    (let (
      (collection-info-result (map-get? supported-nft-collections { contract: nft-contract }))
    )
      (asserts! (is-some collection-info-result) ERR-UNSUPPORTED-ASSET)
      (let (
        (collection-info (unwrap-panic collection-info-result))
        (floor-price (get floor-price collection-info))
      )
        (asserts! (get enabled collection-info) ERR-UNSUPPORTED-ASSET)
        (asserts! (> floor-price u0) ERR-INSUFFICIENT-COLLATERAL)
        (asserts! (>= floor-price amount) ERR-INSUFFICIENT-COLLATERAL)
        
        ;; Note: Actual NFT transfer requires trait implementation
        (create-loan-internal 
          amount 
          ASSET-TYPE-STX 
          none 
          floor-price 
          ASSET-TYPE-NFT 
          (some nft-contract) 
          (some nft-id) 
          interest-rate 
          duration
        )
      )
    )
  )
)

;; Create SIP-10 token loan with STX collateral
(define-public (create-token-loan 
  (token-contract principal) 
  (amount uint) 
  (collateral-stx uint) 
  (interest-rate uint) 
  (duration uint))
  (begin
    ;; Validate input parameters
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> collateral-stx u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= interest-rate u100) (<= interest-rate u10000)) ERR-INVALID-INTEREST)
    (asserts! (and (> duration u0) (<= duration (var-get max-loan-duration))) ERR-INVALID-DURATION)
    (asserts! (not (is-eq token-contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    
    (let (
      (token-info (unwrap! (map-get? supported-sip10-tokens { contract: token-contract }) ERR-UNSUPPORTED-ASSET))
    )
      (asserts! (get enabled token-info) ERR-UNSUPPORTED-ASSET)
      
      (try! (stx-transfer? collateral-stx tx-sender (as-contract tx-sender)))
      (create-loan-internal 
        amount 
        ASSET-TYPE-SIP10 
        (some token-contract) 
        collateral-stx 
        ASSET-TYPE-STX 
        none 
        none 
        interest-rate 
        duration
      )
    )
  )
)

;; ========================================
;; PUBLIC FUNCTIONS - Loan Funding
;; ========================================

;; Fund an STX loan as a lender
(define-public (fund-stx-loan (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
    (loan (unwrap! (map-get? loans loan-key) ERR-NOT-FOUND))
    (borrower (get borrower loan))
    (amount (get amount loan))
    (current-block stacks-block-height)
  )
    ;; Validate loan state
    (asserts! (> loan-id u0) ERR-INVALID-AMOUNT)
    (asserts! (<= loan-id (var-get loan-counter)) ERR-NOT-FOUND)
    (asserts! (is-eq (get status loan) "pending") ERR-ALREADY-FUNDED)
    (asserts! (not (is-eq tx-sender borrower)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get loan-asset-type loan) ASSET-TYPE-STX) ERR-UNSUPPORTED-ASSET)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> (get collateral-amount loan) u0) ERR-INVALID-AMOUNT)
    
    ;; Transfer loan amount to borrower
    (try! (stx-transfer? amount tx-sender borrower))
    
    ;; Update loan status
    (map-set loans
      loan-key
      (merge loan {
        lender: (some tx-sender),
        funded-at: (some current-block),
        status: "active"
      })
    )
    
    (update-user-stats tx-sender u0 u1 u0 amount)
    (ok true)
  )
)

;; Fund a token loan as a lender
(define-public (fund-token-loan (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
    (loan (unwrap! (map-get? loans loan-key) ERR-NOT-FOUND))
    (borrower (get borrower loan))
    (amount (get amount loan))
    (current-block stacks-block-height)
  )
    ;; Validate loan state
    (asserts! (> loan-id u0) ERR-INVALID-AMOUNT)
    (asserts! (<= loan-id (var-get loan-counter)) ERR-NOT-FOUND)
    (asserts! (is-eq (get status loan) "pending") ERR-ALREADY-FUNDED)
    (asserts! (not (is-eq tx-sender borrower)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get loan-asset-type loan) ASSET-TYPE-SIP10) ERR-UNSUPPORTED-ASSET)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> (get collateral-amount loan) u0) ERR-INVALID-AMOUNT)
    
    ;; Note: Actual token transfer requires trait implementation
    (map-set loans
      loan-key
      (merge loan {
        lender: (some tx-sender),
        funded-at: (some current-block),
        status: "active"
      })
    )
    
    (update-user-stats tx-sender u0 u1 u0 u0)
    (ok true)
  )
)

;; ========================================
;; PUBLIC FUNCTIONS - Loan Repayment
;; ========================================

;; Repay an active loan with interest
(define-public (repay-loan (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
    (loan (unwrap! (map-get? loans loan-key) ERR-NOT-FOUND))
    (borrower (get borrower loan))
    (lender (unwrap! (get lender loan) ERR-LOAN-NOT-FUNDED))
    (amount (get amount loan))
    (interest-rate (get interest-rate loan))
    (duration (get duration loan))
    (funded-at (unwrap! (get funded-at loan) ERR-LOAN-NOT-FUNDED))
    (current-block stacks-block-height)
    (blocks-elapsed (- current-block funded-at))
    (interest-amount (calculate-interest amount interest-rate blocks-elapsed duration))
    (total-repayment (+ amount interest-amount))
    (platform-fee-amount (/ (* total-repayment (var-get platform-fee)) u10000))
    (lender-payment (- total-repayment platform-fee-amount))
  )
    ;; Validate loan state
    (asserts! (> loan-id u0) ERR-INVALID-AMOUNT)
    (asserts! (<= loan-id (var-get loan-counter)) ERR-NOT-FOUND)
    (asserts! (is-eq tx-sender borrower) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status loan) "active") ERR-LOAN-NOT-ACTIVE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> duration u0) ERR-INVALID-DURATION)
    (asserts! (and (>= interest-rate u100) (<= interest-rate u10000)) ERR-INVALID-INTEREST)
    (asserts! (> total-repayment u0) ERR-INVALID-AMOUNT)
    (asserts! (> lender-payment u0) ERR-INVALID-AMOUNT)
    (asserts! (> (get collateral-amount loan) u0) ERR-INVALID-AMOUNT)
    
    ;; Handle STX loan repayment
    (if (is-eq (get loan-asset-type loan) ASSET-TYPE-STX)
      (begin
        (asserts! (> lender-payment u0) ERR-INVALID-AMOUNT)
        (asserts! (>= platform-fee-amount u0) ERR-INVALID-AMOUNT)
        (try! (stx-transfer? lender-payment tx-sender lender))
        (if (> platform-fee-amount u0)
          (try! (stx-transfer? platform-fee-amount tx-sender CONTRACT-OWNER))
          true
        )
      )
      ;; Token loan repayment requires trait implementation
      true
    )
    
    ;; Return collateral based on type
    (if (is-eq (get collateral-asset-type loan) ASSET-TYPE-STX)
      (let (
        (collateral-amt (get collateral-amount loan))
      )
        (asserts! (> collateral-amt u0) ERR-INVALID-AMOUNT)
        (try! (as-contract (stx-transfer? collateral-amt tx-sender borrower)))
      )
      ;; Other collateral types require trait implementation
      true
    )
    
    ;; Update loan status
    (map-set loans
      loan-key
      (merge loan {
        repaid-at: (some current-block),
        status: "repaid"
      })
    )
    
    (update-user-stats borrower u0 u0 amount u0)
    (ok total-repayment)
  )
)

;; ========================================
;; PUBLIC FUNCTIONS - Loan Liquidation
;; ========================================

;; Liquidate an overdue loan and claim collateral
(define-public (liquidate-loan (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
    (loan (unwrap! (map-get? loans loan-key) ERR-NOT-FOUND))
    (lender (unwrap! (get lender loan) ERR-LOAN-NOT-FUNDED))
    (funded-at (unwrap! (get funded-at loan) ERR-LOAN-NOT-FUNDED))
    (duration (get duration loan))
    (current-block stacks-block-height)
    (due-block (+ funded-at duration))
  )
    ;; Validate loan state and authorization
    (asserts! (> loan-id u0) ERR-INVALID-AMOUNT)
    (asserts! (<= loan-id (var-get loan-counter)) ERR-NOT-FOUND)
    (asserts! (is-eq tx-sender lender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status loan) "active") ERR-LOAN-NOT-ACTIVE)
    (asserts! (> duration u0) ERR-INVALID-DURATION)
    (asserts! (> (get collateral-amount loan) u0) ERR-INVALID-AMOUNT)
    (asserts! (>= current-block due-block) ERR-LOAN-OVERDUE)
    
    ;; Transfer collateral to lender
    (if (is-eq (get collateral-asset-type loan) ASSET-TYPE-STX)
      (let (
        (collateral-amt (get collateral-amount loan))
      )
        (asserts! (> collateral-amt u0) ERR-INVALID-AMOUNT)
        (try! (as-contract (stx-transfer? collateral-amt tx-sender lender)))
      )
      ;; Other collateral types require trait implementation
      true
    )
    
    ;; Update loan status
    (map-set loans
      loan-key
      (merge loan {
        status: "liquidated"
      })
    )
    
    (ok true)
  )
)

;; ========================================
;; READ-ONLY FUNCTIONS - Data Retrieval
;; ========================================

;; Retrieve loan details by ID
(define-read-only (get-loan (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
  )
    (asserts! (> loan-id u0) (err ERR-INVALID-AMOUNT))
    (asserts! (<= loan-id (var-get loan-counter)) (err ERR-NOT-FOUND))
    (ok (map-get? loans loan-key))
  )
)

;; Retrieve user statistics and reputation
(define-read-only (get-user-stats (user principal))
  (default-to
    { 
      loans-created: u0, 
      loans-funded: u0, 
      total-borrowed-stx: u0, 
      total-lent-stx: u0, 
      reputation-score: u0 
    }
    (map-get? user-stats { user: user })
  )
)

;; Calculate interest for a given loan
(define-read-only (calculate-interest 
  (principal-amount uint) 
  (rate uint) 
  (blocks-elapsed uint) 
  (total-duration uint))
  (begin
    ;; Validate parameters
    (asserts! (> principal-amount u0) u0)
    (asserts! (and (>= rate u100) (<= rate u10000)) u0)
    (asserts! (> total-duration u0) u0)
    
    (let (
      (annual-interest (/ (* principal-amount rate) u10000))
      (time-factor (/ (* blocks-elapsed u10000) total-duration))
      (proportional-interest (/ (* annual-interest time-factor) u10000))
    )
      proportional-interest
    )
  )
)

;; Get protocol-wide statistics
(define-read-only (get-platform-stats)
  {
    total-loans: (var-get loan-counter),
    platform-fee: (var-get platform-fee),
    max-duration: (var-get max-loan-duration),
    min-collateral-ratio: (var-get min-collateral-ratio)
  }
)

;; Check if a loan is past its due date
(define-read-only (is-loan-overdue (loan-id uint))
  (let (
    (loan-key { loan-id: loan-id })
  )
    (if (and (> loan-id u0) (<= loan-id (var-get loan-counter)))
      (match (map-get? loans loan-key)
        loan
        (match (get funded-at loan)
          funded-block
          (let (
            (duration (get duration loan))
            (due-block (+ funded-block duration))
            (current-block stacks-block-height)
          )
            (and (> duration u0) (>= current-block due-block))
          )
          false
        )
        false
      )
      false
    )
  )
)

;; Get SIP-10 token information
(define-read-only (get-supported-sip10-token (contract principal))
  (map-get? supported-sip10-tokens { contract: contract })
)

;; Get NFT collection information
(define-read-only (get-supported-nft-collection (contract principal))
  (map-get? supported-nft-collections { contract: contract })
)

;; ========================================
;; ADMIN FUNCTIONS - Protocol Management
;; ========================================

;; Whitelist a SIP-10 token for use as collateral
(define-public (add-supported-sip10-token (contract principal) (decimals uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (is-eq contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    (asserts! (> decimals u0) ERR-INVALID-AMOUNT)
    (asserts! (<= decimals u18) ERR-INVALID-AMOUNT)
    
    (map-set supported-sip10-tokens
      { contract: contract }
      { enabled: true, decimals: decimals }
    )
    (ok true)
  )
)

;; Remove a SIP-10 token from whitelist
(define-public (remove-supported-sip10-token (contract principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (is-eq contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    
    (map-set supported-sip10-tokens
      { contract: contract }
      { enabled: false, decimals: u0 }
    )
    (ok true)
  )
)

;; Whitelist an NFT collection for use as collateral
(define-public (add-supported-nft-collection (contract principal) (floor-price uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (is-eq contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    (asserts! (> floor-price u0) ERR-INVALID-AMOUNT)
    
    (map-set supported-nft-collections
      { contract: contract }
      { enabled: true, floor-price: floor-price }
    )
    (ok true)
  )
)

;; Update NFT collection floor price
(define-public (update-nft-floor-price (contract principal) (new-floor-price uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (is-eq contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    (asserts! (> new-floor-price u0) ERR-INVALID-AMOUNT)
    (asserts! (is-some (map-get? supported-nft-collections { contract: contract })) ERR-NOT-FOUND)
    
    (map-set supported-nft-collections
      { contract: contract }
      { enabled: true, floor-price: new-floor-price }
    )
    (ok true)
  )
)

;; Remove an NFT collection from whitelist
(define-public (remove-supported-nft-collection (contract principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (is-eq contract tx-sender)) ERR-INVALID-TOKEN-CONTRACT)
    
    (map-set supported-nft-collections
      { contract: contract }
      { enabled: false, floor-price: u0 }
    )
    (ok true)
  )
)

;; Update protocol platform fee
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= new-fee u1000) ERR-INVALID-AMOUNT)
    (var-set platform-fee new-fee)
    (ok true)
  )
)

;; Update minimum collateral ratio requirement
(define-public (set-min-collateral-ratio (new-ratio uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (>= new-ratio u10000) ERR-INVALID-AMOUNT)
    (var-set min-collateral-ratio new-ratio)
    (ok true)
  )
)