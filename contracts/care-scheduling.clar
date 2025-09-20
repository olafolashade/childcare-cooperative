;; Care Scheduling Contract
;; Schedule and coordinate childcare sessions

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u1101))
(define-constant ERR-SLOT-NOT-AVAILABLE (err u1102))
(define-constant ERR-BOOKING-NOT-FOUND (err u1103))
(define-constant ERR-INSUFFICIENT-CREDITS (err u1104))
(define-constant ERR-INVALID-TIME (err u1105))
(define-constant ERR-ALREADY-BOOKED (err u1106))

;; Constants
(define-constant BOOKING-ADVANCE-HOURS u24)   ;; 24 hours advance booking required
(define-constant CANCELLATION-HOURS u4)       ;; 4 hours notice for cancellation
(define-constant BASE-CREDIT-RATE u10)        ;; 10 credits per hour base rate
(define-constant MAX-SESSION-HOURS u8)        ;; 8 hours max per session

;; Data variables
(define-data-var booking-counter uint u0)
(define-data-var total-sessions uint u0)

;; Data maps
(define-map care-sessions
    uint ;; session-id
    {
        caregiver: principal,
        parent: principal,
        child-id: uint,
        start-time: uint,
        duration: uint,
        credit-cost: uint,
        status: (string-ascii 20), ;; "pending", "confirmed", "active", "completed", "cancelled"
        location: (string-ascii 200),
        special-instructions: (string-ascii 300),
        created-at: uint
    }
)

(define-map caregiver-availability
    { caregiver: principal, date: uint }
    {
        start-hour: uint,
        end-hour: uint,
        max-children: uint,
        current-bookings: uint,
        is-available: bool,
        special-notes: (string-ascii 200)
    }
)

(define-map session-feedback
    uint ;; session-id
    {
        parent-rating: uint,
        caregiver-rating: uint,
        parent-comments: (string-ascii 300),
        caregiver-comments: (string-ascii 300),
        session-notes: (string-ascii 500),
        completed-at: uint
    }
)

(define-map emergency-contacts
    uint ;; session-id
    {
        parent-phone: (string-ascii 20),
        backup-contact: (string-ascii 100),
        medical-emergency: (string-ascii 100),
        pickup-authorized: (string-ascii 200)
    }
)

;; Private functions
(define-private (get-next-booking-id)
    (let ((current-id (var-get booking-counter)))
        (var-set booking-counter (+ current-id u1))
        (+ current-id u1)
    )
)

(define-private (calculate-session-cost (duration uint) (base-rate uint) (trust-score uint))
    (let 
        (
            (base-cost (* duration base-rate))
            (trust-discount (if (> trust-score u85) u5 u0)) ;; 5 credit discount for high trust
        )
        (if (> base-cost trust-discount) (- base-cost trust-discount) base-cost)
    )
)

(define-private (is-time-slot-available (caregiver principal) (date uint) (start-hour uint) (duration uint))
    (match (map-get? caregiver-availability { caregiver: caregiver, date: date })
        availability
            (and 
                (get is-available availability)
                (>= start-hour (get start-hour availability))
                (<= (+ start-hour duration) (get end-hour availability))
                (< (get current-bookings availability) (get max-children availability))
            )
        false
    )
)

;; Read-only functions
(define-read-only (get-care-session (session-id uint))
    (map-get? care-sessions session-id)
)

(define-read-only (get-caregiver-availability (caregiver principal) (date uint))
    (map-get? caregiver-availability { caregiver: caregiver, date: date })
)

(define-read-only (get-session-feedback (session-id uint))
    (map-get? session-feedback session-id)
)

(define-read-only (get-emergency-contacts (session-id uint))
    (map-get? emergency-contacts session-id)
)

(define-read-only (get-total-sessions)
    (var-get total-sessions)
)

;; Public functions
(define-public (set-availability (date uint) (start-hour uint) (end-hour uint) (max-children uint) (special-notes (string-ascii 200)))
    ;; Only caregivers (members with skills) can set availability
    (asserts! (is-some (contract-call? .member-management get-member-skills tx-sender)) ERR-UNAUTHORIZED)
    (asserts! (< start-hour end-hour) ERR-INVALID-TIME)
    (asserts! (<= end-hour u24) ERR-INVALID-TIME)
    (asserts! (> max-children u0) ERR-INVALID-TIME)
    
    (map-set caregiver-availability { caregiver: tx-sender, date: date }
        {
            start-hour: start-hour,
            end-hour: end-hour,
            max-children: max-children,
            current-bookings: u0,
            is-available: true,
            special-notes: special-notes
        }
    )
    
    (ok true)
)

