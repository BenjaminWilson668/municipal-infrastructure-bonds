;; Infrastructure Progress Tracker Contract
;; Tracks construction milestones and manages automated payments to bondholders

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-milestone-incomplete (err u205))
(define-constant err-budget-exceeded (err u206))
(define-constant err-invalid-input (err u207))
(define-constant err-payment-failed (err u208))

;; Data Variables
(define-data-var project-nonce uint u0)
(define-data-var total-projects uint u0)
(define-data-var total-disbursed uint u0)

;; Data Maps
(define-map projects
  { project-id: uint }
  {
    bond-id: uint,
    project-manager: principal,
    project-name: (string-ascii 100),
    total-budget: uint,
    spent-amount: uint,
    total-milestones: uint,
    completed-milestones: uint,
    is-active: bool,
    created-at: uint,
    completion-percentage: uint
  }
)

(define-map milestones
  { project-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    budget-allocation: uint,
    target-block: uint,
    completion-block: uint,
    is-completed: bool,
    quality-score: uint,
    contractor: principal,
    payment-released: bool
  }
)

(define-map contractor-payments
  { project-id: uint, contractor: principal }
  {
    total-allocated: uint,
    total-paid: uint,
    pending-amount: uint,
    payment-count: uint
  }
)

(define-map quality-checkpoints
  { project-id: uint, milestone-id: uint }
  {
    inspector: principal,
    inspection-date: uint,
    passed: bool,
    notes: (string-ascii 300),
    photo-hash: (string-ascii 64)
  }
)

(define-map bondholder-payments
  { project-id: uint, bondholder: principal }
  {
    total-interest-paid: uint,
    last-payment-block: uint,
    payment-count: uint
  }
)

(define-map project-metrics
  { project-id: uint }
  {
    on-time-milestones: uint,
    delayed-milestones: uint,
    budget-variance: int,
    community-feedback-score: uint,
    transparency-rating: uint
  }
)

;; Read-only functions
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? milestones { project-id: project-id, milestone-id: milestone-id })
)

(define-read-only (get-contractor-payments (project-id uint) (contractor principal))
  (map-get? contractor-payments { project-id: project-id, contractor: contractor })
)

(define-read-only (get-quality-checkpoint (project-id uint) (milestone-id uint))
  (map-get? quality-checkpoints { project-id: project-id, milestone-id: milestone-id })
)

(define-read-only (get-bondholder-payments (project-id uint) (bondholder principal))
  (map-get? bondholder-payments { project-id: project-id, bondholder: bondholder })
)

(define-read-only (get-project-metrics (project-id uint))
  (map-get? project-metrics { project-id: project-id })
)

(define-read-only (get-total-projects)
  (var-get total-projects)
)

(define-read-only (get-total-disbursed)
  (var-get total-disbursed)
)

(define-read-only (calculate-project-health (project-id uint))
  (match (get-project project-id)
    project-data
    (let
      (
        (completion (get completion-percentage project-data))
        (budget-used (/ (* (get spent-amount project-data) u100) (get total-budget project-data)))
        (milestone-ratio (if (> (get total-milestones project-data) u0)
          (/ (* (get completed-milestones project-data) u100) (get total-milestones project-data))
          u0
        ))
      )
      (ok { 
        completion: completion,
        budget-utilization: budget-used,
        milestone-progress: milestone-ratio
      })
    )
    err-not-found
  )
)

;; Public functions
(define-public (create-project
  (bond-id uint)
  (project-name (string-ascii 100))
  (total-budget uint)
  (total-milestones uint)
  )
  (let
    (
      (new-project-id (+ (var-get project-nonce) u1))
    )
    (asserts! (> total-budget u0) err-invalid-input)
    (asserts! (> total-milestones u0) err-invalid-input)
    
    (map-set projects
      { project-id: new-project-id }
      {
        bond-id: bond-id,
        project-manager: tx-sender,
        project-name: project-name,
        total-budget: total-budget,
        spent-amount: u0,
        total-milestones: total-milestones,
        completed-milestones: u0,
        is-active: true,
        created-at: stacks-block-height,
        completion-percentage: u0
      }
    )
    
    (map-set project-metrics
      { project-id: new-project-id }
      {
        on-time-milestones: u0,
        delayed-milestones: u0,
        budget-variance: 0,
        community-feedback-score: u0,
        transparency-rating: u100
      }
    )
    
    (var-set project-nonce new-project-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    (ok new-project-id)
  )
)

(define-public (add-milestone
  (project-id uint)
  (milestone-id uint)
  (description (string-ascii 200))
  (budget-allocation uint)
  (target-block uint)
  (contractor principal)
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    (asserts! (is-none (get-milestone project-id milestone-id)) err-already-exists)
    (asserts! (> budget-allocation u0) err-invalid-input)
    
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      {
        description: description,
        budget-allocation: budget-allocation,
        target-block: target-block,
        completion-block: u0,
        is-completed: false,
        quality-score: u0,
        contractor: contractor,
        payment-released: false
      }
    )
    
    ;; Update contractor allocation
    (let
      (
        (current-contractor-data (default-to
          { total-allocated: u0, total-paid: u0, pending-amount: u0, payment-count: u0 }
          (get-contractor-payments project-id contractor)
        ))
      )
      (map-set contractor-payments
        { project-id: project-id, contractor: contractor }
        (merge current-contractor-data {
          total-allocated: (+ (get total-allocated current-contractor-data) budget-allocation),
          pending-amount: (+ (get pending-amount current-contractor-data) budget-allocation)
        })
      )
    )
    (ok true)
  )
)

