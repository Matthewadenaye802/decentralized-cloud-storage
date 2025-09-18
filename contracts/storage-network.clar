;; storage-network
;; Decentralized cloud storage network contract
;; Manages storage provider registration, capacity allocation, and payment distribution

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-ALREADY-REGISTERED (err u402))
(define-constant ERR-NOT-REGISTERED (err u403))
(define-constant ERR-INSUFFICIENT-STAKE (err u404))
(define-constant ERR-INSUFFICIENT-CAPACITY (err u405))
(define-constant ERR-INVALID-PARAMETERS (err u406))
(define-constant ERR-PAYMENT-FAILED (err u407))
(define-constant ERR-SLASHING-FAILED (err u408))
(define-constant ERR-PROVIDER-INACTIVE (err u409))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-STAKE-AMOUNT u1000000) ;; 1 STX minimum stake
(define-constant MIN-STORAGE-CAPACITY u1000000) ;; 1MB minimum capacity
(define-constant SLASHING-PERCENTAGE u10) ;; 10% slashing penalty
(define-constant PAYMENT-CYCLE-BLOCKS u144) ;; ~1 day in blocks

;; Data variables
(define-data-var total-capacity uint u0)
(define-data-var total-used-capacity uint u0)
(define-data-var total-providers uint u0)
(define-data-var payment-pool uint u0)
(define-data-var last-payment-block uint u0)

;; Storage provider data structure
(define-map providers
  principal
  {
    stake-amount: uint,
    capacity: uint,
    used-capacity: uint,
    price-per-mb: uint,
    registration-block: uint,
    last-payment-block: uint,
    is-active: bool,
    reputation-score: uint
  }
)

;; Provider capacity history for analytics
(define-map capacity-history
  { provider: principal, block-height: uint }
  { capacity: uint, used-capacity: uint }
)

;; Payment distribution tracking
(define-map payment-history
  { provider: principal, payment-block: uint }
  { amount: uint, capacity-at-payment: uint }
)

;; Network statistics
(define-map network-stats
  uint ;; block-height
  {
    total-providers: uint,
    total-capacity: uint,
    total-used: uint,
    payment-pool-size: uint
  }
)

;; Provider registration function
(define-public (register-provider (capacity uint) (price-per-mb uint) (stake-amount uint))
  (let
    (
      (sender tx-sender)
      (current-block-height burn-block-height)
    )
    ;; Validate parameters
    (asserts! (>= stake-amount MIN-STAKE-AMOUNT) ERR-INSUFFICIENT-STAKE)
    (asserts! (>= capacity MIN-STORAGE-CAPACITY) ERR-INSUFFICIENT-CAPACITY)
    (asserts! (> price-per-mb u0) ERR-INVALID-PARAMETERS)
    (asserts! (is-none (map-get? providers sender)) ERR-ALREADY-REGISTERED)
    
    ;; Transfer stake from sender to contract
    (try! (stx-transfer? stake-amount sender (as-contract tx-sender)))
    
    ;; Register provider
    (map-set providers sender
      {
        stake-amount: stake-amount,
        capacity: capacity,
        used-capacity: u0,
        price-per-mb: price-per-mb,
        registration-block: current-block-height,
        last-payment-block: current-block-height,
        is-active: true,
        reputation-score: u100
      }
    )
    
    ;; Update network statistics
    (var-set total-capacity (+ (var-get total-capacity) capacity))
    (var-set total-providers (+ (var-get total-providers) u1))
    
    ;; Record capacity history
    (map-set capacity-history { provider: sender, block-height: current-block-height }
             { capacity: capacity, used-capacity: u0 })
    
    (ok true)
  )
)

;; Deregister provider and return stake
(define-public (deregister-provider)
  (let
    (
      (sender tx-sender)
      (provider-data (unwrap! (map-get? providers sender) ERR-NOT-REGISTERED))
      (stake-amount (get stake-amount provider-data))
      (capacity (get capacity provider-data))
      (used-capacity (get used-capacity provider-data))
    )
    ;; Ensure no data is currently stored
    (asserts! (is-eq used-capacity u0) ERR-INSUFFICIENT-CAPACITY)
    
    ;; Remove provider from registry
    (map-delete providers sender)
    
    ;; Update network statistics
    (var-set total-capacity (- (var-get total-capacity) capacity))
    (var-set total-providers (- (var-get total-providers) u1))
    
    ;; Return stake to provider
    (try! (as-contract (stx-transfer? stake-amount tx-sender sender)))
    
    (ok true)
  )
)

