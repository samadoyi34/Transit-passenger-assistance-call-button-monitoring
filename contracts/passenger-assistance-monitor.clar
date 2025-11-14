;; Transit Passenger Assistance Call Button Monitoring Contract
;; Monitor assistance requests, track operator responses, coordinate help, document incidents, and ensure passenger safety

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-REQUEST-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-ACKNOWLEDGED (err u102))
(define-constant ERR-ALREADY-RESOLVED (err u103))
(define-constant ERR-INVALID-STATUS (err u104))
(define-constant ERR-OPERATOR-NOT-FOUND (err u105))
(define-constant ERR-INVALID-PRIORITY (err u106))
(define-constant ERR-ALREADY-REGISTERED (err u107))
(define-constant ERR-INVALID-VEHICLE (err u108))

;; Request Status Constants
(define-constant STATUS-PENDING u1)
(define-constant STATUS-ACKNOWLEDGED u2)
(define-constant STATUS-IN-PROGRESS u3)
(define-constant STATUS-RESOLVED u4)
(define-constant STATUS-CANCELLED u5)

;; Priority Levels
(define-constant PRIORITY-EMERGENCY u1)
(define-constant PRIORITY-URGENT u2)
(define-constant PRIORITY-NORMAL u3)

;; Data Variables
(define-data-var request-counter uint u0)
(define-data-var operator-counter uint u0)
(define-data-var vehicle-counter uint u0)

;; Data Maps

;; Assistance Requests
(define-map assistance-requests
  { request-id: uint }
  {
    vehicle-id: uint,
    location: (string-ascii 100),
    priority: uint,
    status: uint,
    initiated-at: uint,
    acknowledged-at: (optional uint),
    resolved-at: (optional uint),
    assigned-operator: (optional principal),
    description: (string-ascii 200),
    resolution-notes: (optional (string-ascii 300))
  }
)

;; Operators
(define-map operators
  { operator-id: principal }
  {
    name: (string-ascii 50),
    active: bool,
    total-requests: uint,
    resolved-requests: uint,
    average-response-time: uint,
    registered-at: uint
  }
)

;; Vehicles
(define-map vehicles
  { vehicle-id: uint }
  {
    vehicle-number: (string-ascii 20),
    route: (string-ascii 50),
    active: bool,
    total-requests: uint,
    registered-at: uint
  }
)

;; Operator Assignments
(define-map operator-assignments
  { request-id: uint }
  { operator-id: principal, assigned-at: uint }
)

;; Response Times Tracking
(define-map response-times
  { request-id: uint }
  {
    acknowledgment-time: uint,
    resolution-time: uint
  }
)

;; Admin Management
(define-map admins
  { admin: principal }
  { authorized: bool }
)

;; Initialize contract owner as admin
(map-set admins { admin: CONTRACT-OWNER } { authorized: true })

;; Private Functions

(define-private (is-admin (user principal))
  (default-to false (get authorized (map-get? admins { admin: user })))
)

(define-private (is-operator (user principal))
  (is-some (map-get? operators { operator-id: user }))
)

(define-private (calculate-response-time (start-time uint) (end-time uint))
  (if (>= end-time start-time)
    (- end-time start-time)
    u0
  )
)

;; Public Functions

;; Admin Functions

(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (ok (map-set admins { admin: new-admin } { authorized: true }))
  )
)

(define-public (remove-admin (admin-to-remove principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq admin-to-remove CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    (ok (map-delete admins { admin: admin-to-remove }))
  )
)

;; Operator Management

(define-public (register-operator (operator principal) (name (string-ascii 50)))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? operators { operator-id: operator })) ERR-ALREADY-REGISTERED)
    (ok (map-set operators
      { operator-id: operator }
      {
        name: name,
        active: true,
        total-requests: u0,
        resolved-requests: u0,
        average-response-time: u0,
        registered-at: block-height
      }
    ))
  )
)

(define-public (deactivate-operator (operator principal))
  (let
    (
      (operator-data (unwrap! (map-get? operators { operator-id: operator }) ERR-OPERATOR-NOT-FOUND))
    )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (ok (map-set operators
      { operator-id: operator }
      (merge operator-data { active: false })
    ))
  )
)

(define-public (activate-operator (operator principal))
  (let
    (
      (operator-data (unwrap! (map-get? operators { operator-id: operator }) ERR-OPERATOR-NOT-FOUND))
    )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (ok (map-set operators
      { operator-id: operator }
      (merge operator-data { active: true })
    ))
  )
)

;; Vehicle Management

(define-public (register-vehicle (vehicle-number (string-ascii 20)) (route (string-ascii 50)))
  (let
    (
      (new-vehicle-id (+ (var-get vehicle-counter) u1))
    )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (map-set vehicles
      { vehicle-id: new-vehicle-id }
      {
        vehicle-number: vehicle-number,
        route: route,
        active: true,
        total-requests: u0,
        registered-at: block-height
      }
    )
    (var-set vehicle-counter new-vehicle-id)
    (ok new-vehicle-id)
  )
)

;; Assistance Request Management