(define-public (complete-milestone
  (project-id uint)
  (milestone-id uint)
  (quality-score uint)
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (milestone-data (unwrap! (get-milestone project-id milestone-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    (asserts! (not (get is-completed milestone-data)) err-already-exists)
    (asserts! (<= quality-score u100) err-invalid-input)
    
    ;; Update milestone
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data {
        is-completed: true,
        completion-block: stacks-block-height,
        quality-score: quality-score
      })
    )
    
    ;; Update project completion
    (let
      (
        (new-completed (+ (get completed-milestones project-data) u1))
        (new-percentage (/ (* new-completed u100) (get total-milestones project-data)))
        (is-on-time (<= stacks-block-height (get target-block milestone-data)))
        (metrics (unwrap! (get-project-metrics project-id) err-not-found))
      )
      (map-set projects
        { project-id: project-id }
        (merge project-data {
          completed-milestones: new-completed,
          completion-percentage: new-percentage
        })
      )
      
      ;; Update metrics
      (map-set project-metrics
        { project-id: project-id }
        (merge metrics {
          on-time-milestones: (if is-on-time (+ (get on-time-milestones metrics) u1) (get on-time-milestones metrics)),
          delayed-milestones: (if is-on-time (get delayed-milestones metrics) (+ (get delayed-milestones metrics) u1))
        })
      )
    )
    (ok true)
  )
)

(define-public (record-quality-checkpoint
  (project-id uint)
  (milestone-id uint)
  (passed bool)
  (notes (string-ascii 300))
  (photo-hash (string-ascii 64))
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    
    (map-set quality-checkpoints
      { project-id: project-id, milestone-id: milestone-id }
      {
        inspector: tx-sender,
        inspection-date: stacks-block-height,
        passed: passed,
        notes: notes,
        photo-hash: photo-hash
      }
    )
    (ok true)
  )
)

(define-public (authorize-contractor-payment
  (project-id uint)
  (milestone-id uint)
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (milestone-data (unwrap! (get-milestone project-id milestone-id) err-not-found))
      (contractor (get contractor milestone-data))
      (payment-amount (get budget-allocation milestone-data))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    (asserts! (get is-completed milestone-data) err-milestone-incomplete)
    (asserts! (not (get payment-released milestone-data)) err-already-exists)
    (asserts! (<= (+ (get spent-amount project-data) payment-amount) (get total-budget project-data)) err-budget-exceeded)
    
    ;; Update milestone payment status
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data { payment-released: true })
    )
    
    ;; Update project spent amount
    (map-set projects
      { project-id: project-id }
      (merge project-data {
        spent-amount: (+ (get spent-amount project-data) payment-amount)
      })
    )
    
    ;; Update contractor payments
    (let
      (
        (contractor-data (unwrap! (get-contractor-payments project-id contractor) err-not-found))
      )
      (map-set contractor-payments
        { project-id: project-id, contractor: contractor }
        (merge contractor-data {
          total-paid: (+ (get total-paid contractor-data) payment-amount),
          pending-amount: (- (get pending-amount contractor-data) payment-amount),
          payment-count: (+ (get payment-count contractor-data) u1)
        })
      )
    )
    
    (var-set total-disbursed (+ (var-get total-disbursed) payment-amount))
    (ok payment-amount)
  )
)

(define-public (record-bondholder-payment
  (project-id uint)
  (bondholder principal)
  (amount uint)
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (current-payments (default-to
        { total-interest-paid: u0, last-payment-block: u0, payment-count: u0 }
        (get-bondholder-payments project-id bondholder)
      ))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    
    (map-set bondholder-payments
      { project-id: project-id, bondholder: bondholder }
      {
        total-interest-paid: (+ (get total-interest-paid current-payments) amount),
        last-payment-block: stacks-block-height,
        payment-count: (+ (get payment-count current-payments) u1)
      }
    )
    (ok true)
  )
)

(define-public (update-community-feedback
  (project-id uint)
  (feedback-score uint)
  )
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (metrics (unwrap! (get-project-metrics project-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get project-manager project-data)) err-unauthorized)
    (asserts! (<= feedback-score u100) err-invalid-input)
    
    (map-set project-metrics
      { project-id: project-id }
      (merge metrics { community-feedback-score: feedback-score })
    )
    (ok true)
  )
)

;; title: infrastructure-progress-tracker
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