;; Update provider capacity
(define-public (update-capacity (new-capacity uint))
  (let
    (
      (sender tx-sender)
      (provider-data (unwrap! (map-get? providers sender) ERR-NOT-REGISTERED))
      (old-capacity (get capacity provider-data))
      (used-capacity (get used-capacity provider-data))
    )
    ;; Validate new capacity
    (asserts! (>= new-capacity MIN-STORAGE-CAPACITY) ERR-INSUFFICIENT-CAPACITY)
    (asserts! (>= new-capacity used-capacity) ERR-INSUFFICIENT-CAPACITY)
    (asserts! (get is-active provider-data) ERR-PROVIDER-INACTIVE)
    
    ;; Update provider capacity
    (map-set providers sender
      (merge provider-data { capacity: new-capacity })
    )
    
    ;; Update network total capacity
    (if (> new-capacity old-capacity)
      (var-set total-capacity (+ (var-get total-capacity) (- new-capacity old-capacity)))
      (var-set total-capacity (- (var-get total-capacity) (- old-capacity new-capacity)))
    )
    
    ;; Record capacity history (simplified)
    ;; (map-set capacity-history { provider: sender, block-height: burn-block-height }
    ;;          { capacity: new-capacity, used-capacity: used-capacity })
    
    (ok true)
  )
)

;; Allocate storage space (called by file-registry contract)
(define-public (allocate-storage (provider principal) (size uint))
  (let
    (
      (provider-data (unwrap! (map-get? providers provider) ERR-NOT-REGISTERED))
      (current-used (get used-capacity provider-data))
      (total-capacity-val (get capacity provider-data))
      (new-used (+ current-used size))
    )
    ;; Validate allocation
    (asserts! (get is-active provider-data) ERR-PROVIDER-INACTIVE)
    (asserts! (<= new-used total-capacity-val) ERR-INSUFFICIENT-CAPACITY)
    
    ;; Update provider used capacity
    (map-set providers provider
      (merge provider-data { used-capacity: new-used })
    )
    
    ;; Update network used capacity
    (var-set total-used-capacity (+ (var-get total-used-capacity) size))
    
    (ok true)
  )
)

;; Release storage space (called by file-registry contract)
(define-public (release-storage (provider principal) (size uint))
  (let
    (
      (provider-data (unwrap! (map-get? providers provider) ERR-NOT-REGISTERED))
      (current-used (get used-capacity provider-data))
      (new-used (if (>= current-used size) (- current-used size) u0))
    )
    ;; Update provider used capacity
    (map-set providers provider
      (merge provider-data { used-capacity: new-used })
    )
    
    ;; Update network used capacity
    (var-set total-used-capacity 
      (if (>= (var-get total-used-capacity) size) 
        (- (var-get total-used-capacity) size) 
        u0))
    
    (ok true)
  )
)

;; Distribute payments to active providers
(define-public (distribute-payments)
  (let
    (
      (current-block burn-block-height)
      (last-payment (var-get last-payment-block))
      (payment-amount (var-get payment-pool))
    )
    ;; Check if payment cycle has elapsed
    (asserts! (>= (- current-block last-payment) PAYMENT-CYCLE-BLOCKS) ERR-INVALID-PARAMETERS)
    (asserts! (> payment-amount u0) ERR-PAYMENT-FAILED)
    
    ;; Update last payment block
    (var-set last-payment-block current-block)
    
    ;; Reset payment pool (simplified - in practice would distribute proportionally)
    (var-set payment-pool u0)
    
    (ok true)
  )
)

;; Slash misbehaving provider
(define-public (slash-provider (provider principal))
  (let
    (
      (provider-data (unwrap! (map-get? providers provider) ERR-NOT-REGISTERED))
      (stake-amount (get stake-amount provider-data))
      (slash-amount (/ (* stake-amount SLASHING-PERCENTAGE) u100))
      (remaining-stake (- stake-amount slash-amount))
    )
    ;; Only contract owner can slash
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active provider-data) ERR-PROVIDER-INACTIVE)
    
    ;; Update provider stake and deactivate if necessary
    (map-set providers provider
      (merge provider-data 
        { 
          stake-amount: remaining-stake,
          is-active: (> remaining-stake MIN-STAKE-AMOUNT),
          reputation-score: (if (> (get reputation-score provider-data) u10) 
                             (- (get reputation-score provider-data) u10) u0)
        }
      )
    )
    
    ;; Add slashed amount to payment pool
    (var-set payment-pool (+ (var-get payment-pool) slash-amount))
    
    (ok true)
  )
)

;; Add funds to payment pool
(define-public (add-to-payment-pool (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set payment-pool (+ (var-get payment-pool) amount))
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-provider-info (provider principal))
  (map-get? providers provider)
)

(define-read-only (get-network-stats)
  {
    total-capacity: (var-get total-capacity),
    total-used-capacity: (var-get total-used-capacity),
    total-providers: (var-get total-providers),
    payment-pool: (var-get payment-pool),
    utilization-rate: (if (> (var-get total-capacity) u0)
                       (/ (* (var-get total-used-capacity) u100) (var-get total-capacity))
                       u0)
  }
)

(define-read-only (get-available-capacity)
  (if (>= (var-get total-capacity) (var-get total-used-capacity))
    (- (var-get total-capacity) (var-get total-used-capacity))
    u0
  )
)

(define-read-only (is-provider-active (provider principal))
  (match (map-get? providers provider)
    provider-data (get is-active provider-data)
    false
  )
)

(define-read-only (get-capacity-history (provider principal) (block-height-val uint))
  (map-get? capacity-history { provider: provider, block-height: block-height-val })
)

(define-read-only (get-payment-history (provider principal) (payment-block uint))
  (map-get? payment-history { provider: provider, payment-block: payment-block })
)