(define-public (create-assistance-request 
  (vehicle-id uint) 
  (location (string-ascii 100)) 
  (priority uint) 
  (description (string-ascii 200)))
  (let
    (
      (new-request-id (+ (var-get request-counter) u1))
      (vehicle-data (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) ERR-INVALID-VEHICLE))
    )
    (asserts! (or (or (is-eq priority PRIORITY-EMERGENCY) (is-eq priority PRIORITY-URGENT)) (is-eq priority PRIORITY-NORMAL)) ERR-INVALID-PRIORITY)
    (asserts! (get active vehicle-data) ERR-INVALID-VEHICLE)
    (map-set assistance-requests
      { request-id: new-request-id }
      {
        vehicle-id: vehicle-id,
        location: location,
        priority: priority,
        status: STATUS-PENDING,
        initiated-at: block-height,
        acknowledged-at: none,
        resolved-at: none,
        assigned-operator: none,
        description: description,
        resolution-notes: none
      }
    )
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle-data { total-requests: (+ (get total-requests vehicle-data) u1) })
    )
    (var-set request-counter new-request-id)
    (ok new-request-id)
  )
)

(define-public (assign-operator (request-id uint) (operator principal))
  (let
    (
      (request-data (unwrap! (map-get? assistance-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
      (operator-data (unwrap! (map-get? operators { operator-id: operator }) ERR-OPERATOR-NOT-FOUND))
    )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get active operator-data) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request-data) STATUS-PENDING) ERR-INVALID-STATUS)
    (map-set assistance-requests
      { request-id: request-id }
      (merge request-data { assigned-operator: (some operator) })
    )
    (map-set operator-assignments
      { request-id: request-id }
      { operator-id: operator, assigned-at: block-height }
    )
    (map-set operators
      { operator-id: operator }
      (merge operator-data { total-requests: (+ (get total-requests operator-data) u1) })
    )
    (ok true)
  )
)

(define-public (acknowledge-request (request-id uint))
  (let
    (
      (request-data (unwrap! (map-get? assistance-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
      (operator-data (unwrap! (map-get? operators { operator-id: tx-sender }) ERR-NOT-AUTHORIZED))
    )
    (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (some tx-sender) (get assigned-operator request-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request-data) STATUS-PENDING) ERR-ALREADY-ACKNOWLEDGED)
    (map-set assistance-requests
      { request-id: request-id }
      (merge request-data 
        {
          status: STATUS-ACKNOWLEDGED,
          acknowledged-at: (some block-height)
        }
      )
    )
    (ok true)
  )
)

(define-public (start-resolution (request-id uint))
  (let
    (
      (request-data (unwrap! (map-get? assistance-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
    )
    (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (some tx-sender) (get assigned-operator request-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request-data) STATUS-ACKNOWLEDGED) ERR-INVALID-STATUS)
    (map-set assistance-requests
      { request-id: request-id }
      (merge request-data { status: STATUS-IN-PROGRESS })
    )
    (ok true)
  )
)

(define-public (resolve-request (request-id uint) (resolution-notes (string-ascii 300)))
  (let
    (
      (request-data (unwrap! (map-get? assistance-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
      (operator-data (unwrap! (map-get? operators { operator-id: tx-sender }) ERR-NOT-AUTHORIZED))
      (acknowledgment-time (calculate-response-time 
        (get initiated-at request-data) 
        (default-to block-height (get acknowledged-at request-data))))
      (resolution-time (calculate-response-time 
        (get initiated-at request-data) 
        block-height))
    )
    (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (some tx-sender) (get assigned-operator request-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request-data) STATUS-IN-PROGRESS) ERR-INVALID-STATUS)
    (map-set assistance-requests
      { request-id: request-id }
      (merge request-data 
        {
          status: STATUS-RESOLVED,
          resolved-at: (some block-height),
          resolution-notes: (some resolution-notes)
        }
      )
    )
    (map-set response-times
      { request-id: request-id }
      {
        acknowledgment-time: acknowledgment-time,
        resolution-time: resolution-time
      }
    )
    (map-set operators
      { operator-id: tx-sender }
      (merge operator-data 
        { 
          resolved-requests: (+ (get resolved-requests operator-data) u1),
          average-response-time: (/ (+ (* (get average-response-time operator-data) (get resolved-requests operator-data)) resolution-time) (+ (get resolved-requests operator-data) u1))
        }
      )
    )
    (ok true)
  )
)

(define-public (cancel-request (request-id uint))
  (let
    (
      (request-data (unwrap! (map-get? assistance-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
    )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status request-data) STATUS-RESOLVED)) ERR-ALREADY-RESOLVED)
    (map-set assistance-requests
      { request-id: request-id }
      (merge request-data { status: STATUS-CANCELLED })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-request (request-id uint))
  (ok (map-get? assistance-requests { request-id: request-id }))
)

(define-read-only (get-operator (operator-id principal))
  (ok (map-get? operators { operator-id: operator-id }))
)

(define-read-only (get-vehicle (vehicle-id uint))
  (ok (map-get? vehicles { vehicle-id: vehicle-id }))
)

(define-read-only (get-response-time (request-id uint))
  (ok (map-get? response-times { request-id: request-id }))
)

(define-read-only (get-operator-assignment (request-id uint))
  (ok (map-get? operator-assignments { request-id: request-id }))
)

(define-read-only (is-admin-check (user principal))
  (ok (is-admin user))
)

(define-read-only (is-operator-check (user principal))
  (ok (is-operator user))
)

(define-read-only (get-request-counter)
  (ok (var-get request-counter))
)

(define-read-only (get-operator-counter)
  (ok (var-get operator-counter))
)

(define-read-only (get-vehicle-counter)
  (ok (var-get vehicle-counter))
)


;; title: passenger-assistance-monitor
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

