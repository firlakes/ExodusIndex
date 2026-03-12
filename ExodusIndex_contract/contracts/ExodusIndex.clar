;; ExodusIndex - Synthetic Asset Contract for Climate Displacement Index Tracking
;; Tracks a synthetic index representing climate-driven displacement events worldwide.
;; Users can mint synthetic index tokens, redeem them, and participate in index updates.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-INVALID-AMOUNT        (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u102))
(define-constant ERR-INSUFFICIENT-COLLAT   (err u103))
(define-constant ERR-POSITION-NOT-FOUND    (err u104))
(define-constant ERR-INDEX-FROZEN          (err u105))
(define-constant ERR-ORACLE-STALE          (err u106))
(define-constant ERR-BELOW-MIN-COLLAT      (err u107))
(define-constant ERR-ALREADY-INITIALIZED   (err u108))
(define-constant ERR-NOT-INITIALIZED       (err u109))
(define-constant ERR-LIQUIDATION-NOT-DUE   (err u110))
(define-constant ERR-ZERO-PRICE            (err u111))
(define-constant ERR-COOLDOWN-ACTIVE       (err u112))
(define-constant ERR-MAX-SUPPLY-REACHED    (err u113))

;; Collateralization ratios (in basis points, 10000 = 100%)
(define-constant MIN-COLLAT-RATIO     u15000) ;; 150% minimum collateralization
(define-constant LIQ-COLLAT-RATIO     u12000) ;; 120% liquidation threshold
(define-constant LIQ-PENALTY          u1000)  ;; 10% liquidation penalty
(define-constant PRECISION            u1000000) ;; 6 decimal precision
(define-constant MAX-SUPPLY           u1000000000000) ;; 1,000,000 tokens (6 decimals)
(define-constant ORACLE-STALENESS     u144)   ;; ~24 hours in blocks
(define-constant MINT-COOLDOWN-BLOCKS u6)     ;; ~1 hour cooldown between mints
(define-constant FEE-BASIS-POINTS     u30)    ;; 0.30% protocol fee

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var contract-initialized bool false)
(define-data-var index-frozen bool false)
(define-data-var total-supply uint u0)
(define-data-var total-collateral uint u0)

;; Index price oracle data
(define-data-var index-price uint u0)              ;; price in uSTX per index token (6 decimals)
(define-data-var index-price-block uint u0)        ;; block at which price was last updated
(define-data-var index-displacement-score uint u0) ;; raw displacement score (0-1000000)
(define-data-var index-region-count uint u0)       ;; number of tracked displacement regions

;; Protocol treasury
(define-data-var protocol-fees-collected uint u0)
(define-data-var treasury-address principal CONTRACT-OWNER)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Token balances for synthetic index tokens
(define-map token-balances principal uint)

;; Collateral positions: each user's minted tokens and deposited collateral
(define-map positions
  principal
  {
    collateral-amount: uint,   ;; uSTX deposited as collateral
    tokens-minted:     uint,   ;; synthetic index tokens minted
    last-mint-block:   uint,   ;; block of last mint (for cooldown)
    opened-at-price:   uint    ;; index price when position was opened/updated
  }
)

;; Authorized oracle principals (can update index price)
(define-map oracle-whitelist principal bool)

;; Regional displacement data points
(define-map displacement-regions
  uint  ;; region ID
  {
    region-name:        (string-ascii 64),
    displacement-score: uint,   ;; 0 to 1000000
    population-affected: uint,  ;; estimated population count
    last-updated-block: uint,
    reporter:           principal
  }
)

;; Governance: approved price reporters / data contributors
(define-map data-contributors principal bool)

;; ============================================================
;; PRIVATE FUNCTIONS
;; ============================================================

;; Calculate the collateralization ratio for a given position (in basis points)
(define-private (get-collat-ratio (collateral uint) (tokens uint) (price uint))
  (if (or (is-eq tokens u0) (is-eq price u0))
    u0
    ;; ratio = (collateral * 10000) / (tokens * price / PRECISION)
    (/ (* collateral u10000)
       (/ (* tokens price) PRECISION))
  )
)

;; Check if oracle data is fresh enough
(define-private (is-oracle-fresh)
  (let ((last-update (var-get index-price-block)))
    (if (is-eq last-update u0)
      false
      (<= (- stacks-block-height last-update) ORACLE-STALENESS)
    )
  )
)

;; Calculate protocol fee on an amount
(define-private (calculate-fee (amount uint))
  (/ (* amount FEE-BASIS-POINTS) u10000)
)

