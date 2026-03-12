;; Tokenized Renewable Energy Investment Platform
;; Enables micro-investors to fund solar, wind, and biogas projects transparently

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-project-not-found (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-project-not-active (err u103))
(define-constant err-funding-goal-reached (err u104))
(define-constant err-deadline-passed (err u105))
(define-constant err-funding-incomplete (err u106))
(define-constant err-already-refunded (err u107))
(define-constant err-no-dividends (err u108))
(define-constant err-invalid-project-type (err u109))
(define-constant err-minimum-not-met (err u110))
(define-constant err-investment-cap-exceeded (err u111))
(define-constant err-unauthorized (err u112))

;; Project types
(define-constant project-type-solar u1)
(define-constant project-type-wind u2)
(define-constant project-type-biogas u3)

;; Project status
(define-constant status-funding u1)
(define-constant status-active u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var platform-fee-percentage uint u250) ;; 2.5% in basis points

;; Data Maps

;; Project details storage
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    project-type: uint,
    name: (string-ascii 100),
    location: (string-ascii 100),
    funding-goal: uint,
    funding-raised: uint,
    minimum-investment: uint,
    maximum-investment-per-user: uint,
    deadline: uint,
    status: uint,
    total-tokens: uint,
    energy-produced: uint,
    total-revenue: uint,
    revenue-distributed: uint,
    created-at: uint
  }
)

;; Individual investment positions
(define-map investments
  { project-id: uint, investor: principal }
  {
    amount-invested: uint,
    tokens-owned: uint,
    dividends-withdrawn: uint,
    refund-claimed: bool
  }
)

;; Project revenue pool for dividend distribution
(define-map revenue-pool
  { project-id: uint }
  {
    available-revenue: uint,
    last-distribution: uint
  }
)

;; Investor portfolio tracking
(define-map investor-stats
  { investor: principal }
  {
    total-invested: uint,
    active-projects: uint,
    total-dividends: uint
  }
)

;; Project metrics aggregation
(define-map project-metrics
  { project-id: uint }
  {
    total-investors: uint,
    average-investment: uint,
    funding-percentage: uint
  }
)

;; Private Functions

;; Calculate tokens based on investment amount
(define-private (calculate-tokens (amount uint) (funding-goal uint))
  (/ (* amount u1000000) funding-goal)
)

;; Calculate funding percentage
(define-private (calculate-funding-percentage (raised uint) (goal uint))
  (if (is-eq goal u0)
    u0
    (/ (* raised u100) goal)
  )
)

;; Validate project type
(define-private (is-valid-project-type (project-type uint))
  (or 
    (is-eq project-type project-type-solar)
    (or 
      (is-eq project-type project-type-wind)
      (is-eq project-type project-type-biogas)
    )
  )
)

;; Check if deadline has passed
(define-private (is-deadline-passed (deadline uint))
  (> burn-block-height deadline)
)

;; Calculate dividend share for investor
(define-private (calculate-investor-dividend (tokens-owned uint) (total-tokens uint) (available-revenue uint))
  (if (is-eq total-tokens u0)
    u0
    (/ (* tokens-owned available-revenue) total-tokens)
  )
)

;; Public Functions

