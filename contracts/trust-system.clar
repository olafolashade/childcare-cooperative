;; Trust System Contract
;; Build and maintain trust relationships within the cooperative

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u1201))
(define-constant ERR-INVALID-SCORE (err u1202))
(define-constant ERR-MEMBER-NOT-FOUND (err u1203))
(define-constant ERR-ALREADY-ENDORSED (err u1204))
(define-constant ERR-SELF-REFERENCE (err u1205))

;; Constants
(define-constant MAX-TRUST-SCORE u100)
(define-constant MIN-TRUST-SCORE u0)
(define-constant ENDORSEMENT-WEIGHT u5)
(define-constant FEEDBACK-WEIGHT u3)
(define-constant BASE-TRUST-SCORE u50)
(define-constant HIGH_TRUST_THRESHOLD u80)

;; Data variables
(define-data-var endorsement-counter uint u0)
(define-data-var total-endorsements uint u0)

;; Data maps
(define-map trust-scores
    principal
    {
        overall-score: uint,
        reliability-score: uint,
        communication-score: uint,
        childcare-skills: uint,
        endorsement-count: uint,
        feedback-count: uint,
        last-updated: uint
    }
)

(define-map endorsements
    { endorser: principal, endorsed: principal }
    {
        skill-area: (string-ascii 50), ;; "reliability", "communication", "childcare"
        comments: (string-ascii 200),
        created-at: uint,
        is-active: bool
    }
)

(define-map safety-records
    principal
    {
        incidents-reported: uint,
        incidents-resolved: uint,
        safety-training-date: (optional uint),
        background-check-date: (optional uint),
        cpr-certification: bool,
        first-aid-certification: bool
    }
)

(define-map verification-status
    principal
    {
        identity-verified: bool,
        address-verified: bool,
        references-verified: uint,
        verification-date: (optional uint),
        verified-by: (optional principal)
    }
)

(define-map trust-circles
    { member: principal, circle-id: uint }
    {
        circle-name: (string-ascii 50),
        members: (list 10 principal),
        trust-level: uint,
        created-at: uint,
        is-active: bool
    }
)

;; Private functions
(define-private (calculate-trust-score (member principal))
    (let 
        (
            (current-scores (default-to 
                {
                    overall-score: BASE-TRUST-SCORE,
                    reliability-score: BASE-TRUST-SCORE,
                    communication-score: BASE-TRUST-SCORE,
                    childcare-skills: BASE-TRUST-SCORE,
                    endorsement-count: u0,
                    feedback-count: u0,
                    last-updated: u0
                }
                (map-get? trust-scores member)
            ))
            ;; Simplified calculation - in practice would aggregate all endorsements and feedback
            (endorsement-bonus (* (get endorsement-count current-scores) ENDORSEMENT-WEIGHT))
            (feedback-bonus (* (get feedback-count current-scores) FEEDBACK-WEIGHT))
            (calculated-score (+ BASE-TRUST-SCORE (+ endorsement-bonus feedback-bonus)))
        )
        (if (> calculated-score MAX-TRUST-SCORE) MAX-TRUST-SCORE calculated-score)
    )
)

(define-private (is-high-trust-member (member principal))
    (match (map-get? trust-scores member)
        scores (>= (get overall-score scores) HIGH_TRUST_THRESHOLD)
        false
    )
)

;; Read-only functions
(define-read-only (get-trust-scores (member principal))
    (map-get? trust-scores member)
)

(define-read-only (get-endorsement (endorser principal) (endorsed principal))
    (map-get? endorsements { endorser: endorser, endorsed: endorsed })
)

(define-read-only (get-safety-record (member principal))
    (map-get? safety-records member)
)

(define-read-only (get-verification-status (member principal))
    (map-get? verification-status member)
)

(define-read-only (get-trust-circle (member principal) (circle-id uint))
    (map-get? trust-circles { member: member, circle-id: circle-id })
)

(define-read-only (is-member-verified (member principal))
    (match (map-get? verification-status member)
        status 
            (and 
                (get identity-verified status)
                (get address-verified status)
                (> (get references-verified status) u2)
            )
        false
    )
)

(define-read-only (get-member-trust-level (member principal))
    (match (map-get? trust-scores member)
        scores (get overall-score scores)
        BASE-TRUST-SCORE
    )
)

;; Public functions
(define-public (endorse-member (endorsed-member principal) (skill-area (string-ascii 50)) (comments (string-ascii 200)))
    (let 
        (
            (endorser-member (unwrap! (contract-call? .member-management get-member tx-sender) ERR-MEMBER-NOT-FOUND))
            (endorsed-data (unwrap! (contract-call? .member-management get-member endorsed-member) ERR-MEMBER-NOT-FOUND))
            (existing-endorsement (map-get? endorsements { endorser: tx-sender, endorsed: endorsed-member }))
        )
        (asserts! (is-none existing-endorsement) ERR-ALREADY-ENDORSED)
        (asserts! (not (is-eq tx-sender endorsed-member)) ERR-SELF-REFERENCE)
        
        ;; Create endorsement
        (map-set endorsements { endorser: tx-sender, endorsed: endorsed-member }
            {
                skill-area: skill-area,
                comments: comments,
                created-at: block-height,
                is-active: true
            }
        )
        
        ;; Update endorsed member's trust scores
        (let 
            (
                (current-scores (default-to 
                    {
                        overall-score: BASE-TRUST-SCORE,
                        reliability-score: BASE-TRUST-SCORE,
                        communication-score: BASE-TRUST-SCORE,
                        childcare-skills: BASE-TRUST-SCORE,
                        endorsement-count: u0,
                        feedback-count: u0,
                        last-updated: u0
                    }
                    (map-get? trust-scores endorsed-member)
                ))
                (new-overall-score (calculate-trust-score endorsed-member))
            )
            (map-set trust-scores endorsed-member
                (merge current-scores {
                    overall-score: new-overall-score,
                    endorsement-count: (+ (get endorsement-count current-scores) u1),
                    last-updated: block-height
                })
            )
        )
        
        (var-set total-endorsements (+ (var-get total-endorsements) u1))
        (ok true)
    )
)

