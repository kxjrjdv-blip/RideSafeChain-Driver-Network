;; title: driver-safety-registry
;; version: 1.0.0
;; summary: Track driver safety records, vehicle maintenance, and insurance verification for ride sharing
;; description: Comprehensive driver safety management system for ride-sharing platforms

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-DRIVER-NOT-FOUND (err u101))
(define-constant ERR-INVALID-SCORE (err u102))
(define-constant ERR-ALREADY-REGISTERED (err u103))
(define-constant ERR-INVALID-LICENSE (err u104))
(define-constant ERR-INSURANCE-EXPIRED (err u105))
(define-constant ERR-VEHICLE-NOT-FOUND (err u106))

;; data vars
(define-data-var next-driver-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var minimum-safety-score uint u60)

;; data maps
(define-map drivers
  { driver-id: uint }
  {
    principal: principal,
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    safety-score: uint,
    registration-date: uint,
    active-status: bool,
    total-rides: uint,
    incident-count: uint
  }
)

(define-map driver-by-principal
  { driver: principal }
  { driver-id: uint }
)

(define-map vehicles
  { vehicle-id: uint }
  {
    owner-driver-id: uint,
    make: (string-ascii 50),
    model: (string-ascii 50),
    year: uint,
    license-plate: (string-ascii 20),
    insurance-expiry: uint,
    last-maintenance: uint,
    maintenance-status: bool
  }
)

;; public functions
(define-public (register-driver (name (string-ascii 100)) (license-number (string-ascii 50)))
  (let
    (
      (driver-id (var-get next-driver-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? driver-by-principal { driver: caller })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0) ERR-INVALID-LICENSE)
    (asserts! (> (len license-number) u0) ERR-INVALID-LICENSE)
    
    (map-set drivers
      { driver-id: driver-id }
      {
        principal: caller,
        name: name,
        license-number: license-number,
        safety-score: u100,
        registration-date: stacks-block-height,
        active-status: true,
        total-rides: u0,
        incident-count: u0
      }
    )
    
    (map-set driver-by-principal
      { driver: caller }
      { driver-id: driver-id }
    )
    
    (var-set next-driver-id (+ driver-id u1))
    (ok driver-id)
  )
)

(define-public (register-vehicle (driver-id uint) (make (string-ascii 50)) (model (string-ascii 50)) (year uint) (license-plate (string-ascii 20)) (insurance-expiry uint))
  (let
    (
      (caller tx-sender)
      (driver-data (unwrap! (map-get? drivers { driver-id: driver-id }) ERR-DRIVER-NOT-FOUND))
    )
    (asserts! (is-eq caller (get principal driver-data)) ERR-UNAUTHORIZED)
    (asserts! (> insurance-expiry stacks-block-height) ERR-INSURANCE-EXPIRED)
    (asserts! (> year u1990) (err u108))
    
    (map-set vehicles
      { vehicle-id: driver-id }
      {
        owner-driver-id: driver-id,
        make: make,
        model: model,
        year: year,
        license-plate: license-plate,
        insurance-expiry: insurance-expiry,
        last-maintenance: stacks-block-height,
        maintenance-status: true
      }
    )
    
    (ok driver-id)
  )
)

(define-public (update-safety-score (driver-id uint) (new-score uint))
  (let
    (
      (caller tx-sender)
      (driver-data (unwrap! (map-get? drivers { driver-id: driver-id }) ERR-DRIVER-NOT-FOUND))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (<= new-score u100) ERR-INVALID-SCORE)
    
    (map-set drivers
      { driver-id: driver-id }
      (merge driver-data { safety-score: new-score })
    )
    (ok true)
  )
)

(define-public (record-incident (driver-id uint) (incident-type (string-ascii 50)) (severity uint))
  (let
    (
      (caller tx-sender)
      (driver-data (unwrap! (map-get? drivers { driver-id: driver-id }) ERR-DRIVER-NOT-FOUND))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (<= severity u10) (err u110))
    
    (map-set drivers
      { driver-id: driver-id }
      (merge driver-data { incident-count: (+ (get incident-count driver-data) u1) })
    )
    
    (ok (+ (get incident-count driver-data) u1))
  )
)

;; read only functions
(define-read-only (get-driver-info (driver-id uint))
  (map-get? drivers { driver-id: driver-id })
)

(define-read-only (get-driver-by-principal (driver principal))
  (map-get? driver-by-principal { driver: driver })
)

(define-read-only (get-vehicle-info (vehicle-id uint))
  (map-get? vehicles { vehicle-id: vehicle-id })
)

(define-read-only (is-driver-eligible (driver-id uint))
  (match (map-get? drivers { driver-id: driver-id })
    driver-data
      (and
        (get active-status driver-data)
        (>= (get safety-score driver-data) (var-get minimum-safety-score))
      )
    false
  )
)

(define-read-only (check-insurance-validity (vehicle-id uint))
  (match (map-get? vehicles { vehicle-id: vehicle-id })
    vehicle-data
      (> (get insurance-expiry vehicle-data) stacks-block-height)
    false
  )
)

;; private functions
(define-private (calculate-safety-adjustment (incident-severity uint))
  (if (<= incident-severity u3)
    u5
    (if (<= incident-severity u7)
      u15
      u25
    )
  )
)