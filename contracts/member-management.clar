;; Member Management Contract
;; Manage childcare cooperative membership and profiles

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u1001))
(define-constant ERR-MEMBER-NOT-FOUND (err u1002))
(define-constant ERR-ALREADY-MEMBER (err u1003))
(define-constant ERR-INVALID-PROFILE (err u1004))
(define-constant ERR-INSUFFICIENT-CREDITS (err u1005))

;; Constants
(define-constant INITIAL-CREDITS u100)
(define-constant MIN-CREDIT-BALANCE u10)
(define-constant MAX-CHILDREN u5)

;; Data variables
(define-data-var member-counter uint u0)
(define-data-var total-credits uint u0)

;; Data maps
(define-map members
    principal
    {
        name: (string-ascii 100),
        phone: (string-ascii 20),
        emergency-contact: (string-ascii 100),
        address: (string-ascii 200),
        is-active: bool,
        credit-balance: uint,
        total-hours-provided: uint,
        total-hours-used: uint,
        member-since: uint,
        trust-score: uint
    }
)

(define-map children
    { parent: principal, child-id: uint }
    {
        name: (string-ascii 50),
        age: uint,
        medical-info: (string-ascii 300),
        emergency-notes: (string-ascii 300),
        is-active: bool,
        created-at: uint
    }
)

(define-map member-skills
    principal
    {
        experience-years: uint,
        certifications: (string-ascii 200),
        special-skills: (string-ascii 200),
        availability-days: (string-ascii 20), ;; e.g., "1234567" for all days
        max-children: uint,
        hourly-rate-credits: uint
    }
)

(define-map trust-ratings
    { rater: principal, rated: principal }
    {
        rating: uint, ;; 1-5 scale
        comment: (string-ascii 200),
        created-at: uint
    }
)

;; Private functions
(define-private (get-next-member-id)
    (let ((current-id (var-get member-counter)))
        (var-set member-counter (+ current-id u1))
        (+ current-id u1)
    )
)

(define-private (calculate-trust-score (member principal))
    ;; Simplified trust score calculation
    ;; In practice, would aggregate all ratings for this member
    u75 ;; Default trust score
)

;; Read-only functions
(define-read-only (get-member (member principal))
    (map-get? members member)
)

(define-read-only (get-child (parent principal) (child-id uint))
    (map-get? children { parent: parent, child-id: child-id })
)

(define-read-only (get-member-skills (member principal))
    (map-get? member-skills member)
)

(define-read-only (get-trust-rating (rater principal) (rated principal))
    (map-get? trust-ratings { rater: rater, rated: rated })
)

(define-read-only (is-member (user principal))
    (match (map-get? members user)
        member-data (get is-active member-data)
        false
    )
)

(define-read-only (get-member-credit-balance (member principal))
    (match (map-get? members member)
        member-data (get credit-balance member-data)
        u0
    )
)

;; Public functions
(define-public (register-member (name (string-ascii 100)) (phone (string-ascii 20)) (emergency-contact (string-ascii 100)) (address (string-ascii 200)))
    (let 
        (
            (existing-member (map-get? members tx-sender))
        )
        (asserts! (is-none existing-member) ERR-ALREADY-MEMBER)
        (asserts! (> (len name) u0) ERR-INVALID-PROFILE)
        
        (map-set members tx-sender
            {
                name: name,
                phone: phone,
                emergency-contact: emergency-contact,
                address: address,
                is-active: true,
                credit-balance: INITIAL-CREDITS,
                total-hours-provided: u0,
                total-hours-used: u0,
                member-since: block-height,
                trust-score: u75
            }
        )
        
        (var-set total-credits (+ (var-get total-credits) INITIAL-CREDITS))
        (var-set member-counter (+ (var-get member-counter) u1))
        
        (ok true)
    )
)

