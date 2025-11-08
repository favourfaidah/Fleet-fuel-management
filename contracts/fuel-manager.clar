;; Fleet Fuel Management Smart Contract
;; Tracks fuel consumption, manages fuel cards, optimizes routes, detects fraud, and generates cost reports

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-card-inactive (err u105))
(define-constant err-invalid-transaction (err u106))
(define-constant err-route-not-completed (err u107))
(define-constant err-already-flagged (err u108))

;; Data Variables
(define-data-var vehicle-count uint u0)
(define-data-var card-count uint u0)
(define-data-var transaction-count uint u0)
(define-data-var route-count uint u0)
(define-data-var report-count uint u0)
(define-data-var total-fleet-consumption uint u0)
(define-data-var total-fleet-cost uint u0)

;; Data Maps

;; Vehicle registry
(define-map vehicles
  { vehicle-id: uint }
  {
    owner: principal,
    vehicle-number: (string-ascii 50),
    fuel-type: (string-ascii 20),
    tank-capacity: uint,
    current-mileage: uint,
    total-fuel-consumed: uint,
    registration-block: uint,
    active: bool
  }
)

;; Fuel card registry
(define-map fuel-cards
  { card-id: uint }
  {
    card-number: (string-ascii 50),
    assigned-vehicle: uint,
    issued-by: principal,
    issue-date: uint,
    active: bool,
    total-transactions: uint,
    total-spent: uint
  }
)

;; Fuel transactions
(define-map transactions
  { transaction-id: uint }
  {
    card-id: uint,
    vehicle-id: uint,
    fuel-amount: uint,
    cost: uint,
    location: (string-ascii 100),
    transaction-block: uint,
    mileage-at-transaction: uint,
    flagged: bool,
    recorded-by: principal
  }
)

;; Routes
(define-map routes
  { route-id: uint }
  {
    vehicle-id: uint,
    route-name: (string-ascii 100),
    start-location: (string-ascii 100),
    end-location: (string-ascii 100),
    distance: uint,
    planned-fuel: uint,
    actual-fuel: uint,
    start-mileage: uint,
    end-mileage: uint,
    start-block: uint,
    end-block: (optional uint),
    completed: bool,
    created-by: principal
  }
)

;; Cost reports
(define-map cost-reports
  { report-id: uint }
  {
    report-type: (string-ascii 50),
    start-block: uint,
    end-block: uint,
    total-fuel: uint,
    total-cost: uint,
    vehicles-included: uint,
    generated-by: principal,
    generation-block: uint
  }
)

;; Fraud alerts
(define-map fraud-alerts
  { transaction-id: uint }
  {
    reason: (string-ascii 200),
    flagged-by: principal,
    flagged-block: uint,
    severity: uint
  }
)

;; Vehicle number to ID mapping
(define-map vehicle-lookup
  { vehicle-number: (string-ascii 50) }
  { vehicle-id: uint }
)

;; Card number to ID mapping
(define-map card-lookup
  { card-number: (string-ascii 50) }
  { card-id: uint }
)

;; Public Functions

;; Register a new vehicle
(define-public (register-vehicle (vehicle-number (string-ascii 50)) (fuel-type (string-ascii 20)) (tank-capacity uint))
  (let
    (
      (new-vehicle-id (+ (var-get vehicle-count) u1))
    )
    (asserts! (is-none (map-get? vehicle-lookup { vehicle-number: vehicle-number })) err-already-exists)
    (asserts! (> tank-capacity u0) err-invalid-data)
    (map-set vehicles
      { vehicle-id: new-vehicle-id }
      {
        owner: tx-sender,
        vehicle-number: vehicle-number,
        fuel-type: fuel-type,
        tank-capacity: tank-capacity,
        current-mileage: u0,
        total-fuel-consumed: u0,
        registration-block: block-height,
        active: true
      }
    )
    (map-set vehicle-lookup { vehicle-number: vehicle-number } { vehicle-id: new-vehicle-id })
    (var-set vehicle-count new-vehicle-id)
    (ok new-vehicle-id)
  )
)

