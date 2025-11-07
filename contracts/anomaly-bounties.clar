;; title: anomaly-bounties
;; version: 1.0.0
;; summary: Bounty marketplace for irrigation leak fixes
;; description: Create, fund, assign, and resolve leak-fix bounties with STX rewards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-already-assigned (err u106))
(define-constant err-not-assigned (err u107))
(define-constant err-invalid-input (err u108))

;; Bounty status codes
(define-constant status-open u1)
(define-constant status-assigned u2)
(define-constant status-completed u3)
(define-constant status-canceled u4)

;; Data Variables
(define-data-var bounty-nonce uint u0)
(define-data-var total-bounties-created uint u0)
(define-data-var total-bounties-completed uint u0)
(define-data-var total-stx-distributed uint u0)

;; Data Maps
(define-map bounties
  uint
  {
    owner: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    location: (string-ascii 200),
    stx-amount: uint,
    status: uint,
    fixer: (optional principal),
    completion-proof: (optional (string-ascii 256)),
    created-at: uint,
    updated-at: uint
  }
)

(define-map balances principal uint)
(define-map user-bounty-count principal uint)
(define-map fixer-completion-count principal uint)

;; Private Functions
(define-private (increment-balance (account principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? balances account))))
    (map-set balances account (+ current-balance amount))
  )
)

(define-private (decrement-balance (account principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? balances account))))
    (if (>= current-balance amount)
      (begin
        (map-set balances account (- current-balance amount))
        (ok true)
      )
      err-insufficient-funds
    )
  )
)

(define-private (increment-user-bounty-count (user principal))
  (let ((current-count (default-to u0 (map-get? user-bounty-count user))))
    (map-set user-bounty-count user (+ current-count u1))
  )
)

(define-private (increment-fixer-completion-count (fixer principal))
  (let ((current-count (default-to u0 (map-get? fixer-completion-count fixer))))
    (map-set fixer-completion-count fixer (+ current-count u1))
  )
)

;; Public Functions
(define-public (open-bounty 
    (title (string-ascii 100))
    (description (string-utf8 500))
    (location (string-ascii 200))
    (stx-amount uint)
  )
  (let
    (
      (bounty-id (var-get bounty-nonce))
      (sender tx-sender)
    )
    (asserts! (> stx-amount u0) err-invalid-amount)
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    
    (try! (stx-transfer? stx-amount sender (as-contract tx-sender)))
    
    (map-set bounties bounty-id {
      owner: sender,
      title: title,
      description: description,
      location: location,
      stx-amount: stx-amount,
      status: status-open,
      fixer: none,
      completion-proof: none,
      created-at: stacks-block-height,
      updated-at: stacks-block-height
    })
    
    (var-set bounty-nonce (+ bounty-id u1))
    (var-set total-bounties-created (+ (var-get total-bounties-created) u1))
    (increment-user-bounty-count sender)
    
    (ok bounty-id)
  )
)

(define-public (assign-fixer (bounty-id uint) (fixer principal))
  (let
    (
      (bounty (unwrap! (map-get? bounties bounty-id) err-not-found))
      (sender tx-sender)
    )
    (asserts! (is-eq sender (get owner bounty)) err-unauthorized)
    (asserts! (is-eq (get status bounty) status-open) err-invalid-status)
    
    (map-set bounties bounty-id (merge bounty {
      fixer: (some fixer),
      status: status-assigned,
      updated-at: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (unassign-fixer (bounty-id uint))
  (let
    (
      (bounty (unwrap! (map-get? bounties bounty-id) err-not-found))
      (sender tx-sender)
    )
    (asserts! (is-eq sender (get owner bounty)) err-unauthorized)
    (asserts! (is-eq (get status bounty) status-assigned) err-invalid-status)
    
    (map-set bounties bounty-id (merge bounty {
      fixer: none,
      status: status-open,
      updated-at: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (submit-completion (bounty-id uint) (proof (string-ascii 256)))
  (let
    (
      (bounty (unwrap! (map-get? bounties bounty-id) err-not-found))
      (sender tx-sender)
      (assigned-fixer (unwrap! (get fixer bounty) err-not-assigned))
    )
    (asserts! (is-eq sender assigned-fixer) err-unauthorized)
    (asserts! (is-eq (get status bounty) status-assigned) err-invalid-status)
    (asserts! (> (len proof) u0) err-invalid-input)
    
    (map-set bounties bounty-id (merge bounty {
      completion-proof: (some proof),
      updated-at: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (finalize-bounty (bounty-id uint))
  (let
    (
      (bounty (unwrap! (map-get? bounties bounty-id) err-not-found))
      (sender tx-sender)
      (assigned-fixer (unwrap! (get fixer bounty) err-not-assigned))
      (reward-amount (get stx-amount bounty))
    )
    (asserts! (is-eq sender (get owner bounty)) err-unauthorized)
    (asserts! (is-eq (get status bounty) status-assigned) err-invalid-status)
    (asserts! (is-some (get completion-proof bounty)) err-invalid-input)
    
    (map-set bounties bounty-id (merge bounty {
      status: status-completed,
      updated-at: stacks-block-height
    }))
    
    (increment-balance assigned-fixer reward-amount)
    (var-set total-bounties-completed (+ (var-get total-bounties-completed) u1))
    (var-set total-stx-distributed (+ (var-get total-stx-distributed) reward-amount))
    (increment-fixer-completion-count assigned-fixer)
    
    (ok true)
  )
)

(define-public (cancel-bounty (bounty-id uint))
  (let
    (
      (bounty (unwrap! (map-get? bounties bounty-id) err-not-found))
      (sender tx-sender)
      (refund-amount (get stx-amount bounty))
    )
    (asserts! (is-eq sender (get owner bounty)) err-unauthorized)
    (asserts! (is-eq (get status bounty) status-open) err-invalid-status)
    
    (map-set bounties bounty-id (merge bounty {
      status: status-canceled,
      updated-at: stacks-block-height
    }))
    
    (increment-balance sender refund-amount)
    
    (ok true)
  )
)

(define-public (withdraw)
  (let
    (
      (sender tx-sender)
      (amount (default-to u0 (map-get? balances sender)))
    )
    (asserts! (> amount u0) err-insufficient-funds)
    
    (try! (decrement-balance sender amount))
    (try! (as-contract (stx-transfer? amount tx-sender sender)))
    
    (ok amount)
  )
)

;; Read-Only Functions
(define-read-only (get-bounty (bounty-id uint))
  (map-get? bounties bounty-id)
)

(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? balances account))
)

(define-read-only (get-user-bounty-count (user principal))
  (default-to u0 (map-get? user-bounty-count user))
)

(define-read-only (get-fixer-completion-count (fixer principal))
  (default-to u0 (map-get? fixer-completion-count fixer))
)

(define-read-only (get-total-bounties-created)
  (var-get total-bounties-created)
)

(define-read-only (get-total-bounties-completed)
  (var-get total-bounties-completed)
)

(define-read-only (get-total-stx-distributed)
  (var-get total-stx-distributed)
)

(define-read-only (get-next-bounty-id)
  (var-get bounty-nonce)
)