;; Initialize a new renewable energy project
(define-public (initialize-project 
  (project-type uint)
  (name (string-ascii 100))
  (location (string-ascii 100))
  (funding-goal uint)
  (minimum-investment uint)
  (maximum-investment-per-user uint)
  (duration-blocks uint))
  
  (let
    (
      (project-id (+ (var-get project-counter) u1))
      (deadline (+ burn-block-height duration-blocks))
    )
    
    ;; Validations
    (asserts! (is-valid-project-type project-type) err-invalid-project-type)
    (asserts! (> funding-goal u0) err-invalid-amount)
    (asserts! (> minimum-investment u0) err-invalid-amount)
    (asserts! (> maximum-investment-per-user minimum-investment) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    
    ;; Store project details
    (map-set projects
      { project-id: project-id }
      {
        owner: tx-sender,
        project-type: project-type,
        name: name,
        location: location,
        funding-goal: funding-goal,
        funding-raised: u0,
        minimum-investment: minimum-investment,
        maximum-investment-per-user: maximum-investment-per-user,
        deadline: deadline,
        status: status-funding,
        total-tokens: u1000000,
        energy-produced: u0,
        total-revenue: u0,
        revenue-distributed: u0,
        created-at: burn-block-height
      }
    )
    
    ;; Initialize revenue pool
    (map-set revenue-pool
      { project-id: project-id }
      { available-revenue: u0, last-distribution: burn-block-height }
    )
    
    ;; Initialize metrics
    (map-set project-metrics
      { project-id: project-id }
      { total-investors: u0, average-investment: u0, funding-percentage: u0 }
    )
    
    ;; Update counter
    (var-set project-counter project-id)
    
    (ok project-id)
  )
)

;; Invest in a renewable energy project
(define-public (invest-in-project (project-id uint) (amount uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (existing-investment (default-to 
        { amount-invested: u0, tokens-owned: u0, dividends-withdrawn: u0, refund-claimed: false }
        (map-get? investments { project-id: project-id, investor: tx-sender })
      ))
      (new-total-investment (+ (get amount-invested existing-investment) amount))
      (tokens-to-issue (calculate-tokens amount (get funding-goal project)))
      (new-funding-raised (+ (get funding-raised project) amount))
      (metrics (unwrap! (map-get? project-metrics { project-id: project-id }) err-project-not-found))
      (investor-data (default-to
        { total-invested: u0, active-projects: u0, total-dividends: u0 }
        (map-get? investor-stats { investor: tx-sender })
      ))
    )
    
    ;; Validations
    (asserts! (is-eq (get status project) status-funding) err-project-not-active)
    (asserts! (not (is-deadline-passed (get deadline project))) err-deadline-passed)
    (asserts! (>= amount (get minimum-investment project)) err-minimum-not-met)
    (asserts! (<= new-total-investment (get maximum-investment-per-user project)) err-investment-cap-exceeded)
    (asserts! (<= new-funding-raised (get funding-goal project)) err-funding-goal-reached)
    
    ;; Transfer STX from investor
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update investment record
    (map-set investments
      { project-id: project-id, investor: tx-sender }
      {
        amount-invested: new-total-investment,
        tokens-owned: (+ (get tokens-owned existing-investment) tokens-to-issue),
        dividends-withdrawn: (get dividends-withdrawn existing-investment),
        refund-claimed: false
      }
    )
    
    ;; Update project funding
    (map-set projects
      { project-id: project-id }
      (merge project { funding-raised: new-funding-raised })
    )
    
    ;; Update metrics
    (map-set project-metrics
      { project-id: project-id }
      {
        total-investors: (if (is-eq (get amount-invested existing-investment) u0)
          (+ (get total-investors metrics) u1)
          (get total-investors metrics)
        ),
        average-investment: (if (> (get total-investors metrics) u0)
          (/ new-funding-raised (get total-investors metrics))
          amount
        ),
        funding-percentage: (calculate-funding-percentage new-funding-raised (get funding-goal project))
      }
    )
    
    ;; Update investor stats
    (map-set investor-stats
      { investor: tx-sender }
      {
        total-invested: (+ (get total-invested investor-data) amount),
        active-projects: (if (is-eq (get amount-invested existing-investment) u0)
          (+ (get active-projects investor-data) u1)
          (get active-projects investor-data)
        ),
        total-dividends: (get total-dividends investor-data)
      }
    )
    
    (ok tokens-to-issue)
  )
)

;; Update project status (owner only)
(define-public (update-project-status (project-id uint) (new-status uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
    )
    
    ;; Only project owner can update status
    (asserts! (is-eq tx-sender (get owner project)) err-unauthorized)
    
    ;; Update status
    (map-set projects
      { project-id: project-id }
      (merge project { status: new-status })
    )
    
    (ok true)
  )
)

;; Deposit revenue from energy production
(define-public (deposit-revenue (project-id uint) (amount uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (pool (unwrap! (map-get? revenue-pool { project-id: project-id }) err-project-not-found))
      (platform-fee (/ (* amount (var-get platform-fee-percentage)) u10000))
      (revenue-after-fee (- amount platform-fee))
    )
    
    ;; Only project owner can deposit revenue
    (asserts! (is-eq tx-sender (get owner project)) err-unauthorized)
    (asserts! (is-eq (get status project) status-active) err-project-not-active)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Transfer revenue
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update revenue pool
    (map-set revenue-pool
      { project-id: project-id }
      {
        available-revenue: (+ (get available-revenue pool) revenue-after-fee),
        last-distribution: (get last-distribution pool)
      }
    )
    
    ;; Update project totals
    (map-set projects
      { project-id: project-id }
      (merge project { 
        total-revenue: (+ (get total-revenue project) revenue-after-fee)
      })
    )
    
    (ok revenue-after-fee)
  )
)

;; Withdraw dividends from revenue share
(define-public (withdraw-dividends (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (investment (unwrap! (map-get? investments { project-id: project-id, investor: tx-sender }) err-project-not-found))
      (pool (unwrap! (map-get? revenue-pool { project-id: project-id }) err-project-not-found))
      (dividend-share (calculate-investor-dividend 
        (get tokens-owned investment)
        (get total-tokens project)
        (get available-revenue pool)
      ))
      (investor-data (unwrap! (map-get? investor-stats { investor: tx-sender }) err-project-not-found))
    )
    
    ;; Validations
    (asserts! (> dividend-share u0) err-no-dividends)
    
    ;; Transfer dividends
    (try! (as-contract (stx-transfer? dividend-share tx-sender tx-sender)))
    
    ;; Update investment record
    (map-set investments
      { project-id: project-id, investor: tx-sender }
      (merge investment {
        dividends-withdrawn: (+ (get dividends-withdrawn investment) dividend-share)
      })
    )
    
    ;; Update revenue pool
    (map-set revenue-pool
      { project-id: project-id }
      {
        available-revenue: (- (get available-revenue pool) dividend-share),
        last-distribution: burn-block-height
      }
    )
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        revenue-distributed: (+ (get revenue-distributed project) dividend-share)
      })
    )
    
    ;; Update investor stats
    (map-set investor-stats
      { investor: tx-sender }
      (merge investor-data {
        total-dividends: (+ (get total-dividends investor-data) dividend-share)
      })
    )
    
    (ok dividend-share)
  )
)

