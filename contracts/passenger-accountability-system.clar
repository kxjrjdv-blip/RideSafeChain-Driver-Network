;; title: passenger-accountability-system
;; version: 1.0.0
;; summary: Track passenger behavior and prevent harassment or violence against drivers
;; description: Comprehensive passenger accountability system for ride-sharing safety

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-PASSENGER-NOT-FOUND (err u201))
(define-constant ERR-INVALID-RATING (err u202))
(define-constant ERR-ALREADY-REGISTERED (err u203))
(define-constant ERR-PASSENGER-BLACKLISTED (err u204))

;; data vars
(define-data-var next-passenger-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var minimum-behavior-score uint u70)
(define-data-var blacklist-threshold uint u30)

;; data maps
(define-map passengers
  { passenger-id: uint }
  {
    principal: principal,
    name: (string-ascii 100),
    phone: (string-ascii 20),
    behavior-score: uint,
    registration-date: uint,
    active-status: bool,
    total-rides: uint,
    blacklisted: bool
  }
)

(define-map passenger-by-principal
  { passenger: principal }
  { passenger-id: uint }
)

(define-map behavior-reports
  { report-id: uint }
  {
    reporter: principal,
    reported-passenger-id: uint,
    incident-type: (string-ascii 50),
    severity: uint,
    description: (string-ascii 500),
    report-date: uint,
    verified: bool
  }
)

(define-map blacklist-entries
  { passenger-id: uint }
  {
    blacklisted-date: uint,
    reason: (string-ascii 200),
    duration: uint,
    appealable: bool
  }
)

;; public functions
(define-public (register-passenger (name (string-ascii 100)) (phone (string-ascii 20)))
  (let
    (
      (passenger-id (var-get next-passenger-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? passenger-by-principal { passenger: caller })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0) (err u209))
    (asserts! (> (len phone) u0) (err u210))
    
    (map-set passengers
      { passenger-id: passenger-id }
      {
        principal: caller,
        name: name,
        phone: phone,
        behavior-score: u100,
        registration-date: stacks-block-height,
        active-status: true,
        total-rides: u0,
        blacklisted: false
      }
    )
    
    (map-set passenger-by-principal
      { passenger: caller }
      { passenger-id: passenger-id }
    )
    
    (var-set next-passenger-id (+ passenger-id u1))
    (ok passenger-id)
  )
)

(define-public (report-passenger-behavior (passenger-id uint) (incident-type (string-ascii 50)) (severity uint) (description (string-ascii 500)))
  (let
    (
      (caller tx-sender)
      (passenger-data (unwrap! (map-get? passengers { passenger-id: passenger-id }) ERR-PASSENGER-NOT-FOUND))
    )
    (asserts! (<= severity u10) ERR-INVALID-RATING)
    (asserts! (> (len description) u0) (err u211))
    
    (map-set behavior-reports
      { report-id: passenger-id }
      {
        reporter: caller,
        reported-passenger-id: passenger-id,
        incident-type: incident-type,
        severity: severity,
        description: description,
        report-date: stacks-block-height,
        verified: false
      }
    )
    
    (ok passenger-id)
  )
)

(define-public (update-behavior-score (passenger-id uint) (new-score uint))
  (let
    (
      (caller tx-sender)
      (passenger-data (unwrap! (map-get? passengers { passenger-id: passenger-id }) ERR-PASSENGER-NOT-FOUND))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (<= new-score u100) ERR-INVALID-RATING)
    
    (map-set passengers
      { passenger-id: passenger-id }
      (merge passenger-data { behavior-score: new-score })
    )
    
    (if (< new-score (var-get blacklist-threshold))
      (blacklist-passenger passenger-id "Low behavior score" u0)
      (ok true)
    )
  )
)

(define-public (blacklist-passenger (passenger-id uint) (reason (string-ascii 200)) (duration uint))
  (let
    (
      (caller tx-sender)
      (passenger-data (unwrap! (map-get? passengers { passenger-id: passenger-id }) ERR-PASSENGER-NOT-FOUND))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (not (get blacklisted passenger-data)) (err u213))
    
    (map-set passengers
      { passenger-id: passenger-id }
      (merge passenger-data { blacklisted: true, active-status: false })
    )
    
    (map-set blacklist-entries
      { passenger-id: passenger-id }
      {
        blacklisted-date: stacks-block-height,
        reason: reason,
        duration: duration,
        appealable: true
      }
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-passenger-info (passenger-id uint))
  (map-get? passengers { passenger-id: passenger-id })
)

(define-read-only (get-passenger-by-principal (passenger principal))
  (map-get? passenger-by-principal { passenger: passenger })
)

(define-read-only (get-behavior-report (report-id uint))
  (map-get? behavior-reports { report-id: report-id })
)

(define-read-only (is-passenger-blacklisted (passenger-id uint))
  (match (map-get? passengers { passenger-id: passenger-id })
    passenger-data
      (get blacklisted passenger-data)
    false
  )
)

(define-read-only (get-blacklist-info (passenger-id uint))
  (map-get? blacklist-entries { passenger-id: passenger-id })
)

(define-read-only (is-passenger-eligible (passenger-id uint))
  (match (map-get? passengers { passenger-id: passenger-id })
    passenger-data
      (and
        (get active-status passenger-data)
        (not (get blacklisted passenger-data))
        (>= (get behavior-score passenger-data) (var-get minimum-behavior-score))
      )
    false
  )
)

;; private functions
(define-private (calculate-score-penalty (severity uint))
  (if (<= severity u3)
    u5
    (if (<= severity u7)
      u15
      u30
    )
  )
)