;; Get current token balance for a principal
(define-private (get-balance-of (account principal))
  (default-to u0 (map-get? token-balances account))
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get the current index price and metadata
(define-read-only (get-index-price)
  (ok {
    price:              (var-get index-price),
    block:              (var-get index-price-block),
    is-fresh:           (is-oracle-fresh),
    displacement-score: (var-get index-displacement-score),
    region-count:       (var-get index-region-count)
  })
)

;; Get token balance for a given account
(define-read-only (get-balance (account principal))
  (ok (get-balance-of account))
)

;; Get total supply of synthetic index tokens
(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

;; Get a user's collateral position details
(define-read-only (get-position (account principal))
  (match (map-get? positions account)
    position (ok position)
    (err ERR-POSITION-NOT-FOUND)
  )
)

;; Get collateralization ratio for a given user (in basis points)
(define-read-only (get-user-collat-ratio (account principal))
  (match (map-get? positions account)
    position
      (ok (get-collat-ratio
            (get collateral-amount position)
            (get tokens-minted position)
            (var-get index-price)))
    (err ERR-POSITION-NOT-FOUND)
  )
)

;; Check whether a position is eligible for liquidation
(define-read-only (is-liquidatable (account principal))
  (match (map-get? positions account)
    position
      (let (
        (ratio (get-collat-ratio
                  (get collateral-amount position)
                  (get tokens-minted position)
                  (var-get index-price)))
      )
        (ok (and
              (> (get tokens-minted position) u0)
              (< ratio LIQ-COLLAT-RATIO)
            ))
      )
    (err ERR-POSITION-NOT-FOUND)
  )
)

;; Get displacement region data
(define-read-only (get-region (region-id uint))
  (match (map-get? displacement-regions region-id)
    region (ok region)
    (err ERR-POSITION-NOT-FOUND)
  )
)

;; Get protocol-level statistics
(define-read-only (get-protocol-stats)
  (ok {
    total-supply:     (var-get total-supply),
    total-collateral: (var-get total-collateral),
    protocol-fees:    (var-get protocol-fees-collected),
    index-frozen:     (var-get index-frozen),
    current-price:    (var-get index-price),
    oracle-fresh:     (is-oracle-fresh),
    max-supply:       MAX-SUPPLY
  })
)

;; Check if a principal is a whitelisted oracle
(define-read-only (is-oracle (account principal))
  (ok (default-to false (map-get? oracle-whitelist account)))
)

;; Check if a principal is a data contributor
(define-read-only (is-contributor (account principal))
  (ok (default-to false (map-get? data-contributors account)))
)

;; ============================================================
;; INITIALIZATION
;; ============================================================

(define-public (initialize (initial-price uint) (treasury principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (> initial-price u0) ERR-ZERO-PRICE)
    (var-set index-price initial-price)
    (var-set index-price-block stacks-block-height)
    (var-set treasury-address treasury)
    (var-set contract-initialized true)
    (map-set oracle-whitelist CONTRACT-OWNER true)
    (map-set data-contributors CONTRACT-OWNER true)
    (ok true)
  )
)

;; ============================================================
;; ORACLE / PRICE UPDATE FUNCTIONS
;; ============================================================

;; Update the index price -- only whitelisted oracles may call this
(define-public (update-index-price (new-price uint))
  (begin
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (default-to false (map-get? oracle-whitelist tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get index-frozen)) ERR-INDEX-FROZEN)
    (asserts! (> new-price u0) ERR-ZERO-PRICE)
    (var-set index-price new-price)
    (var-set index-price-block stacks-block-height)
    (ok true)
  )
)

;; Submit a displacement data point for a region
(define-public (submit-region-data
    (region-id           uint)
    (region-name         (string-ascii 64))
    (displacement-score  uint)
    (population-affected uint))
  (begin
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (default-to false (map-get? data-contributors tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get index-frozen)) ERR-INDEX-FROZEN)
    (asserts! (<= displacement-score u1000000) ERR-INVALID-AMOUNT)
    (map-set displacement-regions region-id {
      region-name:        region-name,
      displacement-score: displacement-score,
      population-affected: population-affected,
      last-updated-block:  stacks-block-height,
      reporter:            tx-sender
    })
    ;; Update aggregate displacement score with the latest submitted value
    (var-set index-displacement-score displacement-score)
    (var-set index-region-count (+ (var-get index-region-count) u1))
    (ok true)
  )
)

;; ============================================================
;; COLLATERAL AND MINTING
;; ============================================================

