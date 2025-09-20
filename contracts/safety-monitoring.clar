;; Safety Monitoring Smart Contract
;; Tracks safety incidents and maintains caregiver safety ratings

;; Error codes
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-UNAUTHORIZED (err u403))
(define-constant ERR-INVALID-PARAMS (err u402))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-RATING u1)
(define-constant MAX-RATING u5)

;; Data variables
(define-data-var next-incident-id uint u1)
(define-data-var total-incidents uint u0)

;; Incident severity enumeration
(define-constant SEVERITY-LOW u1)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-HIGH u3)

;; Safety incidents tracking
(define-map safety-incidents
  { incident-id: uint }
  {
    reporter: principal,
    caregiver: principal,
    severity: uint,
    description: (string-ascii 500),
    reported-at: uint
  }
)

;; Caregiver safety ratings
(define-map caregiver-ratings
  { caregiver: principal }
  {
    total-ratings: uint,
    avg-rating: uint,
    total-incidents: uint,
    last-updated: uint
  }
)

;; Private helper functions
(define-private (get-current-time)
  block-height
)

;; Read-only functions
(define-read-only (get-safety-incident (incident-id uint))
  (map-get? safety-incidents { incident-id: incident-id })
)

(define-read-only (get-caregiver-rating (caregiver principal))
  (map-get? caregiver-ratings { caregiver: caregiver })
)

(define-read-only (get-total-incidents)
  (var-get total-incidents)
)

;; Public functions
(define-public (report-safety-incident
  (caregiver principal)
  (severity uint)
  (description (string-ascii 500))
)
  (let (
    (incident-id (var-get next-incident-id))
  )
    (asserts! (and (>= severity u1) (<= severity u3)) ERR-INVALID-PARAMS)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMS)

    ;; Create incident record
    (map-set safety-incidents
      { incident-id: incident-id }
      {
        reporter: tx-sender,
        caregiver: caregiver,
        severity: severity,
        description: description,
        reported-at: (get-current-time)
      }
    )

    ;; Update incident counter
    (var-set next-incident-id (+ incident-id u1))
    (var-set total-incidents (+ (var-get total-incidents) u1))

    (ok incident-id)
  )
)

(define-public (submit-caregiver-rating
  (caregiver principal)
  (rating uint)
)
  (let (
    (current-rating (default-to
      {
        total-ratings: u0,
        avg-rating: u0,
        total-incidents: u0,
        last-updated: (get-current-time)
      }
      (get-caregiver-rating caregiver)
    ))
    (new-total-ratings (+ (get total-ratings current-rating) u1))
    (new-avg-rating (/ 
      (+ (* (get avg-rating current-rating) (get total-ratings current-rating)) rating) 
      new-total-ratings
    ))
  )
    (asserts! (and (>= rating MIN-RATING) (<= rating MAX-RATING)) ERR-INVALID-PARAMS)

    ;; Update caregiver rating
    (map-set caregiver-ratings
      { caregiver: caregiver }
      (merge current-rating {
        total-ratings: new-total-ratings,
        avg-rating: new-avg-rating,
        last-updated: (get-current-time)
      })
    )

    (ok true)
  )
)