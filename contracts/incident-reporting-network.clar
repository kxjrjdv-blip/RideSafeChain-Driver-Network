;; title: incident-reporting-network
;; version: 1.0.0
;; summary: Report safety incidents, route deviations, and emergency situations during rides
;; description: Real-time incident reporting and emergency alert system for ride-sharing safety

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u300))
(define-constant ERR-INCIDENT-NOT-FOUND (err u301))
(define-constant ERR-INVALID-SEVERITY (err u302))
(define-constant ERR-ALREADY-RESOLVED (err u303))
(define-constant ERR-LOCATION-REQUIRED (err u306))

;; data vars
(define-data-var next-incident-id uint u1)
(define-data-var next-emergency-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var emergency-response-time uint u144)

;; data maps
(define-map incidents
  { incident-id: uint }
  {
    reporter: principal,
    incident-type: (string-ascii 50),
    severity: uint,
    description: (string-ascii 500),
    location-lat: (string-ascii 20),
    location-lng: (string-ascii 20),
    address: (string-ascii 200),
    timestamp: uint,
    ride-id: (optional uint),
    driver-id: (optional uint),
    passenger-id: (optional uint),
    status: (string-ascii 20),
    resolved: bool,
    resolution-notes: (optional (string-ascii 500)),
    responder-id: (optional principal)
  }
)

(define-map emergency-alerts
  { emergency-id: uint }
  {
    reporter: principal,
    alert-type: (string-ascii 30),
    location-lat: (string-ascii 20),
    location-lng: (string-ascii 20),
    timestamp: uint,
    active: bool,
    ride-id: (optional uint),
    police-notified: bool,
    medical-needed: bool,
    resolved-timestamp: (optional uint)
  }
)

(define-map route-deviations
  { route-id: uint }
  {
    ride-id: uint,
    driver-id: uint,
    passenger-id: uint,
    deviation-distance: uint,
    deviation-reason: (optional (string-ascii 200)),
    timestamp: uint,
    flagged: bool,
    investigated: bool
  }
)

;; public functions
(define-public (report-incident (incident-type (string-ascii 50)) (severity uint) (description (string-ascii 500)) (location-lat (string-ascii 20)) (location-lng (string-ascii 20)) (address (string-ascii 200)))
  (let
    (
      (incident-id (var-get next-incident-id))
      (caller tx-sender)
    )
    (asserts! (<= severity u10) ERR-INVALID-SEVERITY)
    (asserts! (> (len description) u0) (err u309))
    (asserts! (> (len location-lat) u0) ERR-LOCATION-REQUIRED)
    (asserts! (> (len location-lng) u0) ERR-LOCATION-REQUIRED)
    
    (map-set incidents
      { incident-id: incident-id }
      {
        reporter: caller,
        incident-type: incident-type,
        severity: severity,
        description: description,
        location-lat: location-lat,
        location-lng: location-lng,
        address: address,
        timestamp: stacks-block-height,
        ride-id: none,
        driver-id: none,
        passenger-id: none,
        status: "reported",
        resolved: false,
        resolution-notes: none,
        responder-id: none
      }
    )
    
    (var-set next-incident-id (+ incident-id u1))
    
    ;; Auto-escalate high severity incidents
    (if (>= severity u8)
      (trigger-emergency-alert incident-id)
      (ok incident-id)
    )
  )
)

(define-public (trigger-emergency-alert (incident-id uint))
  (let
    (
      (emergency-id (var-get next-emergency-id))
      (caller tx-sender)
      (incident-data (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    )
    (asserts! (or (is-eq caller (get reporter incident-data)) (is-eq caller (var-get contract-admin))) ERR-UNAUTHORIZED)
    
    (map-set emergency-alerts
      { emergency-id: emergency-id }
      {
        reporter: (get reporter incident-data),
        alert-type: "safety-emergency",
        location-lat: (get location-lat incident-data),
        location-lng: (get location-lng incident-data),
        timestamp: stacks-block-height,
        active: true,
        ride-id: (get ride-id incident-data),
        police-notified: false,
        medical-needed: false,
        resolved-timestamp: none
      }
    )
    
    (map-set incidents
      { incident-id: incident-id }
      (merge incident-data { status: "emergency" })
    )
    
    (var-set next-emergency-id (+ emergency-id u1))
    (ok emergency-id)
  )
)

(define-public (assign-responder (incident-id uint) (responder principal))
  (let
    (
      (caller tx-sender)
      (incident-data (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (not (get resolved incident-data)) ERR-ALREADY-RESOLVED)
    
    (map-set incidents
      { incident-id: incident-id }
      (merge incident-data {
        responder-id: (some responder),
        status: "assigned"
      })
    )
    
    (ok true)
  )
)

(define-public (resolve-incident (incident-id uint) (resolution-notes (string-ascii 500)))
  (let
    (
      (caller tx-sender)
      (incident-data (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    )
    (asserts! (or
      (is-eq (some caller) (get responder-id incident-data))
      (is-eq caller (var-get contract-admin))
    ) ERR-UNAUTHORIZED)
    (asserts! (not (get resolved incident-data)) ERR-ALREADY-RESOLVED)
    
    (map-set incidents
      { incident-id: incident-id }
      (merge incident-data {
        status: "resolved",
        resolved: true,
        resolution-notes: (some resolution-notes)
      })
    )
    
    (ok true)
  )
)

(define-public (resolve-emergency (emergency-id uint))
  (let
    (
      (caller tx-sender)
      (emergency-data (unwrap! (map-get? emergency-alerts { emergency-id: emergency-id }) (err u314)))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (get active emergency-data) (err u315))
    
    (map-set emergency-alerts
      { emergency-id: emergency-id }
      (merge emergency-data {
        active: false,
        resolved-timestamp: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

(define-read-only (get-emergency-alert (emergency-id uint))
  (map-get? emergency-alerts { emergency-id: emergency-id })
)

(define-read-only (get-route-deviation (route-id uint))
  (map-get? route-deviations { route-id: route-id })
)

(define-read-only (is-emergency-active (emergency-id uint))
  (match (map-get? emergency-alerts { emergency-id: emergency-id })
    emergency-data
      (get active emergency-data)
    false
  )
)

(define-read-only (get-incident-severity (incident-id uint))
  (match (map-get? incidents { incident-id: incident-id })
    incident-data
      (some (get severity incident-data))
    none
  )
)

(define-read-only (count-active-incidents)
  (var-get next-incident-id)
)

(define-read-only (count-active-emergencies)
  (var-get next-emergency-id)
)

;; private functions
(define-private (calculate-response-priority (severity uint) (incident-type (string-ascii 50)))
  (if (>= severity u8)
    u1 ;; Critical
    (if (>= severity u5)
      u2 ;; High
      u3 ;; Normal
    )
  )
)

(define-private (should-auto-escalate (severity uint) (response-time uint))
  (or
    (>= severity u9)
    (> response-time (var-get emergency-response-time))
  )
)

(define-private (validate-location (lat (string-ascii 20)) (lng (string-ascii 20)))
  (and
    (> (len lat) u0)
    (> (len lng) u0)
  )
)