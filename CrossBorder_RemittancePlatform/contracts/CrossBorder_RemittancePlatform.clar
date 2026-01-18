;; Cross-Border Remittance Platform
;; Enables low-fee international money transfers with multi-hop routing and compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-transfer-failed (err u106))
(define-constant err-kyc-required (err u107))
(define-constant err-limit-exceeded (err u108))
(define-constant err-beneficiary-not-whitelisted (err u109))
(define-constant err-corridor-not-active (err u110))
(define-constant err-invalid-rate (err u111))
(define-constant err-pool-insufficient (err u112))
(define-constant err-transfer-pending (err u113))
(define-constant err-invalid-status (err u114))
(define-constant err-max-hops-exceeded (err u115))

;; Transfer statuses
(define-constant status-pending u1)
(define-constant status-processing u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)
(define-constant status-failed u5)

;; KYC Tiers
(define-constant tier-unverified u0)
(define-constant tier-basic u1)
(define-constant tier-verified u2)
(define-constant tier-premium u3)

;; Data Variables
(define-data-var platform-fee-percentage uint u100) ;; 1% (100/10000)
(define-data-var next-transfer-id uint u1)
(define-data-var next-corridor-id uint u1)
(define-data-var total-platform-revenue uint u0)
(define-data-var min-transfer-amount uint u10000) ;; 0.01 STX
(define-data-var max-hops uint u3)

;; Data Maps

;; User KYC and compliance data
(define-map user-profiles
  { user: principal }
  {
    kyc-tier: uint,
    daily-limit: uint,
    monthly-limit: uint,
    total-sent-today: uint,
    total-sent-month: uint,
    last-reset-day: uint,
    last-reset-month: uint,
    is-blocked: bool,
    registration-time: uint
  }
)

;; Whitelisted beneficiaries per user
(define-map whitelisted-beneficiaries
  { sender: principal, beneficiary: principal }
  {
    nickname: (string-ascii 50),
    added-at: uint,
    total-sent: uint,
    is-active: bool
  }
)

;; Currency corridors (e.g., USD->NGN, STX->BTC)
(define-map currency-corridors
  { corridor-id: uint }
  {
    from-currency: (string-ascii 10),
    to-currency: (string-ascii 10),
    exchange-rate: uint, ;; Rate in basis points (10000 = 1:1)
    fee-percentage: uint, ;; In basis points
    liquidity-pool: uint,
    is-active: bool,
    total-volume: uint,
    created-at: uint,
    operator: principal
  }
)

;; Corridor lookup by currency pair
(define-map corridor-lookup
  { from-currency: (string-ascii 10), to-currency: (string-ascii 10) }
  { corridor-id: uint }
)

;; Transfer records
(define-map transfers
  { transfer-id: uint }
  {
    sender: principal,
    beneficiary: principal,
    amount: uint,
    fee: uint,
    exchange-rate: uint,
    expected-payout: uint,
    from-currency: (string-ascii 10),
    to-currency: (string-ascii 10),
    corridor-id: uint,
    status: uint,
    created-at: uint,
    completed-at: uint,
    reference-number: (string-ascii 20),
    purpose: (string-ascii 100)
  }
)

;; Multi-hop routing paths
(define-map transfer-routes
  { transfer-id: uint }
  {
    hops: (list 3 uint), ;; List of corridor IDs
    total-hops: uint
  }
)

;; Liquidity provider positions
(define-map liquidity-positions
  { provider: principal, corridor-id: uint }
  {
    amount: uint,
    earnings: uint,
    added-at: uint
  }
)

;; Daily/Monthly volume tracking per corridor
(define-map corridor-volume
  { corridor-id: uint, period: uint }
  {
    volume: uint,
    transaction-count: uint
  }
)

;; Batch transfers for cost efficiency
(define-map batch-transfers
  { batch-id: uint }
  {
    transfer-ids: (list 10 uint),
    total-amount: uint,
    status: uint,
    created-at: uint
  }
)

;; Read-only functions

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-transfer (transfer-id uint))
  (map-get? transfers { transfer-id: transfer-id })
)

(define-read-only (get-corridor (corridor-id uint))
  (map-get? currency-corridors { corridor-id: corridor-id })
)

(define-read-only (get-corridor-by-pair (from-currency (string-ascii 10)) (to-currency (string-ascii 10)))
  (match (map-get? corridor-lookup { from-currency: from-currency, to-currency: to-currency })
    corridor-data (get-corridor (get corridor-id corridor-data))
    none
  )
)