;; Claim refund if project funding failed
(define-public (claim-refund (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (investment (unwrap! (map-get? investments { project-id: project-id, investor: tx-sender }) err-project-not-found))
      (refund-amount (get amount-invested investment))
    )
    
    ;; Validations
    (asserts! (is-deadline-passed (get deadline project)) err-deadline-passed)
    (asserts! (< (get funding-raised project) (get funding-goal project)) err-funding-incomplete)
    (asserts! (not (get refund-claimed investment)) err-already-refunded)
    (asserts! (> refund-amount u0) err-invalid-amount)
    
    ;; Transfer refund
    (try! (as-contract (stx-transfer? refund-amount tx-sender tx-sender)))
    
    ;; Mark as refunded
    (map-set investments
      { project-id: project-id, investor: tx-sender }
      (merge investment { refund-claimed: true })
    )
    
    (ok refund-amount)
  )
)

;; Read-only Functions

;; Get complete project details
(define-read-only (get-project-details (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get investor position in specific project
(define-read-only (get-investor-position (project-id uint) (investor principal))
  (map-get? investments { project-id: project-id, investor: investor })
)

;; Get project metrics and statistics
(define-read-only (get-project-metrics (project-id uint))
  (map-get? project-metrics { project-id: project-id })
)

;; Get investor overall statistics
(define-read-only (get-investor-stats (investor principal))
  (map-get? investor-stats { investor: investor })
)

;; Get revenue pool status
(define-read-only (get-revenue-pool (project-id uint))
  (map-get? revenue-pool { project-id: project-id })
)

;; Calculate potential dividend for investor
(define-read-only (calculate-dividend-share (project-id uint) (investor principal))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) (err u0)))
      (investment (unwrap! (map-get? investments { project-id: project-id, investor: investor }) (err u0)))
      (pool (unwrap! (map-get? revenue-pool { project-id: project-id }) (err u0)))
    )
    (ok (calculate-investor-dividend
      (get tokens-owned investment)
      (get total-tokens project)
      (get available-revenue pool)
    ))
  )
)

;; Get total projects count
(define-read-only (get-project-count)
  (ok (var-get project-counter))
)

;; Get platform fee percentage
(define-read-only (get-platform-fee)
  (ok (var-get platform-fee-percentage))
)

;; Check if project funding is successful
(define-read-only (is-funding-successful (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) (err u0)))
    )
    (ok (>= (get funding-raised project) (get funding-goal project)))
  )
)

