;; title: safe-transport-rewards
;; version: 1.0.0
;; summary: Token rewards for drivers maintaining safety standards and passengers respecting driver safety
;; description: Comprehensive reward and incentive system for ride-sharing safety compliance

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-INSUFFICIENT-BALANCE (err u401))
(define-constant ERR-INVALID-AMOUNT (err u402))
(define-constant ERR-REWARD-NOT-FOUND (err u403))
(define-constant ERR-ALREADY-CLAIMED (err u404))
(define-constant ERR-COOLDOWN-ACTIVE (err u406))

;; Token constants
(define-constant TOKEN-NAME "SafeTransport Token")
(define-constant TOKEN-SYMBOL "SAFE")
(define-constant TOKEN-DECIMALS u6)
(define-constant TOKEN-MAX-SUPPLY u1000000000000) ;; 1 billion tokens with 6 decimals

;; Reward constants
(define-constant SAFETY-MILESTONE-REWARD u100000000) ;; 100 tokens
(define-constant GOOD-BEHAVIOR-REWARD u50000000) ;; 50 tokens
(define-constant INCIDENT-FREE-BONUS u200000000) ;; 200 tokens
(define-constant MINIMUM-STAKE u1000000000) ;; 1000 tokens

;; data vars
(define-data-var token-total-supply uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var reward-pool-balance uint u0)
(define-data-var next-reward-id uint u1)
(define-data-var next-stake-id uint u1)
(define-data-var reward-cooldown uint u144) ;; ~24 hours in blocks
(define-data-var minimum-safety-score uint u80)

;; Token balances and allowances
(define-map token-balances
  { account: principal }
  { balance: uint }
)

(define-map token-allowances
  { owner: principal, spender: principal }
  { allowance: uint }
)

;; Reward system maps
(define-map reward-records
  { reward-id: uint }
  {
    recipient: principal,
    reward-type: (string-ascii 50),
    amount: uint,
    earned-date: uint,
    claimed: bool,
    claim-date: (optional uint),
    milestone-achieved: (string-ascii 100),
    safety-score-at-time: uint,
    rides-completed: uint
  }
)

(define-map user-rewards
  { user: principal }
  {
    total-earned: uint,
    total-claimed: uint,
    last-claim-date: uint,
    reward-ids: (list 50 uint),
    current-streak: uint,
    best-streak: uint,
    safety-milestones: uint
  }
)

(define-map safety-stakes
  { stake-id: uint }
  {
    staker: principal,
    amount: uint,
    stake-date: uint,
    lock-duration: uint,
    reward-multiplier: uint,
    slashed: bool,
    slash-reason: (optional (string-ascii 200)),
    withdrawable: bool
  }
)

(define-map user-stakes
  { user: principal }
  {
    total-staked: uint,
    active-stakes: (list 10 uint),
    total-slashed: uint,
    reputation-score: uint,
    last-stake-date: uint
  }
)

(define-map penalty-records
  { user: principal, penalty-id: uint }
  {
    penalty-type: (string-ascii 50),
    amount: uint,
    applied-date: uint,
    reason: (string-ascii 200),
    resolved: bool,
    resolution-date: (optional uint)
  }
)

;; public functions

;; Token functions
(define-public (mint-tokens (recipient principal) (amount uint))
  (let
    (
      (caller tx-sender)
      (current-supply (var-get token-total-supply))
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= (+ current-supply amount) TOKEN-MAX-SUPPLY) (err u409))
    
    (let
      (
        (current-balance (default-to u0 (get balance (map-get? token-balances { account: recipient }))))
      )
      (map-set token-balances
        { account: recipient }
        { balance: (+ current-balance amount) }
      )
      
      (var-set token-total-supply (+ current-supply amount))
      (ok amount)
    )
  )
)

