;; title: wave-setup-oracle
;; version: 1.0.0
;; summary: Oracle for nearshore wave measurements and run-up calculations
;; description: Manages wave height, period, and direction data while computing
;;              wave setup and run-up contributions to total water level

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-location (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-location-exists (err u203))
(define-constant err-no-data (err u204))
(define-constant err-unauthorized (err u205))
(define-constant err-calculation-error (err u206))

;; Wave measurement limits (in centimeters and seconds)
(define-constant max-wave-height u2000)
(define-constant max-wave-period u30)
(define-constant min-wave-height u0)
(define-constant min-wave-period u1)
(define-constant max-beach-slope u50)

;; Run-up calculation constants (scaled by 100 for precision)
(define-constant runup-coefficient u180)
(define-constant setup-coefficient u120)

;; Data Variables
(define-data-var next-location-id uint u1)
(define-data-var total-locations uint u0)
(define-data-var oracle-active bool true)
(define-data-var total-measurements uint u0)

;; Data Maps

;; Coastal monitoring locations
(define-map wave-locations
  { location-id: uint }
  {
    name: (string-ascii 50),
    latitude: int,
    longitude: int,
    beach-slope: uint,
    active: bool,
    registered-height: uint,
    operator: principal
  }
)

;; Wave observations
(define-map wave-measurements
  { location-id: uint, timestamp: uint }
  {
    significant-wave-height: uint,
    peak-wave-period: uint,
    wave-direction: uint,
    spectral-bandwidth: uint,
    quality-code: (string-ascii 10),
    measured-by: principal,
    block-height: uint
  }
)

;; Calculated wave setup and run-up
(define-map wave-runup-data
  { location-id: uint, timestamp: uint }
  {
    wave-setup: uint,
    wave-runup: uint,
    total-wave-contribution: uint,
    iribarren-number: uint,
    calculation-method: (string-ascii 20),
    calculated-by: principal,
    block-height: uint
  }
)

;; Latest wave data per location
(define-map latest-wave-data
  { location-id: uint }
  {
    last-wave-height: uint,
    last-wave-period: uint,
    last-setup: uint,
    last-runup: uint,
    last-update: uint,
    measurement-count: uint
  }
)

;; Authorized data providers
(define-map authorized-providers
  { provider: principal }
  { authorized: bool, provider-type: (string-ascii 20) }
)

;; Public Functions

;; Register new wave monitoring location
(define-public (register-location 
    (name (string-ascii 50)) 
    (lat int) 
    (lon int)
    (slope uint))
  (let
    (
      (location-id (var-get next-location-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? wave-locations { location-id: location-id })) err-location-exists)
    (asserts! (<= slope max-beach-slope) err-invalid-data)
    
    (map-set wave-locations
      { location-id: location-id }
      {
        name: name,
        latitude: lat,
        longitude: lon,
        beach-slope: slope,
        active: true,
        registered-height: stacks-block-height,
        operator: tx-sender
      }
    )
    
    (map-set latest-wave-data
      { location-id: location-id }
      {
        last-wave-height: u0,
        last-wave-period: u0,
        last-setup: u0,
        last-runup: u0,
        last-update: u0,
        measurement-count: u0
      }
    )
    
    (var-set next-location-id (+ location-id u1))
    (var-set total-locations (+ (var-get total-locations) u1))
    (ok location-id)
  )
)

;; Submit wave measurement
(define-public (submit-wave-measurement
    (location-id uint)
    (timestamp uint)
    (wave-height uint)
    (wave-period uint)
    (direction uint)
    (bandwidth uint)
    (quality (string-ascii 10)))
  (begin
    (asserts! (var-get oracle-active) err-unauthorized)
    (asserts! (is-authorized-provider tx-sender) err-unauthorized)
    (asserts! (is-valid-location location-id) err-invalid-location)
    (asserts! (and (>= wave-height min-wave-height) (<= wave-height max-wave-height)) err-invalid-data)
    (asserts! (and (>= wave-period min-wave-period) (<= wave-period max-wave-period)) err-invalid-data)
    (asserts! (<= direction u360) err-invalid-data)
    
    (map-set wave-measurements
      { location-id: location-id, timestamp: timestamp }
      {
        significant-wave-height: wave-height,
        peak-wave-period: wave-period,
        wave-direction: direction,
        spectral-bandwidth: bandwidth,
        quality-code: quality,
        measured-by: tx-sender,
        block-height: stacks-block-height
      }
    )
    
    (var-set total-measurements (+ (var-get total-measurements) u1))
    (ok true)
  )
)

;; Calculate and store wave setup and run-up
(define-public (calculate-wave-runup
    (location-id uint)
    (timestamp uint)
    (wave-height uint)
    (wave-period uint))
  (let
    (
      (location (unwrap! (map-get? wave-locations { location-id: location-id }) err-invalid-location))
      (slope (get beach-slope location))
      (setup (calculate-setup wave-height))
      (runup (calculate-runup wave-height wave-period slope))
      (total (+ setup runup))
      (iribarren (calculate-iribarren slope wave-height wave-period))
    )
    (asserts! (var-get oracle-active) err-unauthorized)
    (asserts! (is-authorized-provider tx-sender) err-unauthorized)
    (asserts! (get active location) err-invalid-location)
    
    (map-set wave-runup-data
      { location-id: location-id, timestamp: timestamp }
      {
        wave-setup: setup,
        wave-runup: runup,
        total-wave-contribution: total,
        iribarren-number: iribarren,
        calculation-method: "stockdon-2006",
        calculated-by: tx-sender,
        block-height: stacks-block-height
      }
    )
    
    (update-latest-wave-data location-id wave-height wave-period setup runup timestamp)
    (ok total)
  )
)