(define-read-only (get-beneficiary-info (sender principal) (beneficiary principal))
  (map-get? whitelisted-beneficiaries { sender: sender, beneficiary: beneficiary })
)

(define-read-only (get-liquidity-position (provider principal) (corridor-id uint))
  (map-get? liquidity-positions { provider: provider, corridor-id: corridor-id })
)

(define-read-only (get-transfer-route (transfer-id uint))
  (map-get? transfer-routes { transfer-id: transfer-id })
)

(define-read-only (calculate-fees (amount uint) (corridor-id uint))
  (let
    (
      (corridor (unwrap! (get-corridor corridor-id) err-not-found))
      (corridor-fee (/ (* amount (get fee-percentage corridor)) u10000))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u10000))
    )
    (ok { 
      corridor-fee: corridor-fee,
      platform-fee: platform-fee,
      total-fee: (+ corridor-fee platform-fee)
    })
  )
)

(define-read-only (estimate-payout (amount uint) (corridor-id uint))
  (let
    (
      (corridor (unwrap! (get-corridor corridor-id) err-not-found))
      (fees (unwrap! (calculate-fees amount corridor-id) err-invalid-amount))
      (amount-after-fees (- amount (get total-fee fees)))
      (payout (/ (* amount-after-fees (get exchange-rate corridor)) u10000))
    )
    (ok payout)
  )
)

(define-read-only (get-platform-stats)
  (ok {
    total-revenue: (var-get total-platform-revenue),
    platform-fee: (var-get platform-fee-percentage),
    next-transfer-id: (var-get next-transfer-id),
    min-transfer: (var-get min-transfer-amount)
  })
)

;; Private functions

(define-private (get-current-period)
  (/ stacks-block-height u144) ;; Roughly daily blocks
)

(define-private (get-current-month)
  (/ stacks-block-height u4320) ;; Roughly monthly blocks
)

(define-private (reset-daily-limits (user principal) (profile (tuple 
    (kyc-tier uint) (daily-limit uint) (monthly-limit uint)
    (total-sent-today uint) (total-sent-month uint)
    (last-reset-day uint) (last-reset-month uint)
    (is-blocked bool) (registration-time uint))))
  (let
    (
      (current-day (get-current-period))
      (current-month (get-current-month))
    )
    (if (> current-day (get last-reset-day profile))
      (merge profile { 
        total-sent-today: u0,
        last-reset-day: current-day
      })
      (if (> current-month (get last-reset-month profile))
        (merge profile {
          total-sent-month: u0,
          last-reset-month: current-month,
          total-sent-today: u0,
          last-reset-day: current-day
        })
        profile
      )
    )
  )
)

(define-private (update-corridor-volume (corridor-id uint) (amount uint))
  (let
    (
      (period (get-current-period))
      (current-volume (default-to 
        { volume: u0, transaction-count: u0 }
        (map-get? corridor-volume { corridor-id: corridor-id, period: period })))
    )
    (map-set corridor-volume
      { corridor-id: corridor-id, period: period }
      {
        volume: (+ (get volume current-volume) amount),
        transaction-count: (+ (get transaction-count current-volume) u1)
      }
    )
    true
  )
)

;; Public functions