(define-public (transfer (recipient principal) (amount uint))
  (let
    (
      (caller tx-sender)
      (sender-balance (default-to u0 (get balance (map-get? token-balances { account: caller }))))
      (recipient-balance (default-to u0 (get balance (map-get? token-balances { account: recipient }))))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    (map-set token-balances { account: caller } { balance: (- sender-balance amount) })
    (map-set token-balances { account: recipient } { balance: (+ recipient-balance amount) })
    
    (ok amount)
  )
)

;; Reward functions
(define-public (award-safety-milestone (recipient principal) (milestone (string-ascii 100)) (safety-score uint) (rides-completed uint))
  (let
    (
      (reward-id (var-get next-reward-id))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (>= safety-score (var-get minimum-safety-score)) (err u410))
    
    (map-set reward-records
      { reward-id: reward-id }
      {
        recipient: recipient,
        reward-type: "safety-milestone",
        amount: SAFETY-MILESTONE-REWARD,
        earned-date: stacks-block-height,
        claimed: false,
        claim-date: none,
        milestone-achieved: milestone,
        safety-score-at-time: safety-score,
        rides-completed: rides-completed
      }
    )
    
    (let
      (
        (user-reward-data (default-to
          { total-earned: u0, total-claimed: u0, last-claim-date: u0, reward-ids: (list), current-streak: u0, best-streak: u0, safety-milestones: u0 }
          (map-get? user-rewards { user: recipient })
        ))
      )
      (map-set user-rewards
        { user: recipient }
        (merge user-reward-data {
          total-earned: (+ (get total-earned user-reward-data) SAFETY-MILESTONE-REWARD),
          reward-ids: (unwrap! (as-max-len? (append (get reward-ids user-reward-data) reward-id) u50) (err u411)),
          safety-milestones: (+ (get safety-milestones user-reward-data) u1)
        })
      )
    )
    
    (var-set next-reward-id (+ reward-id u1))
    (ok reward-id)
  )
)

(define-public (claim-reward (reward-id uint))
  (let
    (
      (caller tx-sender)
      (reward-data (unwrap! (map-get? reward-records { reward-id: reward-id }) ERR-REWARD-NOT-FOUND))
      (user-reward-data (unwrap! (map-get? user-rewards { user: caller }) (err u413)))
    )
    (asserts! (is-eq caller (get recipient reward-data)) ERR-UNAUTHORIZED)
    (asserts! (not (get claimed reward-data)) ERR-ALREADY-CLAIMED)
    (asserts! (> (- stacks-block-height (get last-claim-date user-reward-data)) (var-get reward-cooldown)) ERR-COOLDOWN-ACTIVE)
    
    (let
      (
        (reward-amount (get amount reward-data))
        (caller-balance (default-to u0 (get balance (map-get? token-balances { account: caller }))))
      )
      (map-set token-balances
        { account: caller }
        { balance: (+ caller-balance reward-amount) }
      )
      
      (map-set reward-records
        { reward-id: reward-id }
        (merge reward-data {
          claimed: true,
          claim-date: (some stacks-block-height)
        })
      )
      
      (map-set user-rewards
        { user: caller }
        (merge user-reward-data {
          total-claimed: (+ (get total-claimed user-reward-data) reward-amount),
          last-claim-date: stacks-block-height
        })
      )
      
      (ok reward-amount)
    )
  )
)

;; Staking functions
(define-public (stake-tokens (amount uint) (lock-duration uint))
  (let
    (
      (stake-id (var-get next-stake-id))
      (caller tx-sender)
      (caller-balance (default-to u0 (get balance (map-get? token-balances { account: caller }))))
    )
    (asserts! (>= amount MINIMUM-STAKE) ERR-INVALID-AMOUNT)
    (asserts! (>= caller-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> lock-duration u0) ERR-INVALID-AMOUNT)
    
    (map-set token-balances
      { account: caller }
      { balance: (- caller-balance amount) }
    )
    
    (map-set safety-stakes
      { stake-id: stake-id }
      {
        staker: caller,
        amount: amount,
        stake-date: stacks-block-height,
        lock-duration: lock-duration,
        reward-multiplier: (calculate-stake-multiplier lock-duration),
        slashed: false,
        slash-reason: none,
        withdrawable: false
      }
    )
    
    (let
      (
        (user-stake-data (default-to
          { total-staked: u0, active-stakes: (list), total-slashed: u0, reputation-score: u100, last-stake-date: u0 }
          (map-get? user-stakes { user: caller })
        ))
      )
      (map-set user-stakes
        { user: caller }
        (merge user-stake-data {
          total-staked: (+ (get total-staked user-stake-data) amount),
          active-stakes: (unwrap! (as-max-len? (append (get active-stakes user-stake-data) stake-id) u10) (err u414)),
          last-stake-date: stacks-block-height
        })
      )
    )
    
    (var-set next-stake-id (+ stake-id u1))
    (ok stake-id)
  )
)

(define-public (apply-penalty (user principal) (penalty-type (string-ascii 50)) (penalty-amount uint) (reason (string-ascii 200)))
  (let
    (
      (caller tx-sender)
      (user-balance (default-to u0 (get balance (map-get? token-balances { account: user }))))
      (penalty-id u1)
    )
    (asserts! (is-eq caller (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (> penalty-amount u0) ERR-INVALID-AMOUNT)
    
    (let
      (
        (actual-penalty (if (<= penalty-amount user-balance) penalty-amount user-balance))
      )
      (map-set token-balances
        { account: user }
        { balance: (- user-balance actual-penalty) }
      )
      
      (map-set penalty-records
        { user: user, penalty-id: penalty-id }
        {
          penalty-type: penalty-type,
          amount: actual-penalty,
          applied-date: stacks-block-height,
          reason: reason,
          resolved: false,
          resolution-date: none
        }
      )
      
      (ok actual-penalty)
    )
  )
)

;; read only functions
(define-read-only (get-token-balance (account principal))
  (default-to u0 (get balance (map-get? token-balances { account: account })))
)

(define-read-only (get-total-supply)
  (var-get token-total-supply)
)

(define-read-only (get-reward-record (reward-id uint))
  (map-get? reward-records { reward-id: reward-id })
)

(define-read-only (get-user-rewards (user principal))
  (map-get? user-rewards { user: user })
)

(define-read-only (get-stake-info (stake-id uint))
  (map-get? safety-stakes { stake-id: stake-id })
)

(define-read-only (get-user-stakes (user principal))
  (map-get? user-stakes { user: user })
)

(define-read-only (calculate-total-rewards (user principal))
  (match (map-get? user-rewards { user: user })
    user-data
      (- (get total-earned user-data) (get total-claimed user-data))
    u0
  )
)

(define-read-only (is-eligible-for-reward (user principal) (minimum-score uint))
  (let
    (
      (user-stake-data (map-get? user-stakes { user: user }))
    )
    (match user-stake-data
      stake-data
        (and
          (>= (get reputation-score stake-data) minimum-score)
          (> (get total-staked stake-data) u0)
        )
      false
    )
  )
)

;; private functions
(define-private (calculate-stake-multiplier (lock-duration uint))
  (if (>= lock-duration u4320) ;; ~30 days
    u150 ;; 1.5x multiplier
    (if (>= lock-duration u2160) ;; ~15 days
      u125 ;; 1.25x multiplier
      u100 ;; 1.0x multiplier
    )
  )
)

(define-private (calculate-reward-with-multiplier (base-reward uint) (multiplier uint))
  (/ (* base-reward multiplier) u100)
)

(define-private (update-user-streak (user principal) (positive bool))
  (match (map-get? user-rewards { user: user })
    user-data
      (if positive
        (let
          (
            (new-streak (+ (get current-streak user-data) u1))
          )
          (map-set user-rewards
            { user: user }
            (merge user-data {
              current-streak: new-streak,
              best-streak: (if (> new-streak (get best-streak user-data)) new-streak (get best-streak user-data))
            })
          )
        )
        (map-set user-rewards
          { user: user }
          (merge user-data { current-streak: u0 })
        )
      )
    false
  )
)