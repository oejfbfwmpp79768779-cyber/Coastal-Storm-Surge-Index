;; title: inundation-payouts
;; version: 1.0.0
;; summary: Parametric insurance payout contract for coastal inundation events
;; description: Manages policy registration, threshold monitoring, and automated
;;              claim payouts when total water levels exceed site-specific thresholds

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-invalid-policy (err u301))
(define-constant err-policy-exists (err u302))
(define-constant err-insufficient-funds (err u303))
(define-constant err-unauthorized (err u304))
(define-constant err-policy-expired (err u305))
(define-constant err-claim-exists (err u306))
(define-constant err-below-threshold (err u307))
(define-constant err-policy-inactive (err u308))
(define-constant err-invalid-amount (err u309))

;; Policy limits and thresholds (in microSTX)
(define-constant min-premium u1000000)
(define-constant max-coverage u1000000000)
(define-constant min-threshold u100)
(define-constant max-threshold u5000)

;; Payout tiers (percentage of coverage, scaled by 100)
(define-constant tier-1-payout u2500)  ;; 25%
(define-constant tier-2-payout u5000)  ;; 50%
(define-constant tier-3-payout u7500)  ;; 75%
(define-constant tier-4-payout u10000) ;; 100%

;; Data Variables
(define-data-var next-policy-id uint u1)
(define-data-var total-policies uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var total-payout-amount uint u0)
(define-data-var contract-paused bool false)
(define-data-var pool-balance uint u0)

;; Data Maps

;; Insurance policies
(define-map policies
  { policy-id: uint }
  {
    policyholder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    threshold-level: uint,
    location-lat: int,
    location-lon: int,
    start-height: uint,
    end-height: uint,
    active: bool
  }
)

;; Claim records
(define-map claims
  { policy-id: uint, event-timestamp: uint }
  {
    water-level: uint,
    threshold-exceeded: uint,
    payout-amount: uint,
    payout-tier: uint,
    claim-height: uint,
    paid: bool,
    paid-height: uint
  }
)

;; Water level readings for payout calculation
(define-map water-level-events
  { location-hash: (buff 32), timestamp: uint }
  {
    tide-residual: uint,
    wave-contribution: uint,
    total-water-level: uint,
    recorded-by: principal,
    block-height: uint,
    verified: bool
  }
)

;; Policy statistics per holder
(define-map policy-stats
  { holder: principal }
  {
    total-policies: uint,
    active-policies: uint,
    total-claims: uint,
    total-received: uint
  }
)

;; Authorized claim processors
(define-map claim-processors
  { processor: principal }
  { authorized: bool }
)

;; Public Functions

;; Purchase parametric insurance policy
(define-public (purchase-policy
    (coverage uint)
    (premium uint)
    (threshold uint)
    (lat int)
    (lon int)
    (duration uint))
  (let
    (
      (policy-id (var-get next-policy-id))
      (end-block (+ stacks-block-height duration))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (>= premium min-premium) err-invalid-amount)
    (asserts! (<= coverage max-coverage) err-invalid-amount)
    (asserts! (and (>= threshold min-threshold) (<= threshold max-threshold)) err-invalid-amount)
    
    ;; Transfer premium to contract
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    (map-set policies
      { policy-id: policy-id }
      {
        policyholder: tx-sender,
        coverage-amount: coverage,
        premium-paid: premium,
        threshold-level: threshold,
        location-lat: lat,
        location-lon: lon,
        start-height: stacks-block-height,
        end-height: end-block,
        active: true
      }
    )
    
    (update-policy-stats tx-sender true)
    (var-set next-policy-id (+ policy-id u1))
    (var-set total-policies (+ (var-get total-policies) u1))
    (var-set pool-balance (+ (var-get pool-balance) premium))
    
    (ok policy-id)
  )
)

;; Submit water level event for payout evaluation
(define-public (submit-water-level
    (location-hash (buff 32))
    (timestamp uint)
    (tide-residual uint)
    (wave-contribution uint))
  (let
    (
      (total-level (+ tide-residual wave-contribution))
    )
    (asserts! (is-authorized-processor tx-sender) err-unauthorized)
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    
    (map-set water-level-events
      { location-hash: location-hash, timestamp: timestamp }
      {
        tide-residual: tide-residual,
        wave-contribution: wave-contribution,
        total-water-level: total-level,
        recorded-by: tx-sender,
        block-height: stacks-block-height,
        verified: true
      }
    )
    
    (ok total-level)
  )
)

;; File claim when threshold exceeded
(define-public (file-claim
    (policy-id uint)
    (event-timestamp uint)
    (water-level uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) err-invalid-policy))
      (threshold (get threshold-level policy))
      (coverage (get coverage-amount policy))
      (exceedance (if (> water-level threshold) (- water-level threshold) u0))
      (payout-tier (calculate-payout-tier exceedance threshold))
      (payout-amount (calculate-payout coverage payout-tier))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (get active policy) err-policy-inactive)
    (asserts! (is-eq tx-sender (get policyholder policy)) err-unauthorized)
    (asserts! (and (>= stacks-block-height (get start-height policy)) 
                   (<= stacks-block-height (get end-height policy))) err-policy-expired)
    (asserts! (> water-level threshold) err-below-threshold)
    (asserts! (is-none (map-get? claims { policy-id: policy-id, event-timestamp: event-timestamp })) 
              err-claim-exists)
    
    (map-set claims
      { policy-id: policy-id, event-timestamp: event-timestamp }
      {
        water-level: water-level,
        threshold-exceeded: exceedance,
        payout-amount: payout-amount,
        payout-tier: payout-tier,
        claim-height: stacks-block-height,
        paid: false,
        paid-height: u0
      }
    )
    
    (ok payout-amount)
  )
)