;; Register user with KYC tier
(define-public (register-user (kyc-tier uint))
  (let
    (
      (daily-limit (if (is-eq kyc-tier tier-basic) u1000000
                    (if (is-eq kyc-tier tier-verified) u10000000
                    (if (is-eq kyc-tier tier-premium) u100000000
                    u100000)))) ;; Unverified: 0.1 STX
      (monthly-limit (* daily-limit u30))
    )
    (asserts! (is-none (get-user-profile tx-sender)) err-already-exists)
    
    (map-set user-profiles
      { user: tx-sender }
      {
        kyc-tier: kyc-tier,
        daily-limit: daily-limit,
        monthly-limit: monthly-limit,
        total-sent-today: u0,
        total-sent-month: u0,
        last-reset-day: (get-current-period),
        last-reset-month: (get-current-month),
        is-blocked: false,
        registration-time: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Whitelist a beneficiary
(define-public (add-beneficiary (beneficiary principal) (nickname (string-ascii 50)))
  (begin
    (asserts! (is-some (get-user-profile tx-sender)) err-kyc-required)
    (asserts! (is-none (get-beneficiary-info tx-sender beneficiary)) err-already-exists)
    
    (map-set whitelisted-beneficiaries
      { sender: tx-sender, beneficiary: beneficiary }
      {
        nickname: nickname,
        added-at: stacks-block-height,
        total-sent: u0,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Create a currency corridor
(define-public (create-corridor 
  (from-currency (string-ascii 10))
  (to-currency (string-ascii 10))
  (exchange-rate uint)
  (fee-percentage uint))
  (let
    (
      (corridor-id (var-get next-corridor-id))
    )
    (asserts! (> exchange-rate u0) err-invalid-rate)
    (asserts! (<= fee-percentage u1000) err-invalid-rate) ;; Max 10%
    
    (map-set currency-corridors
      { corridor-id: corridor-id }
      {
        from-currency: from-currency,
        to-currency: to-currency,
        exchange-rate: exchange-rate,
        fee-percentage: fee-percentage,
        liquidity-pool: u0,
        is-active: true,
        total-volume: u0,
        created-at: stacks-block-height,
        operator: tx-sender
      }
    )
    
    (map-set corridor-lookup
      { from-currency: from-currency, to-currency: to-currency }
      { corridor-id: corridor-id }
    )
    
    (var-set next-corridor-id (+ corridor-id u1))
    (ok corridor-id)
  )
)

;; Add liquidity to a corridor
(define-public (add-liquidity (corridor-id uint) (amount uint))
  (let
    (
      (corridor (unwrap! (get-corridor corridor-id) err-not-found))
      (current-position (default-to
        { amount: u0, earnings: u0, added-at: stacks-block-height }
        (get-liquidity-position tx-sender corridor-id)))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get is-active corridor) err-corridor-not-active)
    
    ;; Transfer liquidity to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update corridor liquidity pool
    (map-set currency-corridors
      { corridor-id: corridor-id }
      (merge corridor { liquidity-pool: (+ (get liquidity-pool corridor) amount) })
    )
    
    ;; Update provider position
    (map-set liquidity-positions
      { provider: tx-sender, corridor-id: corridor-id }
      (merge current-position { amount: (+ (get amount current-position) amount) })
    )
    
    (ok true)
  )
)

;; Send remittance
(define-public (send-remittance
  (beneficiary principal)
  (amount uint)
  (corridor-id uint)
  (reference-number (string-ascii 20))
  (purpose (string-ascii 100)))
  (let
    (
      (transfer-id (var-get next-transfer-id))
      (sender-profile (unwrap! (get-user-profile tx-sender) err-kyc-required))
      (corridor (unwrap! (get-corridor corridor-id) err-not-found))
      (beneficiary-info (get-beneficiary-info tx-sender beneficiary))
      (updated-profile (reset-daily-limits tx-sender sender-profile))
      (fees (unwrap! (calculate-fees amount corridor-id) err-invalid-amount))
      (total-charge (+ amount (get total-fee fees)))
      (expected-payout (unwrap! (estimate-payout amount corridor-id) err-invalid-amount))
    )
    ;; Validations
    (asserts! (not (get is-blocked updated-profile)) err-unauthorized)
    (asserts! (get is-active corridor) err-corridor-not-active)
    (asserts! (>= amount (var-get min-transfer-amount)) err-invalid-amount)
    (asserts! (is-some beneficiary-info) err-beneficiary-not-whitelisted)
    (asserts! (get is-active (unwrap-panic beneficiary-info)) err-beneficiary-not-whitelisted)
    
    ;; Check limits
    (asserts! (<= (+ (get total-sent-today updated-profile) amount) 
                  (get daily-limit updated-profile)) err-limit-exceeded)
    (asserts! (<= (+ (get total-sent-month updated-profile) amount)
                  (get monthly-limit updated-profile)) err-limit-exceeded)
    
    ;; Check corridor liquidity
    (asserts! (>= (get liquidity-pool corridor) expected-payout) err-pool-insufficient)
    
    ;; Transfer funds from sender
    (try! (stx-transfer? total-charge tx-sender (as-contract tx-sender)))
    
    ;; Update platform revenue
    (var-set total-platform-revenue 
      (+ (var-get total-platform-revenue) (get platform-fee fees)))
    
    ;; Create transfer record
    (map-set transfers
      { transfer-id: transfer-id }
      {
        sender: tx-sender,
        beneficiary: beneficiary,
        amount: amount,
        fee: (get total-fee fees),
        exchange-rate: (get exchange-rate corridor),
        expected-payout: expected-payout,
        from-currency: (get from-currency corridor),
        to-currency: (get to-currency corridor),
        corridor-id: corridor-id,
        status: status-pending,
        created-at: stacks-block-height,
        completed-at: u0,
        reference-number: reference-number,
        purpose: purpose
      }
    )
    
    ;; Update user limits
    (map-set user-profiles
      { user: tx-sender }
      (merge updated-profile {
        total-sent-today: (+ (get total-sent-today updated-profile) amount),
        total-sent-month: (+ (get total-sent-month updated-profile) amount)
      })
    )
    
    ;; Update beneficiary stats
    (map-set whitelisted-beneficiaries
      { sender: tx-sender, beneficiary: beneficiary }
      (merge (unwrap-panic beneficiary-info) {
        total-sent: (+ (get total-sent (unwrap-panic beneficiary-info)) amount)
      })
    )
    
    ;; Update corridor volume
    (update-corridor-volume corridor-id amount)
    
    ;; Update corridor total volume
    (map-set currency-corridors
      { corridor-id: corridor-id }
      (merge corridor { total-volume: (+ (get total-volume corridor) amount) })
    )
    
    (var-set next-transfer-id (+ transfer-id u1))
    (ok transfer-id)
  )
)

;; Complete transfer (operator only)
(define-public (complete-transfer (transfer-id uint))
  (let
    (
      (transfer (unwrap! (get-transfer transfer-id) err-not-found))
      (corridor (unwrap! (get-corridor (get corridor-id transfer)) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator corridor)) err-unauthorized)
    (asserts! (is-eq (get status transfer) status-pending) err-invalid-status)
    
    ;; Update corridor liquidity (deduct payout)
    (map-set currency-corridors
      { corridor-id: (get corridor-id transfer) }
      (merge corridor { 
        liquidity-pool: (- (get liquidity-pool corridor) (get expected-payout transfer))
      })
    )
    
    ;; Transfer to beneficiary
    (try! (as-contract (stx-transfer? (get expected-payout transfer) tx-sender (get beneficiary transfer))))
    
    ;; Update transfer status
    (map-set transfers
      { transfer-id: transfer-id }
      (merge transfer {
        status: status-completed,
        completed-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Cancel pending transfer
(define-public (cancel-transfer (transfer-id uint))
  (let
    (
      (transfer (unwrap! (get-transfer transfer-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get sender transfer)) err-unauthorized)
    (asserts! (is-eq (get status transfer) status-pending) err-invalid-status)
    
    ;; Refund sender
    (try! (as-contract (stx-transfer? 
      (+ (get amount transfer) (get fee transfer))
      tx-sender
      (get sender transfer))))
    
    ;; Update transfer status
    (map-set transfers
      { transfer-id: transfer-id }
      (merge transfer { status: status-cancelled })
    )
    
    (ok true)
  )
)

;; Update KYC tier (owner only)
(define-public (update-user-kyc (user principal) (new-tier uint))
  (let
    (
      (profile (unwrap! (get-user-profile user) err-not-found))
      (new-daily-limit (if (is-eq new-tier tier-basic) u1000000
                        (if (is-eq new-tier tier-verified) u10000000
                        (if (is-eq new-tier tier-premium) u100000000
                        u100000))))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set user-profiles
      { user: user }
      (merge profile {
        kyc-tier: new-tier,
        daily-limit: new-daily-limit,
        monthly-limit: (* new-daily-limit u30)
      })
    )
    (ok true)
  )
)

;; Update corridor exchange rate (operator only)
(define-public (update-exchange-rate (corridor-id uint) (new-rate uint))
  (let
    (
      (corridor (unwrap! (get-corridor corridor-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator corridor)) err-unauthorized)
    (asserts! (> new-rate u0) err-invalid-rate)
    
    (map-set currency-corridors
      { corridor-id: corridor-id }
      (merge corridor { exchange-rate: new-rate })
    )
    (ok true)
  )
)

;; Withdraw platform fees (owner only)
(define-public (withdraw-platform-fees)
  (let
    (
      (fees (var-get total-platform-revenue))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> fees u0) err-insufficient-balance)
    
    (var-set total-platform-revenue u0)
    (try! (as-contract (stx-transfer? fees tx-sender contract-owner)))
    (ok fees)
  )
)