;; Deposit STX collateral and mint synthetic index tokens
(define-public (mint-tokens (collateral-amount uint) (tokens-to-mint uint))
  (let (
    (current-price   (var-get index-price))
    (existing-pos    (default-to
                       { collateral-amount: u0, tokens-minted: u0,
                         last-mint-block: u0, opened-at-price: u0 }
                       (map-get? positions tx-sender)))
    (fee             (calculate-fee collateral-amount))
    (net-collateral  (- collateral-amount fee))
    (new-collat-tot  (+ (get collateral-amount existing-pos) net-collateral))
    (new-tokens      (+ (get tokens-minted existing-pos) tokens-to-mint))
    (ratio           (get-collat-ratio new-collat-tot new-tokens current-price))
  )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get index-frozen)) ERR-INDEX-FROZEN)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)
    (asserts! (> collateral-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> tokens-to-mint u0) ERR-INVALID-AMOUNT)
    (asserts! (>= ratio MIN-COLLAT-RATIO) ERR-BELOW-MIN-COLLAT)
    (asserts! (<= (+ (var-get total-supply) tokens-to-mint) MAX-SUPPLY) ERR-MAX-SUPPLY-REACHED)
    ;; Enforce per-user mint cooldown
    (asserts!
      (>= (- stacks-block-height (get last-mint-block existing-pos)) MINT-COOLDOWN-BLOCKS)
      ERR-COOLDOWN-ACTIVE)
    ;; Transfer full collateral from user to contract
    (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
    ;; Forward fee portion to treasury
    (try! (as-contract (stx-transfer? fee tx-sender (var-get treasury-address))))
    ;; Record updated position
    (map-set positions tx-sender {
      collateral-amount: new-collat-tot,
      tokens-minted:     new-tokens,
      last-mint-block:   stacks-block-height,
      opened-at-price:   current-price
    })
    ;; Credit minted tokens to user
    (map-set token-balances tx-sender
      (+ (get-balance-of tx-sender) tokens-to-mint))
    ;; Update global state
    (var-set total-supply (+ (var-get total-supply) tokens-to-mint))
    (var-set total-collateral (+ (var-get total-collateral) net-collateral))
    (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
    (ok { tokens-minted: tokens-to-mint, fee-paid: fee, collat-ratio: ratio })
  )
)

;; Burn synthetic tokens and reclaim proportional collateral
(define-public (redeem-tokens (tokens-to-burn uint))
  (let (
    (position      (unwrap! (map-get? positions tx-sender) ERR-POSITION-NOT-FOUND))
    (user-balance  (get-balance-of tx-sender))
    (tokens-minted (get tokens-minted position))
    (collateral    (get collateral-amount position))
    ;; Proportional collateral to return
    (collat-return (if (is-eq tokens-minted u0)
                     u0
                     (/ (* collateral tokens-to-burn) tokens-minted)))
    (fee           (calculate-fee collat-return))
    (net-return    (- collat-return fee))
    (new-tokens    (- tokens-minted tokens-to-burn))
    (new-collat    (- collateral collat-return))
  )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get index-frozen)) ERR-INDEX-FROZEN)
    (asserts! (> tokens-to-burn u0) ERR-INVALID-AMOUNT)
    (asserts! (>= user-balance tokens-to-burn) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= tokens-minted tokens-to-burn) ERR-INSUFFICIENT-BALANCE)
    ;; Remaining position must stay healthy unless fully closed
    (asserts!
      (or
        (is-eq new-tokens u0)
        (>= (get-collat-ratio new-collat new-tokens (var-get index-price)) MIN-COLLAT-RATIO)
      )
      ERR-BELOW-MIN-COLLAT)
    ;; Burn tokens from user
    (map-set token-balances tx-sender (- user-balance tokens-to-burn))
    ;; Return net collateral to user
    (try! (as-contract (stx-transfer? net-return tx-sender tx-sender)))
    ;; Forward fee to treasury
    (try! (as-contract (stx-transfer? fee tx-sender (var-get treasury-address))))
    ;; Update or close the position
    (if (is-eq new-tokens u0)
      (map-delete positions tx-sender)
      (map-set positions tx-sender (merge position {
        collateral-amount: new-collat,
        tokens-minted:     new-tokens
      }))
    )
    ;; Update global state
    (var-set total-supply (- (var-get total-supply) tokens-to-burn))
    (var-set total-collateral (- (var-get total-collateral) collat-return))
    (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
    (ok { collateral-returned: net-return, fee-paid: fee })
  )
)

