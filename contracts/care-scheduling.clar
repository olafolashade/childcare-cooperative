;; Care Scheduling Smart Contract
;; Coordinates childcare schedules between participating families

;; Error codes
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-UNAUTHORIZED (err u403))
(define-constant ERR-INVALID-PARAMS (err u402))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)

;; Data variables
(define-data-var next-session-id uint u1)
(define-data-var total-sessions uint u0)

;; Session status enumeration
(define-constant STATUS-REQUESTED u1)
(define-constant STATUS-CONFIRMED u2)
(define-constant STATUS-COMPLETED u3)

;; Care sessions data structure
(define-map care-sessions
  { session-id: uint }
  {
    parent: principal,
    caregiver: principal,
    start-time: uint,
    duration-hours: uint,
    status: uint,
    created-at: uint
  }
)

;; Private helper functions
(define-private (get-current-time)
  block-height
)

;; Read-only functions
(define-read-only (get-care-session (session-id uint))
  (map-get? care-sessions { session-id: session-id })
)

(define-read-only (get-total-sessions)
  (var-get total-sessions)
)

;; Public functions
(define-public (request-care-session
  (caregiver principal)
  (start-time uint)
  (duration-hours uint)
)
  (let (
    (session-id (var-get next-session-id))
  )
    (asserts! (> duration-hours u0) ERR-INVALID-PARAMS)
    (asserts! (> start-time (get-current-time)) ERR-INVALID-PARAMS)

    ;; Create care session
    (map-set care-sessions
      { session-id: session-id }
      {
        parent: tx-sender,
        caregiver: caregiver,
        start-time: start-time,
        duration-hours: duration-hours,
        status: STATUS-REQUESTED,
        created-at: (get-current-time)
      }
    )

    ;; Update counters
    (var-set next-session-id (+ session-id u1))
    (var-set total-sessions (+ (var-get total-sessions) u1))

    (ok session-id)
  )
)

(define-public (confirm-care-session (session-id uint))
  (let (
    (session (unwrap! (get-care-session session-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get caregiver session) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status session) STATUS-REQUESTED) ERR-INVALID-PARAMS)

    ;; Update session status
    (map-set care-sessions
      { session-id: session-id }
      (merge session {
        status: STATUS-CONFIRMED
      })
    )

    (ok true)
  )
)

(define-public (complete-care-session (session-id uint))
  (let (
    (session (unwrap! (get-care-session session-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get caregiver session) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status session) STATUS-CONFIRMED) ERR-INVALID-PARAMS)

    ;; Update session status
    (map-set care-sessions
      { session-id: session-id }
      (merge session {
        status: STATUS-COMPLETED
      })
    )

    (ok true)
  )
)