;; Issue a fuel card and assign to vehicle
(define-public (issue-fuel-card (card-number (string-ascii 50)) (vehicle-id uint))
  (let
    (
      (new-card-id (+ (var-get card-count) u1))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? card-lookup { card-number: card-number })) err-already-exists)
    (map-set fuel-cards
      { card-id: new-card-id }
      {
        card-number: card-number,
        assigned-vehicle: vehicle-id,
        issued-by: tx-sender,
        issue-date: block-height,
        active: true,
        total-transactions: u0,
        total-spent: u0
      }
    )
    (map-set card-lookup { card-number: card-number } { card-id: new-card-id })
    (var-set card-count new-card-id)
    (ok new-card-id)
  )
)

;; Record a fuel transaction
(define-public (record-transaction (card-id uint) (fuel-amount uint) (cost uint) (location (string-ascii 100)) (mileage uint))
  (let
    (
      (card (unwrap! (map-get? fuel-cards { card-id: card-id }) err-not-found))
      (vehicle-id (get assigned-vehicle card))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (new-transaction-id (+ (var-get transaction-count) u1))
    )
    (asserts! (get active card) err-card-inactive)
    (asserts! (get active vehicle) err-invalid-data)
    (asserts! (> fuel-amount u0) err-invalid-data)
    (asserts! (> cost u0) err-invalid-data)
    (asserts! (>= mileage (get current-mileage vehicle)) err-invalid-data)
    
    ;; Record transaction
    (map-set transactions
      { transaction-id: new-transaction-id }
      {
        card-id: card-id,
        vehicle-id: vehicle-id,
        fuel-amount: fuel-amount,
        cost: cost,
        location: location,
        transaction-block: block-height,
        mileage-at-transaction: mileage,
        flagged: false,
        recorded-by: tx-sender
      }
    )
    
    ;; Update vehicle data
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle {
        current-mileage: mileage,
        total-fuel-consumed: (+ (get total-fuel-consumed vehicle) fuel-amount)
      })
    )
    
    ;; Update card data
    (map-set fuel-cards
      { card-id: card-id }
      (merge card {
        total-transactions: (+ (get total-transactions card) u1),
        total-spent: (+ (get total-spent card) cost)
      })
    )
    
    ;; Update fleet totals
    (var-set total-fleet-consumption (+ (var-get total-fleet-consumption) fuel-amount))
    (var-set total-fleet-cost (+ (var-get total-fleet-cost) cost))
    (var-set transaction-count new-transaction-id)
    (ok new-transaction-id)
  )
)

;; Update vehicle mileage
(define-public (update-vehicle-mileage (vehicle-id uint) (new-mileage uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (asserts! (>= new-mileage (get current-mileage vehicle)) err-invalid-data)
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { current-mileage: new-mileage })
    )
    (ok true)
  )
)

;; Create a route
(define-public (create-route (vehicle-id uint) (route-name (string-ascii 100)) (start-location (string-ascii 100)) 
                             (end-location (string-ascii 100)) (distance uint) (planned-fuel uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (new-route-id (+ (var-get route-count) u1))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (asserts! (> distance u0) err-invalid-data)
    (asserts! (> planned-fuel u0) err-invalid-data)
    (map-set routes
      { route-id: new-route-id }
      {
        vehicle-id: vehicle-id,
        route-name: route-name,
        start-location: start-location,
        end-location: end-location,
        distance: distance,
        planned-fuel: planned-fuel,
        actual-fuel: u0,
        start-mileage: (get current-mileage vehicle),
        end-mileage: u0,
        start-block: block-height,
        end-block: none,
        completed: false,
        created-by: tx-sender
      }
    )
    (var-set route-count new-route-id)
    (ok new-route-id)
  )
)

;; Complete a route
(define-public (complete-route (route-id uint) (actual-fuel uint) (end-mileage uint))
  (let
    (
      (route (unwrap! (map-get? routes { route-id: route-id }) err-not-found))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: (get vehicle-id route) }) err-not-found))
    )
    (asserts! (is-eq (get created-by route) tx-sender) err-unauthorized)
    (asserts! (is-eq (get completed route) false) err-invalid-data)
    (asserts! (> actual-fuel u0) err-invalid-data)
    (asserts! (> end-mileage (get start-mileage route)) err-invalid-data)
    (map-set routes
      { route-id: route-id }
      (merge route {
        actual-fuel: actual-fuel,
        end-mileage: end-mileage,
        end-block: (some block-height),
        completed: true
      })
    )
    (ok true)
  )
)