;; Deposit additional collateral into an existing position without minting new tokens
(define-public (add-collateral (amount uint))
  (let (
    (position (unwrap! (map-get? positions tx-sender) ERR-POSITION-NOT-FOUND))
  )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get index-frozen)) ERR-INDEX-FROZEN)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set positions tx-sender (merge position {
      collateral-amount: (+ (get collateral-amount position) amount)
    }))
    (var-set total-collateral (+ (var-get total-collateral) amount))
    (ok { new-collateral: (+ (get collateral-amount position) amount) })
  )
)

;; Transfer synthetic index tokens between accounts
(define-public (transfer (amount uint) (sender principal) (recipient principal))
  (let (
    (sender-balance (get-balance-of sender))
  )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
    (map-set token-balances sender (- sender-balance amount))
    (map-set token-balances recipient (+ (get-balance-of recipient) amount))
    (ok true)
  )
)

;; ============================================================
;; LIQUIDATION
;; ============================================================

;; Liquidate an undercollateralized position.
;; The liquidator burns tokens and receives seized collateral plus a penalty bonus.
(define-public (liquidate (account principal) (tokens-to-liquidate uint))
  (let (
    (position          (unwrap! (map-get? positions account) ERR-POSITION-NOT-FOUND))
    (current-price     (var-get index-price))
    (collateral        (get collateral-amount position))
    (tokens-minted     (get tokens-minted position))
    (ratio             (get-collat-ratio collateral tokens-minted current-price))
    (liq-balance       (get-balance-of tx-sender))
    ;; Value of tokens being liquidated in uSTX
    (token-value       (/ (* tokens-to-liquidate current-price) PRECISION))
    ;; Collateral seized = token value + penalty
    (collat-seized     (/ (* token-value (+ u10000 LIQ-PENALTY)) u10000))
    (penalty-amount    (/ (* token-value LIQ-PENALTY) u10000))
    (treasury-cut      (/ penalty-amount u2))
    (liquidator-payout (- collat-seized treasury-cut))
    (new-tokens        (- tokens-minted tokens-to-liquidate))
    (new-collat        (- collateral collat-seized))
  )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)
    (asserts! (> tokens-to-liquidate u0) ERR-INVALID-AMOUNT)
    (asserts! (< ratio LIQ-COLLAT-RATIO) ERR-LIQUIDATION-NOT-DUE)
    (asserts! (>= liq-balance tokens-to-liquidate) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= collateral collat-seized) ERR-INSUFFICIENT-COLLAT)
    ;; Burn liquidated tokens from liquidator's balance
    (map-set token-balances tx-sender (- liq-balance tokens-to-liquidate))
    ;; Pay out seized collateral to liquidator
    (try! (as-contract (stx-transfer? liquidator-payout tx-sender tx-sender)))
    ;; Treasury receives half the penalty
    (try! (as-contract (stx-transfer? treasury-cut tx-sender (var-get treasury-address))))
    ;; Update or close the liquidated position
    (if (is-eq new-tokens u0)
      (map-delete positions account)
      (map-set positions account (merge position {
        collateral-amount: new-collat,
        tokens-minted:     new-tokens
      }))
    )
    ;; Update global state
    (var-set total-supply (- (var-get total-supply) tokens-to-liquidate))
    (var-set total-collateral (- (var-get total-collateral) collat-seized))
    (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) treasury-cut))
    (ok {
      tokens-liquidated:  tokens-to-liquidate,
      collateral-seized:  collat-seized,
      liquidator-reward:  liquidator-payout,
      treasury-fee:       treasury-cut
    })
  )
)

;; ============================================================
;; ADMIN / GOVERNANCE FUNCTIONS
;; ============================================================

;; Add or remove a whitelisted oracle
(define-public (set-oracle (oracle principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set oracle-whitelist oracle authorized)
    (ok true)
  )
)

;; Add or remove an authorized data contributor
(define-public (set-contributor (contributor principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set data-contributors contributor authorized)
    (ok true)
  )
)

;; Freeze or unfreeze the index (emergency pause)
(define-public (set-freeze (frozen bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set index-frozen frozen)
    (ok true)
  )
)

;; Update the treasury recipient address
(define-public (set-treasury (new-treasury principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set treasury-address new-treasury)
    (ok true)
  )
)

;; Emergency withdrawal of contract STX -- only callable when index is frozen
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (var-get index-frozen) ERR-INDEX-FROZEN)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (ok true)
  )
)
