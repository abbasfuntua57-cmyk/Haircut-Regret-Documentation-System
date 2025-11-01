;; barber-miscommunication-investigator
;; Analyzes failure points in 'just a trim' conversations
;; Tracks incidents, severity levels, recovery timelines, and preventive measures

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-severity (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-unauthorized (err u105))

;; Data Variables
(define-data-var incident-counter uint u0)
(define-data-var total-incidents uint u0)
(define-data-var critical-incidents uint u0)

;; Severity levels: 1=Minor, 2=Moderate, 3=Severe, 4=Catastrophic, 5=Life-Altering
;; Status codes: 1=Reported, 2=Under-Investigation, 3=Recovery-In-Progress, 4=Resolved, 5=Permanent-Damage

;; Data Maps
(define-map incidents
    { incident-id: uint }
    {
        reporter: principal,
        barber-description: (string-ascii 256),
        requested-style: (string-ascii 128),
        actual-result: (string-ascii 128),
        miscommunication-phrase: (string-ascii 256),
        severity: uint,
        status: uint,
        reported-at: uint,
        recovery-days: uint,
        resolved: bool
    }
)

(define-map user-incidents
    { user: principal }
    {
        total-reports: uint,
        severe-incidents: uint,
        last-incident-id: uint,
        repeat-offender: bool
    }
)

(define-map phrases-database
    { phrase: (string-ascii 128) }
    {
        occurrence-count: uint,
        average-severity: uint,
        danger-rating: uint,
        first-recorded: uint,
        last-recorded: uint
    }
)

(define-map recovery-milestones
    { incident-id: uint, milestone-number: uint }
    {
        description: (string-ascii 256),
        achieved-at: uint,
        days-since-incident: uint
    }
)

;; Private Functions
(define-private (is-valid-severity (severity uint))
    (and (>= severity u1) (<= severity u5))
)

(define-private (is-valid-status (status uint))
    (and (>= status u1) (<= status u5))
)

(define-private (calculate-danger-rating (occurrence uint) (avg-severity uint))
    (/ (* occurrence avg-severity) u10)
)

;; Public Functions

;; Report a new miscommunication incident
(define-public (report-incident 
    (barber-desc (string-ascii 256))
    (requested (string-ascii 128))
    (actual (string-ascii 128))
    (phrase (string-ascii 256))
    (severity uint))
    (let
        (
            (incident-id (+ (var-get incident-counter) u1))
            (current-block stacks-block-height)
            (user-data (default-to 
                { total-reports: u0, severe-incidents: u0, last-incident-id: u0, repeat-offender: false }
                (map-get? user-incidents { user: tx-sender })))
        )
        (asserts! (is-valid-severity severity) err-invalid-severity)
        
        ;; Store incident
        (map-set incidents
            { incident-id: incident-id }
            {
                reporter: tx-sender,
                barber-description: barber-desc,
                requested-style: requested,
                actual-result: actual,
                miscommunication-phrase: phrase,
                severity: severity,
                status: u1,
                reported-at: current-block,
                recovery-days: u0,
                resolved: false
            }
        )
        
        ;; Update user incident tracking
        (map-set user-incidents
            { user: tx-sender }
            {
                total-reports: (+ (get total-reports user-data) u1),
                severe-incidents: (if (>= severity u4) 
                    (+ (get severe-incidents user-data) u1) 
                    (get severe-incidents user-data)),
                last-incident-id: incident-id,
                repeat-offender: (>= (+ (get total-reports user-data) u1) u3)
            }
        )
        
        ;; Update counters
        (var-set incident-counter incident-id)
        (var-set total-incidents (+ (var-get total-incidents) u1))
        (if (>= severity u4)
            (var-set critical-incidents (+ (var-get critical-incidents) u1))
            true
        )
        
        (ok incident-id)
    )
)

;; Update incident status
(define-public (update-incident-status (incident-id uint) (new-status uint))
    (let
        (
            (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get reporter incident)) err-unauthorized)
        (asserts! (is-valid-status new-status) err-invalid-status)
        
        (map-set incidents
            { incident-id: incident-id }
            (merge incident { 
                status: new-status,
                resolved: (is-eq new-status u4)
            })
        )
        (ok true)
    )
)

;; Record recovery milestone
(define-public (add-recovery-milestone 
    (incident-id uint)
    (milestone-num uint)
    (description (string-ascii 256)))
    (let
        (
            (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
            (days-passed (- stacks-block-height (get reported-at incident)))
        )
        (asserts! (is-eq tx-sender (get reporter incident)) err-unauthorized)
        
        (map-set recovery-milestones
            { incident-id: incident-id, milestone-number: milestone-num }
            {
                description: description,
                achieved-at: stacks-block-height,
                days-since-incident: days-passed
            }
        )
        (ok true)
    )
)

;; Update recovery days estimate
(define-public (update-recovery-estimate (incident-id uint) (estimated-days uint))
    (let
        (
            (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get reporter incident)) err-unauthorized)
        
        (map-set incidents
            { incident-id: incident-id }
            (merge incident { recovery-days: estimated-days })
        )
        (ok true)
    )
)

;; Record dangerous phrase
(define-public (record-phrase (phrase (string-ascii 128)) (severity uint))
    (let
        (
            (existing-data (map-get? phrases-database { phrase: phrase }))
        )
        (asserts! (is-valid-severity severity) err-invalid-severity)
        
        (match existing-data
            phrase-data
            (let
                (
                    (new-count (+ (get occurrence-count phrase-data) u1))
                    (new-avg (/ (+ (* (get average-severity phrase-data) (get occurrence-count phrase-data)) severity) new-count))
                )
                (map-set phrases-database
                    { phrase: phrase }
                    {
                        occurrence-count: new-count,
                        average-severity: new-avg,
                        danger-rating: (calculate-danger-rating new-count new-avg),
                    first-recorded: (get first-recorded phrase-data),
                    last-recorded: stacks-block-height
                    }
                )
            )
            ;; New phrase
            (map-set phrases-database
                { phrase: phrase }
                {
                occurrence-count: u1,
                average-severity: severity,
                danger-rating: severity,
                first-recorded: stacks-block-height,
                last-recorded: stacks-block-height
                }
            )
        )
        (ok true)
    )
)

;; Read-only functions

(define-read-only (get-incident (incident-id uint))
    (ok (map-get? incidents { incident-id: incident-id }))
)

(define-read-only (get-user-stats (user principal))
    (ok (map-get? user-incidents { user: user }))
)

(define-read-only (get-phrase-data (phrase (string-ascii 128)))
    (ok (map-get? phrases-database { phrase: phrase }))
)

(define-read-only (get-recovery-milestone (incident-id uint) (milestone-num uint))
    (ok (map-get? recovery-milestones { incident-id: incident-id, milestone-number: milestone-num }))
)

(define-read-only (get-total-incidents)
    (ok (var-get total-incidents))
)

(define-read-only (get-critical-incidents)
    (ok (var-get critical-incidents))
)

(define-read-only (get-incident-counter)
    (ok (var-get incident-counter))
)

(define-read-only (is-repeat-offender (user principal))
    (match (map-get? user-incidents { user: user })
        user-data (ok (get repeat-offender user-data))
        (ok false)
    )
)