(define-public (add-child (name (string-ascii 50)) (age uint) (medical-info (string-ascii 300)) (emergency-notes (string-ascii 300)))
    (let 
        (
            (member-data (unwrap! (map-get? members tx-sender) ERR-MEMBER-NOT-FOUND))
            (child-id u1) ;; Simplified - in practice would count existing children
        )
        (asserts! (get is-active member-data) ERR-UNAUTHORIZED)
        (asserts! (> (len name) u0) ERR-INVALID-PROFILE)
        (asserts! (< age u18) ERR-INVALID-PROFILE)
        
        (map-set children { parent: tx-sender, child-id: child-id }
            {
                name: name,
                age: age,
                medical-info: medical-info,
                emergency-notes: emergency-notes,
                is-active: true,
                created-at: block-height
            }
        )
        
        (ok child-id)
    )
)

(define-public (update-skills (experience-years uint) (certifications (string-ascii 200)) (special-skills (string-ascii 200)) (availability-days (string-ascii 20)) (max-children uint) (hourly-rate-credits uint))
    (let 
        (
            (member-data (unwrap! (map-get? members tx-sender) ERR-MEMBER-NOT-FOUND))
        )
        (asserts! (get is-active member-data) ERR-UNAUTHORIZED)
        (asserts! (<= max-children MAX-CHILDREN) ERR-INVALID-PROFILE)
        
        (map-set member-skills tx-sender
            {
                experience-years: experience-years,
                certifications: certifications,
                special-skills: special-skills,
                availability-days: availability-days,
                max-children: max-children,
                hourly-rate-credits: hourly-rate-credits
            }
        )
        
        (ok true)
    )
)

(define-public (rate-member (rated-member principal) (rating uint) (comment (string-ascii 200)))
    (let 
        (
            (rater-data (unwrap! (map-get? members tx-sender) ERR-MEMBER-NOT-FOUND))
            (rated-data (unwrap! (map-get? members rated-member) ERR-MEMBER-NOT-FOUND))
        )
        (asserts! (get is-active rater-data) ERR-UNAUTHORIZED)
        (asserts! (get is-active rated-data) ERR-UNAUTHORIZED)
        (asserts! (not (is-eq tx-sender rated-member)) ERR-UNAUTHORIZED)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-PROFILE)
        
        (map-set trust-ratings { rater: tx-sender, rated: rated-member }
            {
                rating: rating,
                comment: comment,
                created-at: block-height
            }
        )
        
        ;; Update trust score for rated member
        (let ((new-trust-score (calculate-trust-score rated-member)))
            (map-set members rated-member
                (merge rated-data {
                    trust-score: new-trust-score
                })
            )
        )
        
        (ok true)
    )
)

(define-public (transfer-credits (recipient principal) (amount uint))
    (let 
        (
            (sender-data (unwrap! (map-get? members tx-sender) ERR-MEMBER-NOT-FOUND))
            (recipient-data (unwrap! (map-get? members recipient) ERR-MEMBER-NOT-FOUND))
        )
        (asserts! (get is-active sender-data) ERR-UNAUTHORIZED)
        (asserts! (get is-active recipient-data) ERR-UNAUTHORIZED)
        (asserts! (>= (get credit-balance sender-data) amount) ERR-INSUFFICIENT-CREDITS)
        (asserts! (>= (- (get credit-balance sender-data) amount) MIN-CREDIT-BALANCE) ERR-INSUFFICIENT-CREDITS)
        
        ;; Update sender balance
        (map-set members tx-sender
            (merge sender-data {
                credit-balance: (- (get credit-balance sender-data) amount)
            })
        )
        
        ;; Update recipient balance
        (map-set members recipient
            (merge recipient-data {
                credit-balance: (+ (get credit-balance recipient-data) amount)
            })
        )
        
        (ok true)
    )
)

(define-public (deactivate-member)
    (let 
        (
            (member-data (unwrap! (map-get? members tx-sender) ERR-MEMBER-NOT-FOUND))
        )
        (map-set members tx-sender
            (merge member-data {
                is-active: false
            })
        )
        
        (ok true)
    )
)

(define-public (update-hours-stats (member principal) (hours-provided uint) (hours-used uint))
    (let 
        (
            (member-data (unwrap! (map-get? members member) ERR-MEMBER-NOT-FOUND))
        )
        ;; In practice, this would be called by the scheduling contract
        (map-set members member
            (merge member-data {
                total-hours-provided: (+ (get total-hours-provided member-data) hours-provided),
                total-hours-used: (+ (get total-hours-used member-data) hours-used)
            })
        )
        
        (ok true)
    )
)