;; Flag suspicious transaction
(define-public (flag-suspicious-transaction (transaction-id uint) (reason (string-ascii 200)) (severity uint))
  (let
    (
      (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-not-found))
    )
    (asserts! (is-some (map-get? fraud-alerts { transaction-id: transaction-id })) err-already-flagged)
    (asserts! (<= severity u10) err-invalid-data)
    (map-set fraud-alerts
      { transaction-id: transaction-id }
      {
        reason: reason,
        flagged-by: tx-sender,
        flagged-block: block-height,
        severity: severity
      }
    )
    (map-set transactions
      { transaction-id: transaction-id }
      (merge transaction { flagged: true })
    )
    (ok true)
  )
)

;; Deactivate fuel card
(define-public (deactivate-fuel-card (card-id uint))
  (let
    (
      (card (unwrap! (map-get? fuel-cards { card-id: card-id }) err-not-found))
    )
    (asserts! (is-eq (get issued-by card) tx-sender) err-unauthorized)
    (map-set fuel-cards
      { card-id: card-id }
      (merge card { active: false })
    )
    (ok true)
  )
)

;; Generate cost report
(define-public (generate-cost-report (report-type (string-ascii 50)) (start-block uint) (end-block uint) 
                                      (total-fuel uint) (total-cost uint) (vehicles-included uint))
  (let
    (
      (new-report-id (+ (var-get report-count) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= start-block end-block) err-invalid-data)
    (map-set cost-reports
      { report-id: new-report-id }
      {
        report-type: report-type,
        start-block: start-block,
        end-block: end-block,
        total-fuel: total-fuel,
        total-cost: total-cost,
        vehicles-included: vehicles-included,
        generated-by: tx-sender,
        generation-block: block-height
      }
    )
    (var-set report-count new-report-id)
    (ok new-report-id)
  )
)

;; Deactivate vehicle
(define-public (deactivate-vehicle (vehicle-id uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (is-eq (get owner vehicle) tx-sender) err-unauthorized)
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get vehicle information
(define-read-only (get-vehicle-info (vehicle-id uint))
  (map-get? vehicles { vehicle-id: vehicle-id })
)

;; Get fuel card information
(define-read-only (get-fuel-card-info (card-id uint))
  (map-get? fuel-cards { card-id: card-id })
)

;; Get transaction details
(define-read-only (get-transaction-details (transaction-id uint))
  (map-get? transactions { transaction-id: transaction-id })
)

;; Get route information
(define-read-only (get-route-info (route-id uint))
  (map-get? routes { route-id: route-id })
)

;; Get cost report
(define-read-only (get-cost-report (report-id uint))
  (map-get? cost-reports { report-id: report-id })
)

;; Get fraud alert
(define-read-only (get-fraud-alert (transaction-id uint))
  (map-get? fraud-alerts { transaction-id: transaction-id })
)

;; Calculate vehicle fuel efficiency (returns fuel per 100 units of distance)
(define-read-only (calculate-vehicle-efficiency (vehicle-id uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (mileage (get current-mileage vehicle))
      (fuel (get total-fuel-consumed vehicle))
    )
    (if (> mileage u0)
      (ok (/ (* fuel u100) mileage))
      (ok u0)
    )
  )
)

;; Get total fleet consumption
(define-read-only (get-total-fleet-consumption)
  (ok (var-get total-fleet-consumption))
)

;; Get total fleet cost
(define-read-only (get-total-fleet-cost)
  (ok (var-get total-fleet-cost))
)

;; Get vehicle ID by number
(define-read-only (get-vehicle-id-by-number (vehicle-number (string-ascii 50)))
  (map-get? vehicle-lookup { vehicle-number: vehicle-number })
)

;; Get card ID by number
(define-read-only (get-card-id-by-number (card-number (string-ascii 50)))
  (map-get? card-lookup { card-number: card-number })
)

;; Get counts
(define-read-only (get-vehicle-count)
  (ok (var-get vehicle-count))
)

(define-read-only (get-card-count)
  (ok (var-get card-count))
)

(define-read-only (get-transaction-count)
  (ok (var-get transaction-count))
)

(define-read-only (get-route-count)
  (ok (var-get route-count))
)

(define-read-only (get-report-count)
  (ok (var-get report-count))
)


;; title: fuel-manager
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

