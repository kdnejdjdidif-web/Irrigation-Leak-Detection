;; title: savings-sharing
;; version: 1.0.0
;; summary: Share-of-savings accounting and payouts for irrigation fixes
;; description: Track baseline usage, measure actual consumption, compute savings, distribute STX payouts

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-insufficient-funds (err u204))
(define-constant err-site-inactive (err u205))
(define-constant err-invalid-shares (err u206))
(define-constant err-share-overflow (err u207))
(define-constant err-already-exists (err u208))

;; Basis points for share calculations (100% = 10000)
(define-constant basis-points-total u10000)

;; Data Variables
(define-data-var site-nonce uint u0)
(define-data-var reading-nonce uint u0)
(define-data-var total-sites-registered uint u0)
(define-data-var total-savings-computed uint u0)
(define-data-var total-pool-funded uint u0)

;; Data Maps
(define-map sites
  uint
  {
    owner: principal,
    baseline-usage: uint,
    description: (string-utf8 500),
    active: bool,
    total-savings: uint,
    pool-balance: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map readings
  { site-id: uint, reading-id: uint }
  {
    timestamp: uint,
    actual-usage: uint,
    savings: uint,
    recorded-by: principal
  }
)

(define-map site-reading-count uint uint)

(define-map contributor-shares
  { site-id: uint, contributor: principal }
  uint
)

(define-map contributor-list
  uint
  (list 20 principal)
)

(define-map balances principal uint)
(define-map total-shares-per-site uint uint)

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

(define-private (calculate-savings (baseline uint) (actual uint))
  (if (> baseline actual)
    (- baseline actual)
    u0
  )
)

(define-private (distribute-to-contributor (site-id uint) (contributor principal) (pool-amount uint))
  (let
    (
      (share-bps (default-to u0 (map-get? contributor-shares { site-id: site-id, contributor: contributor })))
      (payout (/ (* pool-amount share-bps) basis-points-total))
    )
    (if (> payout u0)
      (increment-balance contributor payout)
      false
    )
  )
)

;; Public Functions
(define-public (register-site
    (baseline-usage uint)
    (description (string-utf8 500))
  )
  (let
    (
      (site-id (var-get site-nonce))
      (sender tx-sender)
    )
    (asserts! (> baseline-usage u0) err-invalid-input)
    
    (map-set sites site-id {
      owner: sender,
      baseline-usage: baseline-usage,
      description: description,
      active: true,
      total-savings: u0,
      pool-balance: u0,
      created-at: stacks-block-height,
      updated-at: stacks-block-height
    })
    
    (map-set site-reading-count site-id u0)
    (var-set site-nonce (+ site-id u1))
    (var-set total-sites-registered (+ (var-get total-sites-registered) u1))
    
    (ok site-id)
  )
)

(define-public (set-contributor-shares
    (site-id uint)
    (contributors (list 20 { contributor: principal, share-bps: uint }))
  )
  (let
    (
      (site (unwrap! (map-get? sites site-id) err-not-found))
      (sender tx-sender)
    )
    (asserts! (is-eq sender (get owner site)) err-unauthorized)
    (asserts! (get active site) err-site-inactive)
    
    (let
      (
        (total-bps (fold + (map get-share-bps contributors) u0))
      )
      (asserts! (is-eq total-bps basis-points-total) err-invalid-shares)
      
      (fold set-contributor-share-iter contributors site-id)
      
      (map-set total-shares-per-site site-id total-bps)
      
      (ok true)
    )
  )
)

(define-private (get-share-bps (entry { contributor: principal, share-bps: uint }))
  (get share-bps entry)
)

(define-private (set-contributor-share-iter (entry { contributor: principal, share-bps: uint }) (site-id uint))
  (begin
    (map-set contributor-shares
      { site-id: site-id, contributor: (get contributor entry) }
      (get share-bps entry)
    )
    site-id
  )
)

(define-public (log-reading
    (site-id uint)
    (actual-usage uint)
  )
  (let
    (
      (site (unwrap! (map-get? sites site-id) err-not-found))
      (sender tx-sender)
      (reading-count (default-to u0 (map-get? site-reading-count site-id)))
      (baseline (get baseline-usage site))
      (savings (calculate-savings baseline actual-usage))
    )
    (asserts! (is-eq sender (get owner site)) err-unauthorized)
    (asserts! (get active site) err-site-inactive)
    
    (map-set readings
      { site-id: site-id, reading-id: reading-count }
      {
        timestamp: stacks-block-height,
        actual-usage: actual-usage,
        savings: savings,
        recorded-by: sender
      }
    )
    
    (map-set sites site-id (merge site {
      total-savings: (+ (get total-savings site) savings),
      updated-at: stacks-block-height
    }))
    
    (map-set site-reading-count site-id (+ reading-count u1))
    (var-set total-savings-computed (+ (var-get total-savings-computed) savings))
    
    (ok reading-count)
  )
)

(define-public (fund-pool (site-id uint) (amount uint))
  (let
    (
      (site (unwrap! (map-get? sites site-id) err-not-found))
      (sender tx-sender)
    )
    (asserts! (> amount u0) err-invalid-input)
    (asserts! (get active site) err-site-inactive)
    
    (try! (stx-transfer? amount sender (as-contract tx-sender)))
    
    (map-set sites site-id (merge site {
      pool-balance: (+ (get pool-balance site) amount),
      updated-at: stacks-block-height
    }))
    
    (var-set total-pool-funded (+ (var-get total-pool-funded) amount))
    
    (ok true)
  )
)

(define-public (distribute-shares (site-id uint) (contributors (list 20 principal)))
  (let
    (
      (site (unwrap! (map-get? sites site-id) err-not-found))
      (sender tx-sender)
      (pool-amount (get pool-balance site))
    )
    (asserts! (is-eq sender (get owner site)) err-unauthorized)
    (asserts! (> pool-amount u0) err-insufficient-funds)
    (asserts! (get active site) err-site-inactive)
    
    (fold distribute-contributor-iter contributors { site-id: site-id, pool-amount: pool-amount })
    
    (map-set sites site-id (merge site {
      pool-balance: u0,
      updated-at: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-private (distribute-contributor-iter (contributor principal) (ctx { site-id: uint, pool-amount: uint }))
  (begin
    (distribute-to-contributor (get site-id ctx) contributor (get pool-amount ctx))
    ctx
  )
)

(define-public (deactivate-site (site-id uint))
  (let
    (
      (site (unwrap! (map-get? sites site-id) err-not-found))
      (sender tx-sender)
    )
    (asserts! (is-eq sender (get owner site)) err-unauthorized)
    
    (map-set sites site-id (merge site {
      active: false,
      updated-at: stacks-block-height
    }))
    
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
(define-read-only (get-site (site-id uint))
  (map-get? sites site-id)
)

(define-read-only (get-reading (site-id uint) (reading-id uint))
  (map-get? readings { site-id: site-id, reading-id: reading-id })
)

(define-read-only (get-contributor-share (site-id uint) (contributor principal))
  (default-to u0 (map-get? contributor-shares { site-id: site-id, contributor: contributor }))
)

(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? balances account))
)

(define-read-only (get-site-reading-count (site-id uint))
  (default-to u0 (map-get? site-reading-count site-id))
)

(define-read-only (get-total-sites-registered)
  (var-get total-sites-registered)
)

(define-read-only (get-total-savings-computed)
  (var-get total-savings-computed)
)

(define-read-only (get-total-pool-funded)
  (var-get total-pool-funded)
)

(define-read-only (get-next-site-id)
  (var-get site-nonce)
)

