;; hat-wearing-necessity-calculator
;; Schedules acceptable public appearance windows
;; Calculates optimal hat-wearing duration based on severity metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-severity (err u202))
(define-constant err-invalid-rating (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-already-resolved (err u205))

;; Severity multipliers for calculating hat necessity
(define-constant multiplier-minor u7)
(define-constant multiplier-moderate u14)
(define-constant multiplier-severe u21)
(define-constant multiplier-catastrophic u30)
(define-constant multiplier-life-altering u45)

;; Event type constants
(define-constant event-casual u1)
(define-constant event-professional u2)
(define-constant event-formal u3)
(define-constant event-date u4)
(define-constant event-family u5)

;; Data Variables
(define-data-var assessment-counter uint u0)
(define-data-var total-assessments uint u0)
(define-data-var hat-recommendations uint u0)

;; Data Maps
(define-map haircut-assessments
    { assessment-id: uint }
    {
        user: principal,
        severity-rating: uint,
        haircut-date: uint,
        estimated-recovery-blocks: uint,
        hat-necessity-score: uint,
        current-status: (string-ascii 64),
        hat-required: bool,
        resolved: bool
    }
)

(define-map user-assessments
    { user: principal }
    {
        total-incidents: uint,
        current-assessment-id: uint,
        longest-recovery: uint,
        hat-days-accumulated: uint
    }
)

(define-map event-schedules
    { assessment-id: uint, event-id: uint }
    {
        event-type: uint,
        event-date: uint,
        attendance-recommended: bool,
        hat-required-for-attendance: bool,
        risk-level: uint,
        notes: (string-ascii 256)
    }
)

(define-map recovery-tracking
    { assessment-id: uint }
    {
        start-block: uint,
        target-block: uint,
        current-progress: uint,
        milestones-achieved: uint,
        days-remaining: uint
    }
)

(define-map hat-inventory
    { user: principal, hat-id: uint }
    {
        hat-style: (string-ascii 64),
        coverage-rating: uint,
        social-acceptability: uint,
        occasions-suitable: (list 5 uint),
        times-worn: uint
    }
)

;; Private Functions
(define-private (is-valid-severity (severity uint))
    (and (>= severity u1) (<= severity u5))
)

(define-private (is-valid-event-type (event-type uint))
    (and (>= event-type u1) (<= event-type u5))
)

(define-private (calculate-recovery-blocks (severity uint))
    (if (is-eq severity u1)
        multiplier-minor
        (if (is-eq severity u2)
            multiplier-moderate
            (if (is-eq severity u3)
                multiplier-severe
                (if (is-eq severity u4)
                    multiplier-catastrophic
                    multiplier-life-altering))))
)

(define-private (calculate-necessity-score (severity uint) (blocks-since uint) (recovery-blocks uint))
    (let
        (
            (progress-ratio (if (> recovery-blocks u0)
                (/ (* blocks-since u100) recovery-blocks)
                u100))
            (base-score (* severity u20))
        )
        (if (>= progress-ratio u100)
            u0
            (- base-score (/ (* base-score progress-ratio) u100)))
    )
)

(define-private (determine-hat-requirement (necessity-score uint))
    (>= necessity-score u50)
)

(define-private (calculate-event-risk (event-type uint) (severity uint) (blocks-until-event uint))
    (let
        (
            (base-risk (* severity u10))
            (event-multiplier (if (is-eq event-type event-date)
                u3
                (if (is-eq event-type event-formal)
                    u2
                    u1)))
            (time-factor (if (< blocks-until-event u7) u2 u1))
        )
        (* base-risk event-multiplier time-factor)
    )
)

;; Public Functions

;; Create new haircut assessment
(define-public (create-assessment (severity-rating uint))
    (let
        (
            (assessment-id (+ (var-get assessment-counter) u1))
            (recovery-blocks (calculate-recovery-blocks severity-rating))
            (necessity-score (* severity-rating u20))
            (user-data (default-to
                { total-incidents: u0, current-assessment-id: u0, longest-recovery: u0, hat-days-accumulated: u0 }
                (map-get? user-assessments { user: tx-sender })))
        )
        (asserts! (is-valid-severity severity-rating) err-invalid-severity)
        
        ;; Store assessment
        (map-set haircut-assessments
            { assessment-id: assessment-id }
            {
                user: tx-sender,
                severity-rating: severity-rating,
                haircut-date: stacks-block-height,
                estimated-recovery-blocks: recovery-blocks,
                hat-necessity-score: necessity-score,
                current-status: "Active - Hat Recommended",
                hat-required: (determine-hat-requirement necessity-score),
                resolved: false
            }
        )
        
        ;; Initialize recovery tracking
        (map-set recovery-tracking
            { assessment-id: assessment-id }
            {
                start-block: stacks-block-height,
                target-block: (+ stacks-block-height recovery-blocks),
                current-progress: u0,
                milestones-achieved: u0,
                days-remaining: recovery-blocks
            }
        )
        
        ;; Update user tracking
        (map-set user-assessments
            { user: tx-sender }
            {
                total-incidents: (+ (get total-incidents user-data) u1),
                current-assessment-id: assessment-id,
                longest-recovery: (if (> recovery-blocks (get longest-recovery user-data))
                    recovery-blocks
                    (get longest-recovery user-data)),
                hat-days-accumulated: (+ (get hat-days-accumulated user-data) recovery-blocks)
            }
        )
        
        ;; Update counters
        (var-set assessment-counter assessment-id)
        (var-set total-assessments (+ (var-get total-assessments) u1))
        (if (determine-hat-requirement necessity-score)
            (var-set hat-recommendations (+ (var-get hat-recommendations) u1))
            true
        )
        
        (ok assessment-id)
    )
)

;; Update assessment progress
(define-public (update-progress (assessment-id uint))
    (let
        (
            (assessment (unwrap! (map-get? haircut-assessments { assessment-id: assessment-id }) err-not-found))
            (tracking (unwrap! (map-get? recovery-tracking { assessment-id: assessment-id }) err-not-found))
            (blocks-passed (- stacks-block-height (get start-block tracking)))
            (progress-percent (/ (* blocks-passed u100) (get estimated-recovery-blocks assessment)))
            (new-necessity (calculate-necessity-score 
                (get severity-rating assessment)
                blocks-passed
                (get estimated-recovery-blocks assessment)))
        )
        (asserts! (is-eq tx-sender (get user assessment)) err-unauthorized)
        (asserts! (not (get resolved assessment)) err-already-resolved)
        
        ;; Update tracking
        (map-set recovery-tracking
            { assessment-id: assessment-id }
            (merge tracking {
                current-progress: progress-percent,
                days-remaining: (if (> (get target-block tracking) stacks-block-height)
                    (- (get target-block tracking) stacks-block-height)
                    u0)
            })
        )
        
        ;; Update assessment
        (map-set haircut-assessments
            { assessment-id: assessment-id }
            (merge assessment {
                hat-necessity-score: new-necessity,
                hat-required: (determine-hat-requirement new-necessity),
                current-status: (if (>= progress-percent u100)
                    "Recovered - Hat Optional"
                    (if (>= progress-percent u75)
                        "Late Recovery - Hat Situational"
                        (if (>= progress-percent u50)
                            "Mid Recovery - Hat Advised"
                            "Early Recovery - Hat Essential"))),
                resolved: (>= progress-percent u100)
            })
        )
        
        (ok true)
    )
)

;; Schedule event and get recommendation
(define-public (schedule-event
    (assessment-id uint)
    (event-id uint)
    (event-type uint)
    (scheduled-date uint)
    (notes (string-ascii 256)))
    (let
        (
            (assessment (unwrap! (map-get? haircut-assessments { assessment-id: assessment-id }) err-not-found))
            (blocks-until (- scheduled-date stacks-block-height))
            (risk-level (calculate-event-risk event-type (get severity-rating assessment) blocks-until))
            (can-attend (< risk-level u80))
            (needs-hat (or (get hat-required assessment) (> risk-level u50)))
        )
        (asserts! (is-eq tx-sender (get user assessment)) err-unauthorized)
        (asserts! (is-valid-event-type event-type) err-invalid-rating)
        
        (map-set event-schedules
            { assessment-id: assessment-id, event-id: event-id }
            {
                event-type: event-type,
                event-date: scheduled-date,
                attendance-recommended: can-attend,
                hat-required-for-attendance: needs-hat,
                risk-level: risk-level,
                notes: notes
            }
        )
        
        (ok { can-attend: can-attend, hat-required: needs-hat, risk: risk-level })
    )
)

;; Register hat in inventory
(define-public (register-hat
    (hat-id uint)
    (style (string-ascii 64))
    (coverage uint)
    (acceptability uint)
    (occasions (list 5 uint)))
    (begin
        (asserts! (and (>= coverage u1) (<= coverage u10)) err-invalid-rating)
        (asserts! (and (>= acceptability u1) (<= acceptability u10)) err-invalid-rating)
        
        (map-set hat-inventory
            { user: tx-sender, hat-id: hat-id }
            {
                hat-style: style,
                coverage-rating: coverage,
                social-acceptability: acceptability,
                occasions-suitable: occasions,
                times-worn: u0
            }
        )
        
        (ok true)
    )
)

;; Record hat usage
(define-public (record-hat-worn (hat-id uint))
    (let
        (
            (hat (unwrap! (map-get? hat-inventory { user: tx-sender, hat-id: hat-id }) err-not-found))
        )
        (map-set hat-inventory
            { user: tx-sender, hat-id: hat-id }
            (merge hat { times-worn: (+ (get times-worn hat) u1) })
        )
        (ok true)
    )
)

;; Read-only functions

(define-read-only (get-assessment (assessment-id uint))
    (ok (map-get? haircut-assessments { assessment-id: assessment-id }))
)

(define-read-only (get-user-stats (user principal))
    (ok (map-get? user-assessments { user: user }))
)

(define-read-only (get-recovery-status (assessment-id uint))
    (ok (map-get? recovery-tracking { assessment-id: assessment-id }))
)

(define-read-only (get-event-schedule (assessment-id uint) (event-id uint))
    (ok (map-get? event-schedules { assessment-id: assessment-id, event-id: event-id }))
)

(define-read-only (get-hat-info (user principal) (hat-id uint))
    (ok (map-get? hat-inventory { user: user, hat-id: hat-id }))
)

(define-read-only (get-total-assessments)
    (ok (var-get total-assessments))
)

(define-read-only (get-hat-recommendations)
    (ok (var-get hat-recommendations))
)

(define-read-only (calculate-days-until-safe (assessment-id uint))
    (match (map-get? recovery-tracking { assessment-id: assessment-id })
        tracking (ok (get days-remaining tracking))
        (err err-not-found)
    )
)

(define-read-only (is-hat-required-now (assessment-id uint))
    (match (map-get? haircut-assessments { assessment-id: assessment-id })
        assessment (ok (get hat-required assessment))
        (err err-not-found)
    )
)