;; Authorize data provider
(define-public (authorize-provider (provider principal) (provider-type (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-providers
      { provider: provider }
      { authorized: true, provider-type: provider-type }
    )
    (ok true)
  )
)

;; Revoke provider authorization
(define-public (revoke-provider (provider principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-providers
      { provider: provider }
      { authorized: false, provider-type: "revoked" }
    )
    (ok true)
  )
)

;; Toggle location active status
(define-public (toggle-location-status (location-id uint))
  (let
    (
      (location (unwrap! (map-get? wave-locations { location-id: location-id }) err-invalid-location))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set wave-locations
      { location-id: location-id }
      (merge location { active: (not (get active location)) })
    )
    (ok true)
  )
)

;; Deactivate oracle
(define-public (deactivate-oracle)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-active false)
    (ok true)
  )
)

;; Activate oracle
(define-public (activate-oracle)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-active true)
    (ok true)
  )
)

;; Update beach slope for location
(define-public (update-beach-slope (location-id uint) (new-slope uint))
  (let
    (
      (location (unwrap! (map-get? wave-locations { location-id: location-id }) err-invalid-location))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-slope max-beach-slope) err-invalid-data)
    (map-set wave-locations
      { location-id: location-id }
      (merge location { beach-slope: new-slope })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get location information
(define-read-only (get-location (location-id uint))
  (map-get? wave-locations { location-id: location-id })
)

;; Get wave measurement
(define-read-only (get-wave-measurement (location-id uint) (timestamp uint))
  (map-get? wave-measurements { location-id: location-id, timestamp: timestamp })
)

;; Get wave run-up data
(define-read-only (get-runup-data (location-id uint) (timestamp uint))
  (map-get? wave-runup-data { location-id: location-id, timestamp: timestamp })
)

;; Get latest wave data
(define-read-only (get-latest-wave-data (location-id uint))
  (map-get? latest-wave-data { location-id: location-id })
)

;; Check if provider is authorized
(define-read-only (is-provider-authorized (provider principal))
  (default-to false (get authorized (map-get? authorized-providers { provider: provider })))
)

;; Get total locations
(define-read-only (get-total-locations)
  (ok (var-get total-locations))
)

;; Get total measurements
(define-read-only (get-total-measurements)
  (ok (var-get total-measurements))
)

;; Check if oracle is active
(define-read-only (is-oracle-active)
  (ok (var-get oracle-active))
)

;; Get contract owner
(define-read-only (get-owner)
  (ok contract-owner)
)

;; Private Functions

;; Validate location exists and is active
(define-private (is-valid-location (location-id uint))
  (match (map-get? wave-locations { location-id: location-id })
    location (get active location)
    false
  )
)

;; Check if caller is authorized provider
(define-private (is-authorized-provider (caller principal))
  (or 
    (is-eq caller contract-owner)
    (default-to false (get authorized (map-get? authorized-providers { provider: caller })))
  )
)

;; Calculate wave setup using simplified empirical formula
;; Setup = 0.12 * wave_height (scaled by coefficient)
(define-private (calculate-setup (wave-height uint))
  (/ (* wave-height setup-coefficient) u100)
)

;; Calculate wave run-up using Stockdon et al. (2006) simplified formula
;; Runup = 1.8 * wave_height (scaled by coefficient)
(define-private (calculate-runup (wave-height uint) (wave-period uint) (slope uint))
  (let
    (
      (base-runup (/ (* wave-height runup-coefficient) u100))
      (period-factor (/ wave-period u10))
      (slope-factor (/ slope u10))
    )
    (/ (* base-runup (+ period-factor slope-factor)) u2)
  )
)

;; Calculate Iribarren number (surf similarity parameter)
;; Iribarren = slope / sqrt(wave_height / wavelength)
;; Simplified version scaled by 100
(define-private (calculate-iribarren (slope uint) (wave-height uint) (wave-period uint))
  (let
    (
      (wavelength (* wave-period wave-period u156))
      (denominator (if (> wave-height u0) wave-height u1))
    )
    (/ (* slope u100) (+ denominator u1))
  )
)

;; Update latest wave data tracking
(define-private (update-latest-wave-data 
    (location-id uint) 
    (wave-height uint) 
    (wave-period uint)
    (setup uint)
    (runup uint)
    (timestamp uint))
  (let
    (
      (current (unwrap! (map-get? latest-wave-data { location-id: location-id }) false))
    )
    (map-set latest-wave-data
      { location-id: location-id }
      {
        last-wave-height: wave-height,
        last-wave-period: wave-period,
        last-setup: setup,
        last-runup: runup,
        last-update: timestamp,
        measurement-count: (+ (get measurement-count current) u1)
      }
    )
    true
  )
)

