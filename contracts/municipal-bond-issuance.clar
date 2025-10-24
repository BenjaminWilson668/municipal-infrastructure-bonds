;; Municipal Bond Issuance Contract
;; Creates and manages municipal bond offerings with transparent terms and investor management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-bond-closed (err u104))
(define-constant err-bond-not-active (err u105))
(define-constant err-minimum-not-met (err u106))
(define-constant err-invalid-input (err u107))
(define-constant err-unauthorized (err u108))

;; Data Variables
(define-data-var bond-nonce uint u0)
(define-data-var total-bonds-issued uint u0)
(define-data-var total-capital-raised uint u0)

;; Data Maps
(define-map bonds
  { bond-id: uint }
  {
    issuer: principal,
    project-name: (string-ascii 100),
    description: (string-ascii 500),
    target-amount: uint,
    raised-amount: uint,
    interest-rate: uint,
    maturity-blocks: uint,
    minimum-investment: uint,
    bond-rating: (string-ascii 10),
    is-active: bool,
    created-at: uint,
    total-investors: uint
  }
)

(define-map bond-investors
  { bond-id: uint, investor: principal }
  {
    invested-amount: uint,
    investment-block: uint,
    claimed-returns: uint
  }
)

(define-map investor-bonds
  { investor: principal, bond-id: uint }
  { invested: bool }
)

(define-map bond-financial-projections
  { bond-id: uint }
  {
    revenue-source: (string-ascii 100),
    projected-annual-revenue: uint,
    repayment-schedule-blocks: uint,
    environmental-impact-score: uint,
    community-benefit-score: uint
  }
)

(define-map bond-compliance
  { bond-id: uint }
  {
    kyc-required: bool,
    accredited-only: bool,
    regulatory-approval: bool,
    risk-disclosure: (string-ascii 200)
  }
)

;; Read-only functions
(define-read-only (get-bond (bond-id uint))
  (map-get? bonds { bond-id: bond-id })
)

(define-read-only (get-investor-position (bond-id uint) (investor principal))
  (map-get? bond-investors { bond-id: bond-id, investor: investor })
)

(define-read-only (get-bond-projections (bond-id uint))
  (map-get? bond-financial-projections { bond-id: bond-id })
)

(define-read-only (get-bond-compliance (bond-id uint))
  (map-get? bond-compliance { bond-id: bond-id })
)

(define-read-only (has-invested (investor principal) (bond-id uint))
  (default-to false (get invested (map-get? investor-bonds { investor: investor, bond-id: bond-id })))
)

(define-read-only (get-total-bonds)
  (var-get total-bonds-issued)
)

(define-read-only (get-total-capital-raised)
  (var-get total-capital-raised)
)

(define-read-only (calculate-estimated-returns (bond-id uint) (investment-amount uint))
  (match (get-bond bond-id)
    bond-data
    (let
      (
        (interest-rate (get interest-rate bond-data))
        (maturity-blocks (get maturity-blocks bond-data))
        (annual-return (/ (* investment-amount interest-rate) u10000))
      )
      (ok annual-return)
    )
    err-not-found
  )
)

;; Public functions
(define-public (create-bond
  (project-name (string-ascii 100))
  (description (string-ascii 500))
  (target-amount uint)
  (interest-rate uint)
  (maturity-blocks uint)
  (minimum-investment uint)
  (bond-rating (string-ascii 10))
  )
  (let
    (
      (new-bond-id (+ (var-get bond-nonce) u1))
    )
    (asserts! (> target-amount u0) err-invalid-input)
    (asserts! (> interest-rate u0) err-invalid-input)
    (asserts! (> maturity-blocks u0) err-invalid-input)
    (asserts! (> minimum-investment u0) err-invalid-input)
    
    (map-set bonds
      { bond-id: new-bond-id }
      {
        issuer: tx-sender,
        project-name: project-name,
        description: description,
        target-amount: target-amount,
        raised-amount: u0,
        interest-rate: interest-rate,
        maturity-blocks: maturity-blocks,
        minimum-investment: minimum-investment,
        bond-rating: bond-rating,
        is-active: true,
        created-at: stacks-block-height,
        total-investors: u0
      }
    )
    
    (var-set bond-nonce new-bond-id)
    (var-set total-bonds-issued (+ (var-get total-bonds-issued) u1))
    (ok new-bond-id)
  )
)