(define-public (update-safety-record (member principal) (cpr-cert bool) (first-aid-cert bool) (training-completed bool))
    ;; In practice, only authorized administrators or the member themselves could update
    (asserts! (or 
        (is-eq tx-sender member)
        (is-high-trust-member tx-sender)
    ) ERR-UNAUTHORIZED)
    
    (let 
        (
            (current-record (default-to 
                {
                    incidents-reported: u0,
                    incidents-resolved: u0,
                    safety-training-date: none,
                    background-check-date: none,
                    cpr-certification: false,
                    first-aid-certification: false
                }
                (map-get? safety-records member)
            ))
        )
        (map-set safety-records member
            (merge current-record {
                cpr-certification: cpr-cert,
                first-aid-certification: first-aid-cert,
                safety-training-date: (if training-completed (some block-height) none)
            })
        )
    )
    
    (ok true)
)

(define-public (verify-member (member principal) (identity-check bool) (address-check bool) (reference-count uint))
    ;; Only high-trust members can verify others
    (asserts! (is-high-trust-member tx-sender) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender member)) ERR-SELF-REFERENCE)
    
    (map-set verification-status member
        {
            identity-verified: identity-check,
            address-verified: address-check,
            references-verified: reference-count,
            verification-date: (some block-height),
            verified-by: (some tx-sender)
        }
    )
    
    ;; Boost trust score for verified members
    (let 
        (
            (current-scores (default-to 
                {
                    overall-score: BASE-TRUST-SCORE,
                    reliability-score: BASE-TRUST-SCORE,
                    communication-score: BASE-TRUST-SCORE,
                    childcare-skills: BASE-TRUST-SCORE,
                    endorsement-count: u0,
                    feedback-count: u0,
                    last-updated: u0
                }
                (map-get? trust-scores member)
            ))
            (verification-bonus u10)
            (new-score (+ (get overall-score current-scores) verification-bonus))
        )
        (map-set trust-scores member
            (merge current-scores {
                overall-score: (if (> new-score MAX-TRUST-SCORE) MAX-TRUST-SCORE new-score),
                last-updated: block-height
            })
        )
    )
    
    (ok true)
)

(define-public (create-trust-circle (circle-name (string-ascii 50)) (initial-members (list 5 principal)))
    (let 
        (
            (circle-id u1) ;; Simplified - in practice would increment counter
            (creator-trust (get-member-trust-level tx-sender))
        )
        (asserts! (>= creator-trust HIGH_TRUST_THRESHOLD) ERR-UNAUTHORIZED)
        
        (map-set trust-circles { member: tx-sender, circle-id: circle-id }
            {
                circle-name: circle-name,
                members: (unwrap-panic (as-max-len? initial-members u10)),
                trust-level: creator-trust,
                created-at: block-height,
                is-active: true
            }
        )
        
        (ok circle-id)
    )
)

(define-public (report-incident (member principal) (incident-type (string-ascii 50)) (description (string-ascii 300)))
    ;; Any member can report incidents
    (asserts! (is-some (contract-call? .member-management get-member tx-sender)) ERR-MEMBER-NOT-FOUND)
    
    (let 
        (
            (current-record (default-to 
                {
                    incidents-reported: u0,
                    incidents-resolved: u0,
                    safety-training-date: none,
                    background-check-date: none,
                    cpr-certification: false,
                    first-aid-certification: false
                }
                (map-get? safety-records member)
            ))
        )
        (map-set safety-records member
            (merge current-record {
                incidents-reported: (+ (get incidents-reported current-record) u1)
            })
        )
    )
    
    ;; Reduce trust score for reported incidents
    (let 
        (
            (current-scores (default-to 
                {
                    overall-score: BASE-TRUST-SCORE,
                    reliability-score: BASE-TRUST-SCORE,
                    communication-score: BASE-TRUST-SCORE,
                    childcare-skills: BASE-TRUST-SCORE,
                    endorsement-count: u0,
                    feedback-count: u0,
                    last-updated: u0
                }
                (map-get? trust-scores member)
            ))
            (penalty u15)
            (new-score (if (> (get overall-score current-scores) penalty) 
                        (- (get overall-score current-scores) penalty)
                        MIN-TRUST-SCORE))
        )
        (map-set trust-scores member
            (merge current-scores {
                overall-score: new-score,
                last-updated: block-height
            })
        )
    )
    
    (ok true)
)

(define-public (update-feedback-score (member principal) (session-rating uint))
    ;; This would be called by the scheduling contract after session completion
    (let 
        (
            (current-scores (default-to 
                {
                    overall-score: BASE-TRUST-SCORE,
                    reliability-score: BASE-TRUST-SCORE,
                    communication-score: BASE-TRUST-SCORE,
                    childcare-skills: BASE-TRUST-SCORE,
                    endorsement-count: u0,
                    feedback-count: u0,
                    last-updated: u0
                }
                (map-get? trust-scores member)
            ))
            (rating-impact (if (>= session-rating u4) u2 (if (= session-rating u3) u0 u1))) ;; Positive for 4-5, neutral for 3, negative for 1-2
            (new-overall-score (calculate-trust-score member))
        )
        (map-set trust-scores member
            (merge current-scores {
                overall-score: new-overall-score,
                feedback-count: (+ (get feedback-count current-scores) u1),
                last-updated: block-height
            })
        )
    )
    
    (ok true)
)