(define-public (book-care-session (caregiver principal) (child-id uint) (date uint) (start-hour uint) (duration uint) (location (string-ascii 200)) (special-instructions (string-ascii 300)))
    (let 
        (
            (session-id (get-next-booking-id))
            (parent-credits (contract-call? .member-management get-member-credit-balance tx-sender))
            (caregiver-skills (unwrap! (contract-call? .member-management get-member-skills caregiver) ERR-UNAUTHORIZED))
            (session-cost (calculate-session-cost duration (get hourly-rate-credits caregiver-skills) u75))
            (availability (unwrap! (map-get? caregiver-availability { caregiver: caregiver, date: date }) ERR-SLOT-NOT-AVAILABLE))
        )
        (asserts! (>= parent-credits session-cost) ERR-INSUFFICIENT-CREDITS)
        (asserts! (<= duration MAX-SESSION-HOURS) ERR-INVALID-TIME)
        (asserts! (is-time-slot-available caregiver date start-hour duration) ERR-SLOT-NOT-AVAILABLE)
        
        ;; Create session
        (map-set care-sessions session-id
            {
                caregiver: caregiver,
                parent: tx-sender,
                child-id: child-id,
                start-time: (+ (* date u24) start-hour),
                duration: duration,
                credit-cost: session-cost,
                status: "pending",
                location: location,
                special-instructions: special-instructions,
                created-at: block-height
            }
        )
        
        ;; Update availability booking count
        (map-set caregiver-availability { caregiver: caregiver, date: date }
            (merge availability {
                current-bookings: (+ (get current-bookings availability) u1)
            })
        )
        
        ;; Transfer credits (simplified - would use escrow in production)
        (try! (contract-call? .member-management transfer-credits caregiver session-cost))
        
        (var-set total-sessions (+ (var-get total-sessions) u1))
        (ok session-id)
    )
)

(define-public (confirm-session (session-id uint))
    (let 
        (
            (session (unwrap! (map-get? care-sessions session-id) ERR-BOOKING-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender (get caregiver session)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status session) "pending") ERR-UNAUTHORIZED)
        
        (map-set care-sessions session-id
            (merge session {
                status: "confirmed"
            })
        )
        
        (ok true)
    )
)

(define-public (start-session (session-id uint))
    (let 
        (
            (session (unwrap! (map-get? care-sessions session-id) ERR-BOOKING-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender (get caregiver session)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status session) "confirmed") ERR-UNAUTHORIZED)
        
        (map-set care-sessions session-id
            (merge session {
                status: "active"
            })
        )
        
        (ok true)
    )
)

(define-public (complete-session (session-id uint) (session-notes (string-ascii 500)))
    (let 
        (
            (session (unwrap! (map-get? care-sessions session-id) ERR-BOOKING-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender (get caregiver session)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status session) "active") ERR-UNAUTHORIZED)
        
        (map-set care-sessions session-id
            (merge session {
                status: "completed"
            })
        )
        
        ;; Initialize feedback with caregiver notes
        (map-set session-feedback session-id
            {
                parent-rating: u0,
                caregiver-rating: u0,
                parent-comments: "",
                caregiver-comments: "",
                session-notes: session-notes,
                completed-at: block-height
            }
        )
        
        ;; Update member stats
        (try! (contract-call? .member-management update-hours-stats (get caregiver session) (get duration session) u0))
        (try! (contract-call? .member-management update-hours-stats (get parent session) u0 (get duration session)))
        
        (ok true)
    )
)

(define-public (cancel-session (session-id uint) (reason (string-ascii 200)))
    (let 
        (
            (session (unwrap! (map-get? care-sessions session-id) ERR-BOOKING-NOT-FOUND))
            (caregiver-availability-key { caregiver: (get caregiver session), date: (/ (get start-time session) u24) })
            (availability (unwrap! (map-get? caregiver-availability caregiver-availability-key) ERR-SLOT-NOT-AVAILABLE))
        )
        ;; Allow either parent or caregiver to cancel
        (asserts! (or 
            (is-eq tx-sender (get parent session))
            (is-eq tx-sender (get caregiver session))
        ) ERR-UNAUTHORIZED)
        (asserts! (or 
            (is-eq (get status session) "pending")
            (is-eq (get status session) "confirmed")
        ) ERR-UNAUTHORIZED)
        
        (map-set care-sessions session-id
            (merge session {
                status: "cancelled"
            })
        )
        
        ;; Update availability booking count
        (map-set caregiver-availability caregiver-availability-key
            (merge availability {
                current-bookings: (- (get current-bookings availability) u1)
            })
        )
        
        ;; Refund credits (simplified)
        (try! (contract-call? .member-management transfer-credits (get parent session) (get credit-cost session)))
        
        (ok true)
    )
)

(define-public (submit-feedback (session-id uint) (rating uint) (comments (string-ascii 300)))
    (let 
        (
            (session (unwrap! (map-get? care-sessions session-id) ERR-BOOKING-NOT-FOUND))
            (existing-feedback (default-to 
                {
                    parent-rating: u0,
                    caregiver-rating: u0,
                    parent-comments: "",
                    caregiver-comments: "",
                    session-notes: "",
                    completed-at: block-height
                }
                (map-get? session-feedback session-id)
            ))
        )
        (asserts! (is-eq (get status session) "completed") ERR-UNAUTHORIZED)
        (asserts! (or 
            (is-eq tx-sender (get parent session))
            (is-eq tx-sender (get caregiver session))
        ) ERR-UNAUTHORIZED)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-TIME)
        
        (if (is-eq tx-sender (get parent session))
            ;; Parent feedback
            (map-set session-feedback session-id
                (merge existing-feedback {
                    parent-rating: rating,
                    parent-comments: comments
                })
            )
            ;; Caregiver feedback
            (map-set session-feedback session-id
                (merge existing-feedback {
                    caregiver-rating: rating,
                    caregiver-comments: comments
                })
            )
        )
        
        (ok true)
    )
)