(define-public (set-bond-projections
  (bond-id uint)
  (revenue-source (string-ascii 100))
  (projected-annual-revenue uint)
  (repayment-schedule-blocks uint)
  (environmental-impact-score uint)
  (community-benefit-score uint)
  )
  (let
    (
      (bond-data (unwrap! (get-bond bond-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get issuer bond-data)) err-unauthorized)
    
    (map-set bond-financial-projections
      { bond-id: bond-id }
      {
        revenue-source: revenue-source,
        projected-annual-revenue: projected-annual-revenue,
        repayment-schedule-blocks: repayment-schedule-blocks,
        environmental-impact-score: environmental-impact-score,
        community-benefit-score: community-benefit-score
      }
    )
    (ok true)
  )
)

(define-public (set-bond-compliance
  (bond-id uint)
  (kyc-required bool)
  (accredited-only bool)
  (regulatory-approval bool)
  (risk-disclosure (string-ascii 200))
  )
  (let
    (
      (bond-data (unwrap! (get-bond bond-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get issuer bond-data)) err-unauthorized)
    
    (map-set bond-compliance
      { bond-id: bond-id }
      {
        kyc-required: kyc-required,
        accredited-only: accredited-only,
        regulatory-approval: regulatory-approval,
        risk-disclosure: risk-disclosure
      }
    )
    (ok true)
  )
)

(define-public (invest-in-bond (bond-id uint) (amount uint))
  (let
    (
      (bond-data (unwrap! (get-bond bond-id) err-not-found))
      (current-investment (default-to 
        { invested-amount: u0, investment-block: u0, claimed-returns: u0 }
        (get-investor-position bond-id tx-sender)
      ))
      (new-raised (+ (get raised-amount bond-data) amount))
      (is-new-investor (not (has-invested tx-sender bond-id)))
    )
    (asserts! (get is-active bond-data) err-bond-not-active)
    (asserts! (>= amount (get minimum-investment bond-data)) err-minimum-not-met)
    (asserts! (<= new-raised (get target-amount bond-data)) err-invalid-input)
    
    ;; Update bond data
    (map-set bonds
      { bond-id: bond-id }
      (merge bond-data {
        raised-amount: new-raised,
        total-investors: (if is-new-investor (+ (get total-investors bond-data) u1) (get total-investors bond-data))
      })
    )
    
    ;; Update investor position
    (map-set bond-investors
      { bond-id: bond-id, investor: tx-sender }
      {
        invested-amount: (+ (get invested-amount current-investment) amount),
        investment-block: stacks-block-height,
        claimed-returns: (get claimed-returns current-investment)
      }
    )
    
    ;; Mark investor participation
    (map-set investor-bonds
      { investor: tx-sender, bond-id: bond-id }
      { invested: true }
    )
    
    (var-set total-capital-raised (+ (var-get total-capital-raised) amount))
    (ok true)
  )
)

(define-public (close-bond (bond-id uint))
  (let
    (
      (bond-data (unwrap! (get-bond bond-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get issuer bond-data)) err-unauthorized)
    (asserts! (get is-active bond-data) err-bond-closed)
    
    (map-set bonds
      { bond-id: bond-id }
      (merge bond-data { is-active: false })
    )
    (ok true)
  )
)

(define-public (record-return-claim (bond-id uint) (amount uint))
  (let
    (
      (investor-data (unwrap! (get-investor-position bond-id tx-sender) err-not-found))
    )
    (map-set bond-investors
      { bond-id: bond-id, investor: tx-sender }
      (merge investor-data {
        claimed-returns: (+ (get claimed-returns investor-data) amount)
      })
    )
    (ok true)
  )
)

;; title: municipal-bond-issuance
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

