;; Caregiver Screening Smart Contract
;; Manages verification and screening process for community caregivers

;; Error codes
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-UNAUTHORIZED (err u403))
(define-constant ERR-ALREADY-EXISTS (err u400))
(define-constant ERR-INVALID-PARAMS (err u402))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-AGE-REQUIREMENT u18)

;; Data variables
(define-data-var next-caregiver-id uint u1)
(define-data-var total-caregivers uint u0)

;; Caregiver status enumeration
(define-constant STATUS-PENDING u1)
(define-constant STATUS-VERIFIED u2)

;; Caregiver data structure
(define-map caregivers
  { caregiver-id: uint }
  {
    address: principal,
    name: (string-ascii 100),
    age: uint,
    status: uint,
    created-at: uint
  }
)

;; Private helper functions
(define-private (get-current-time)
  block-height
)

;; Read-only functions
(define-read-only (get-caregiver (caregiver-id uint))
  (map-get? caregivers { caregiver-id: caregiver-id })
)

(define-read-only (get-total-caregivers)
  (var-get total-caregivers)
)

;; Public functions
(define-public (register-caregiver
  (name (string-ascii 100))
  (age uint)
)
  (let (
    (caregiver-id (var-get next-caregiver-id))
  )
    (asserts! (>= age MIN-AGE-REQUIREMENT) ERR-INVALID-PARAMS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)

    ;; Create caregiver record
    (map-set caregivers
      { caregiver-id: caregiver-id }
      {
        address: tx-sender,
        name: name,
        age: age,
        status: STATUS-PENDING,
        created-at: (get-current-time)
      }
    )

    ;; Update counters
    (var-set next-caregiver-id (+ caregiver-id u1))
    (var-set total-caregivers (+ (var-get total-caregivers) u1))

    (ok caregiver-id)
  )
)

(define-public (verify-caregiver (caregiver-id uint))
  (let (
    (caregiver (unwrap! (get-caregiver caregiver-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status caregiver) STATUS-PENDING) ERR-INVALID-PARAMS)

    ;; Update caregiver status to verified
    (map-set caregivers
      { caregiver-id: caregiver-id }
      (merge caregiver {
        status: STATUS-VERIFIED
      })
    )

    (ok true)
  )
)
