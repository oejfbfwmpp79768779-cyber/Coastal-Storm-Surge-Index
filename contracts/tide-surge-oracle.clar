;; title: tide-surge-oracle
;; version: 1.0.0
;; summary: Oracle for tide residuals and ADCIRC storm surge nowcasts
;; description: Manages collection and validation of observed minus predicted tide residuals
;;              and ADCIRC model forecasts for coastal storm surge monitoring

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-station (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-station-exists (err u103))
(define-constant err-no-data (err u104))
(define-constant err-unauthorized (err u105))

;; Maximum values for data validation (in millimeters)
(define-constant max-tide-residual u10000)
(define-constant max-surge-forecast u15000)
(define-constant min-tide-residual u0)

;; Data Variables
(define-data-var next-station-id uint u1)
(define-data-var total-stations uint u0)
(define-data-var oracle-paused bool false)

;; Data Maps

;; Station registry with metadata
(define-map stations
  { station-id: uint }
  {
    name: (string-ascii 50),
    latitude: int,
    longitude: int,
    active: bool,
    registered-height: uint,
    operator: principal
  }
)

;; Tide residual observations (observed minus predicted)
(define-map tide-residuals
  { station-id: uint, timestamp: uint }
  {
    residual-value: uint,
    observed-tide: uint,
    predicted-tide: uint,
    quality-flag: (string-ascii 10),
    recorded-by: principal,
    block-height: uint
  }
)

;; ADCIRC model surge forecasts
(define-map surge-forecasts
  { station-id: uint, forecast-timestamp: uint }
  {
    surge-height: uint,
    model-version: (string-ascii 20),
    confidence-level: uint,
    forecast-horizon: uint,
    recorded-by: principal,
    block-height: uint
  }
)

;; Latest data tracking per station
(define-map latest-readings
  { station-id: uint }
  {
    last-residual: uint,
    last-forecast: uint,
    last-update: uint,
    reading-count: uint
  }
)

;; Authorized oracle operators
(define-map authorized-operators
  { operator: principal }
  { authorized: bool }
)

;; Public Functions

;; Register new monitoring station
(define-public (register-station (name (string-ascii 50)) (lat int) (lon int))
  (let
    (
      (station-id (var-get next-station-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? stations { station-id: station-id })) err-station-exists)
    
    (map-set stations
      { station-id: station-id }
      {
        name: name,
        latitude: lat,
        longitude: lon,
        active: true,
        registered-height: stacks-block-height,
        operator: tx-sender
      }
    )
    
    (map-set latest-readings
      { station-id: station-id }
      {
        last-residual: u0,
        last-forecast: u0,
        last-update: u0,
        reading-count: u0
      }
    )
    
    (var-set next-station-id (+ station-id u1))
    (var-set total-stations (+ (var-get total-stations) u1))
    (ok station-id)
  )
)

;; Submit tide residual observation
(define-public (submit-tide-residual 
    (station-id uint) 
    (timestamp uint)
    (residual uint)
    (observed uint)
    (predicted uint)
    (quality (string-ascii 10)))
  (begin
    (asserts! (not (var-get oracle-paused)) err-unauthorized)
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (is-valid-station station-id) err-invalid-station)
    (asserts! (<= residual max-tide-residual) err-invalid-data)
    
    (map-set tide-residuals
      { station-id: station-id, timestamp: timestamp }
      {
        residual-value: residual,
        observed-tide: observed,
        predicted-tide: predicted,
        quality-flag: quality,
        recorded-by: tx-sender,
        block-height: stacks-block-height
      }
    )
    
    (update-latest-reading station-id residual timestamp)
    (ok true)
  )
)

;; Submit ADCIRC surge forecast
(define-public (submit-surge-forecast
    (station-id uint)
    (forecast-time uint)
    (surge-height uint)
    (model-ver (string-ascii 20))
    (confidence uint)
    (horizon uint))
  (begin
    (asserts! (not (var-get oracle-paused)) err-unauthorized)
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (is-valid-station station-id) err-invalid-station)
    (asserts! (<= surge-height max-surge-forecast) err-invalid-data)
    (asserts! (<= confidence u100) err-invalid-data)
    
    (map-set surge-forecasts
      { station-id: station-id, forecast-timestamp: forecast-time }
      {
        surge-height: surge-height,
        model-version: model-ver,
        confidence-level: confidence,
        forecast-horizon: horizon,
        recorded-by: tx-sender,
        block-height: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Authorize oracle operator
(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: true }
    )
    (ok true)
  )
)

;; Revoke operator authorization
(define-public (revoke-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: false }
    )
    (ok true)
  )
)

;; Toggle station active status
(define-public (toggle-station-status (station-id uint))
  (let
    (
      (station (unwrap! (map-get? stations { station-id: station-id }) err-invalid-station))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set stations
      { station-id: station-id }
      (merge station { active: (not (get active station)) })
    )
    (ok true)
  )
)

;; Pause oracle operations
(define-public (pause-oracle)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-paused true)
    (ok true)
  )
)

;; Resume oracle operations
(define-public (resume-oracle)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-paused false)
    (ok true)
  )
)

;; Read-Only Functions

;; Get station information
(define-read-only (get-station (station-id uint))
  (map-get? stations { station-id: station-id })
)

;; Get tide residual reading
(define-read-only (get-tide-residual (station-id uint) (timestamp uint))
  (map-get? tide-residuals { station-id: station-id, timestamp: timestamp })
)

;; Get surge forecast
(define-read-only (get-surge-forecast (station-id uint) (forecast-time uint))
  (map-get? surge-forecasts { station-id: station-id, forecast-timestamp: forecast-time })
)

;; Get latest reading for station
(define-read-only (get-latest-reading (station-id uint))
  (map-get? latest-readings { station-id: station-id })
)

;; Check if operator is authorized
(define-read-only (is-operator-authorized (operator principal))
  (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

;; Get total number of stations
(define-read-only (get-total-stations)
  (ok (var-get total-stations))
)

;; Check if oracle is paused
(define-read-only (is-oracle-paused)
  (ok (var-get oracle-paused))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; Private Functions

;; Validate station exists and is active
(define-private (is-valid-station (station-id uint))
  (match (map-get? stations { station-id: station-id })
    station (get active station)
    false
  )
)

;; Check if caller is authorized
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller contract-owner)
    (default-to false (get authorized (map-get? authorized-operators { operator: caller })))
  )
)

;; Update latest reading tracking
(define-private (update-latest-reading (station-id uint) (residual uint) (timestamp uint))
  (let
    (
      (current (unwrap! (map-get? latest-readings { station-id: station-id }) false))
    )
    (map-set latest-readings
      { station-id: station-id }
      {
        last-residual: residual,
        last-forecast: (get last-forecast current),
        last-update: timestamp,
        reading-count: (+ (get reading-count current) u1)
      }
    )
    true
  )
)