;; Process approved claim payout
(define-public (process-payout (policy-id uint) (event-timestamp uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) err-invalid-policy))
      (claim (unwrap! (map-get? claims { policy-id: policy-id, event-timestamp: event-timestamp }) 
                      err-invalid-policy))
      (payout-amount (get payout-amount claim))
      (policyholder (get policyholder policy))
    )
    (asserts! (is-authorized-processor tx-sender) err-unauthorized)
    (asserts! (not (get paid claim)) err-claim-exists)
    (asserts! (>= (var-get pool-balance) payout-amount) err-insufficient-funds)
    
    ;; Transfer payout to policyholder
    (try! (as-contract (stx-transfer? payout-amount tx-sender policyholder)))
    
    (map-set claims
      { policy-id: policy-id, event-timestamp: event-timestamp }
      (merge claim { paid: true, paid-height: stacks-block-height })
    )
    
    (update-claim-stats policyholder payout-amount)
    (var-set total-claims-paid (+ (var-get total-claims-paid) u1))
    (var-set total-payout-amount (+ (var-get total-payout-amount) payout-amount))
    (var-set pool-balance (- (var-get pool-balance) payout-amount))
    
    (ok true)
  )
)

;; Cancel policy (only before end-height)
(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) err-invalid-policy))
    )
    (asserts! (is-eq tx-sender (get policyholder policy)) err-unauthorized)
    (asserts! (get active policy) err-policy-inactive)
    (asserts! (< stacks-block-height (get end-height policy)) err-policy-expired)
    
    (map-set policies
      { policy-id: policy-id }
      (merge policy { active: false })
    )
    
    (update-policy-stats tx-sender false)
    (ok true)
  )
)

;; Authorize claim processor
(define-public (authorize-processor (processor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set claim-processors
      { processor: processor }
      { authorized: true }
    )
    (ok true)
  )
)

;; Revoke processor authorization
(define-public (revoke-processor (processor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set claim-processors
      { processor: processor }
      { authorized: false }
    )
    (ok true)
  )
)

;; Pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Fund insurance pool
(define-public (fund-pool (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set pool-balance (+ (var-get pool-balance) amount))
    (ok true)
  )
)

;; Read-Only Functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim (policy-id uint) (event-timestamp uint))
  (map-get? claims { policy-id: policy-id, event-timestamp: event-timestamp })
)

;; Get water level event
(define-read-only (get-water-level-event (location-hash (buff 32)) (timestamp uint))
  (map-get? water-level-events { location-hash: location-hash, timestamp: timestamp })
)

;; Get policy statistics for holder
(define-read-only (get-policy-stats (holder principal))
  (map-get? policy-stats { holder: holder })
)

;; Check if processor is authorized
(define-read-only (is-processor-authorized (processor principal))
  (default-to false (get authorized (map-get? claim-processors { processor: processor })))
)

;; Get total policies
(define-read-only (get-total-policies)
  (ok (var-get total-policies))
)

;; Get total claims paid
(define-read-only (get-total-claims-paid)
  (ok (var-get total-claims-paid))
)

;; Get total payout amount
(define-read-only (get-total-payout-amount)
  (ok (var-get total-payout-amount))
)

;; Get pool balance
(define-read-only (get-pool-balance)
  (ok (var-get pool-balance))
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; Private Functions

;; Check if caller is authorized processor
(define-private (is-authorized-processor (caller principal))
  (or 
    (is-eq caller contract-owner)
    (default-to false (get authorized (map-get? claim-processors { processor: caller })))
  )
)

;; Calculate payout tier based on threshold exceedance
(define-private (calculate-payout-tier (exceedance uint) (threshold uint))
  (let
    (
      (excess-percent (/ (* exceedance u100) threshold))
    )
    (if (<= excess-percent u25)
      u1
      (if (<= excess-percent u50)
        u2
        (if (<= excess-percent u100)
          u3
          u4
        )
      )
    )
  )
)

;; Calculate payout amount based on coverage and tier
(define-private (calculate-payout (coverage uint) (tier uint))
  (let
    (
      (payout-percentage (if (is-eq tier u1)
                            tier-1-payout
                            (if (is-eq tier u2)
                              tier-2-payout
                              (if (is-eq tier u3)
                                tier-3-payout
                                tier-4-payout
                              )
                            )
                          ))
    )
    (/ (* coverage payout-percentage) u10000)
  )
)

;; Update policy statistics
(define-private (update-policy-stats (holder principal) (is-new bool))
  (let
    (
      (current-stats (default-to 
                       { total-policies: u0, active-policies: u0, total-claims: u0, total-received: u0 }
                       (map-get? policy-stats { holder: holder })))
    )
    (map-set policy-stats
      { holder: holder }
      {
        total-policies: (+ (get total-policies current-stats) u1),
        active-policies: (if is-new 
                           (+ (get active-policies current-stats) u1)
                           (if (> (get active-policies current-stats) u0)
                             (- (get active-policies current-stats) u1)
                             u0
                           )),
        total-claims: (get total-claims current-stats),
        total-received: (get total-received current-stats)
      }
    )
    true
  )
)

;; Update claim statistics
(define-private (update-claim-stats (holder principal) (amount uint))
  (let
    (
      (current-stats (default-to 
                       { total-policies: u0, active-policies: u0, total-claims: u0, total-received: u0 }
                       (map-get? policy-stats { holder: holder })))
    )
    (map-set policy-stats
      { holder: holder }
      {
        total-policies: (get total-policies current-stats),
        active-policies: (get active-policies current-stats),
        total-claims: (+ (get total-claims current-stats) u1),
        total-received: (+ (get total-received current-stats) amount)
      }
    )
    true
  )
)

