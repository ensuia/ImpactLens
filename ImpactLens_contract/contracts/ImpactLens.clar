;; ImpactLens - Charitable Organization Transparency and Impact Evaluation
;; Evaluates charitable-organization transparency, fund utilization efficiency,
;; and measurable outcome reporting on the Stacks blockchain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-ORG-NOT-FOUND         (err u101))
(define-constant ERR-ORG-ALREADY-EXISTS    (err u102))
(define-constant ERR-REPORT-NOT-FOUND      (err u103))
(define-constant ERR-OUTCOME-NOT-FOUND     (err u104))
(define-constant ERR-INVALID-SCORE        (err u105))
(define-constant ERR-INVALID-AMOUNT       (err u106))
(define-constant ERR-ALREADY-VERIFIED     (err u107))
(define-constant ERR-NOT-REGISTERED       (err u108))
(define-constant ERR-INVALID-PERIOD       (err u109))
(define-constant ERR-DUPLICATE-REPORT     (err u110))
(define-constant ERR-VERIFIER-EXISTS      (err u111))
(define-constant ERR-VERIFIER-NOT-FOUND   (err u112))
(define-constant ERR-INVALID-RATING       (err u113))
(define-constant ERR-SELF-REVIEW          (err u114))

;; Score and rating bounds
(define-constant MAX-SCORE        u100)
(define-constant MIN-SCORE        u0)
(define-constant MAX-RATING       u5)
(define-constant MIN-RATING       u1)

;; Transparency tiers (thresholds as percentages of total funds)
(define-constant OVERHEAD-EXCELLENT  u10)  ;; <= 10% overhead
(define-constant OVERHEAD-GOOD       u20)  ;; <= 20% overhead
(define-constant OVERHEAD-FAIR       u35)  ;; <= 35% overhead

;; Organization status codes
(define-constant STATUS-PENDING   u0)
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-REVOKED   u3)

;; Report types
(define-constant REPORT-ANNUAL    u1)
(define-constant REPORT-QUARTERLY u2)
(define-constant REPORT-PROJECT   u3)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var org-count        uint u0)
(define-data-var report-count     uint u0)
(define-data-var outcome-count    uint u0)
(define-data-var verifier-count   uint u0)

;; Registered charitable organizations
(define-map organizations
  { org-id: uint }
  {
    name:               (string-ascii 100),
    description:        (string-ascii 500),
    website:            (string-ascii 200),
    mission:            (string-ascii 300),
    registration-num:   (string-ascii 50),
    owner:              principal,
    status:             uint,
    registered-at:      uint,
    total-funds-in:     uint,
    total-funds-out:    uint,
    overhead-spent:     uint,
    transparency-score: uint,
    efficiency-score:   uint,
    impact-score:       uint,
    composite-score:    uint,
    report-count:       uint,
    outcome-count:      uint,
    review-count:       uint,
    cumulative-rating:  uint
  }
)

;; Map principal -> org-id for ownership lookups
(define-map principal-to-org
  { owner: principal }
  { org-id: uint }
)

;; Fund utilization reports submitted by organizations
(define-map fund-reports
  { report-id: uint }
  {
    org-id:               uint,
    report-type:          uint,
    fiscal-period:        (string-ascii 20),
    total-received:       uint,
    program-expenses:     uint,
    admin-expenses:       uint,
    fundraising-expenses: uint,
    submitted-at:         uint,
    verified:             bool,
    verified-by:          (optional principal),
    verified-at:          (optional uint),
    ipfs-hash:            (string-ascii 64),
    notes:                (string-ascii 500)
  }
)

;; Prevent duplicate reports per org per period
(define-map org-period-report
  { org-id: uint, fiscal-period: (string-ascii 20), report-type: uint }
  { report-id: uint }
)

;; Measurable outcome entries
(define-map outcomes
  { outcome-id: uint }
  {
    org-id:          uint,
    report-id:       (optional uint),
    title:           (string-ascii 150),
    description:     (string-ascii 500),
    metric-name:     (string-ascii 100),
    target-value:    uint,
    achieved-value:  uint,
    unit:            (string-ascii 50),
    period:          (string-ascii 20),
    submitted-at:    uint,
    verified:        bool,
    verified-by:     (optional principal),
    achievement-pct: uint
  }
)

;; Accredited verifiers (auditors, watchdogs)
(define-map verifiers
  { verifier: principal }
  {
    verifier-id:        uint,
    name:               (string-ascii 100),
    credentials:        (string-ascii 300),
    active:             bool,
    added-at:           uint,
    verifications-done: uint
  }
)

;; Community reviews of organizations
(define-map org-reviews
  { org-id: uint, reviewer: principal }
  {
    rating:      uint,
    comment:     (string-ascii 400),
    reviewed-at: uint
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-verifier (who principal))
  (match (map-get? verifiers { verifier: who })
    entry (get active entry)
    false
  )
)

(define-private (is-org-owner (org-id uint) (who principal))
  (match (map-get? organizations { org-id: org-id })
    org (is-eq (get owner org) who)
    false
  )
)

;; Calculate percentage: (numerator * 100) / denominator, returns 0 if denom is 0
(define-private (safe-pct (numerator uint) (denominator uint))
  (if (is-eq denominator u0)
    u0
    (/ (* numerator u100) denominator)
  )
)

;; Clamp a value to [0, MAX-SCORE]
(define-private (clamp-score (val uint))
  (if (> val MAX-SCORE) MAX-SCORE val)
)

;; Compute transparency score based on documentation and reporting consistency
(define-private (calc-transparency-score
    (has-ipfs bool)
    (is-verified bool)
    (report-cnt uint))
  (let (
    (base      (if has-ipfs u60 u20))
    (ver-bonus (if is-verified u30 u0))
    (rep-bonus (if (>= report-cnt u4) u10
                 (if (>= report-cnt u2) u5 u0)))
  )
    (clamp-score (+ base ver-bonus rep-bonus))
  )
)

;; Compute efficiency score from overhead ratio
(define-private (calc-efficiency-score (overhead-pct uint))
  (if (<= overhead-pct OVERHEAD-EXCELLENT)
    u100
    (if (<= overhead-pct OVERHEAD-GOOD)
      u80
      (if (<= overhead-pct OVERHEAD-FAIR)
        u55
        u25
      )
    )
  )
)

;; Compute impact score from average outcome achievement percentage
(define-private (calc-impact-score (avg-achievement uint))
  (clamp-score avg-achievement)
)

;; Weighted composite: transparency 30%, efficiency 40%, impact 30%
(define-private (calc-composite
    (t-score uint)
    (e-score uint)
    (i-score uint))
  (/ (+ (* t-score u30) (* e-score u40) (* i-score u30)) u100)
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Add an accredited verifier
(define-public (add-verifier
    (verifier-principal principal)
    (name (string-ascii 100))
    (credentials (string-ascii 300)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? verifiers { verifier: verifier-principal })) ERR-VERIFIER-EXISTS)
    (let ((vid (+ (var-get verifier-count) u1)))
      (var-set verifier-count vid)
      (map-set verifiers
        { verifier: verifier-principal }
        {
          verifier-id:        vid,
          name:               name,
          credentials:        credentials,
          active:             true,
          added-at:           stacks-block-height,
          verifications-done: u0
        }
      )
      (ok vid)
    )
  )
)

;; Deactivate a verifier
(define-public (deactivate-verifier (verifier-principal principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? verifiers { verifier: verifier-principal })
      entry
        (begin
          (map-set verifiers
            { verifier: verifier-principal }
            (merge entry { active: false })
          )
          (ok true)
        )
      ERR-VERIFIER-NOT-FOUND
    )
  )
)

;; Update organization status (contract owner only)
(define-public (set-org-status (org-id uint) (new-status uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-REVOKED) ERR-INVALID-SCORE)
    (match (map-get? organizations { org-id: org-id })
      org
        (begin
          (map-set organizations
            { org-id: org-id }
            (merge org { status: new-status })
          )
          (ok true)
        )
      ERR-ORG-NOT-FOUND
    )
  )
)

;; ============================================================
;; ORGANIZATION REGISTRATION
;; ============================================================

(define-public (register-organization
    (name             (string-ascii 100))
    (description      (string-ascii 500))
    (website          (string-ascii 200))
    (mission          (string-ascii 300))
    (registration-num (string-ascii 50)))
  (begin
    (asserts! (is-none (map-get? principal-to-org { owner: tx-sender })) ERR-ORG-ALREADY-EXISTS)
    (let ((oid (+ (var-get org-count) u1)))
      (var-set org-count oid)
      (map-set organizations
        { org-id: oid }
        {
          name:               name,
          description:        description,
          website:            website,
          mission:            mission,
          registration-num:   registration-num,
          owner:              tx-sender,
          status:             STATUS-PENDING,
          registered-at:      stacks-block-height,
          total-funds-in:     u0,
          total-funds-out:    u0,
          overhead-spent:     u0,
          transparency-score: u0,
          efficiency-score:   u0,
          impact-score:       u0,
          composite-score:    u0,
          report-count:       u0,
          outcome-count:      u0,
          review-count:       u0,
          cumulative-rating:  u0
        }
      )
      (map-set principal-to-org
        { owner: tx-sender }
        { org-id: oid }
      )
      (ok oid)
    )
  )
)

;; Update organization profile (owner only)
(define-public (update-org-profile
    (org-id      uint)
    (description (string-ascii 500))
    (website     (string-ascii 200))
    (mission     (string-ascii 300)))
  (begin
    (asserts! (is-org-owner org-id tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? organizations { org-id: org-id })
      org
        (begin
          (map-set organizations
            { org-id: org-id }
            (merge org {
              description: description,
              website:     website,
              mission:     mission
            })
          )
          (ok true)
        )
      ERR-ORG-NOT-FOUND
    )
  )
)

;; ============================================================
;; FUND UTILIZATION REPORTS
;; ============================================================

(define-public (submit-fund-report
    (org-id               uint)
    (report-type          uint)
    (fiscal-period        (string-ascii 20))
    (total-received       uint)
    (program-expenses     uint)
    (admin-expenses       uint)
    (fundraising-expenses uint)
    (ipfs-hash            (string-ascii 64))
    (notes                (string-ascii 500)))
  (begin
    (asserts! (is-org-owner org-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= report-type REPORT-ANNUAL) ERR-INVALID-PERIOD)
    (asserts! (<= report-type REPORT-PROJECT) ERR-INVALID-PERIOD)
    (asserts!
      (is-none (map-get? org-period-report
        { org-id: org-id, fiscal-period: fiscal-period, report-type: report-type }))
      ERR-DUPLICATE-REPORT)
    (asserts! (> total-received u0) ERR-INVALID-AMOUNT)
    (let (
      (total-out (+ program-expenses admin-expenses fundraising-expenses))
      (rid       (+ (var-get report-count) u1))
    )
      (asserts! (<= total-out total-received) ERR-INVALID-AMOUNT)
      (var-set report-count rid)
      (map-set fund-reports
        { report-id: rid }
        {
          org-id:               org-id,
          report-type:          report-type,
          fiscal-period:        fiscal-period,
          total-received:       total-received,
          program-expenses:     program-expenses,
          admin-expenses:       admin-expenses,
          fundraising-expenses: fundraising-expenses,
          submitted-at:         stacks-block-height,
          verified:             false,
          verified-by:          none,
          verified-at:          none,
          ipfs-hash:            ipfs-hash,
          notes:                notes
        }
      )
      (map-set org-period-report
        { org-id: org-id, fiscal-period: fiscal-period, report-type: report-type }
        { report-id: rid }
      )
      ;; Update cumulative org financials and recalculate scores
      (match (map-get? organizations { org-id: org-id })
        org
          (let (
            (new-funds-in  (+ (get total-funds-in org) total-received))
            (new-overhead  (+ (get overhead-spent org) admin-expenses fundraising-expenses))
            (new-rep-cnt   (+ (get report-count org) u1))
            (has-ipfs      (not (is-eq ipfs-hash "")))
            (overhead-pct  (safe-pct (+ admin-expenses fundraising-expenses) total-received))
            (e-score       (calc-efficiency-score overhead-pct))
            (t-score       (calc-transparency-score has-ipfs false new-rep-cnt))
            (i-score       (get impact-score org))
            (comp          (calc-composite t-score e-score i-score))
          )
            (map-set organizations
              { org-id: org-id }
              (merge org {
                total-funds-in:     new-funds-in,
                total-funds-out:    (+ (get total-funds-out org) total-out),
                overhead-spent:     new-overhead,
                transparency-score: t-score,
                efficiency-score:   e-score,
                composite-score:    comp,
                report-count:       new-rep-cnt
              })
            )
            (ok rid)
          )
        ERR-ORG-NOT-FOUND
      )
    )
  )
)

;; Verifier audits and approves a fund report
(define-public (verify-fund-report (report-id uint))
  (begin
    (asserts! (is-verifier tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? fund-reports { report-id: report-id })
      report
        (begin
          (asserts! (not (get verified report)) ERR-ALREADY-VERIFIED)
          (map-set fund-reports
            { report-id: report-id }
            (merge report {
              verified:    true,
              verified-by: (some tx-sender),
              verified-at: (some stacks-block-height)
            })
          )
          ;; Increment verifier stats
          (match (map-get? verifiers { verifier: tx-sender })
            ver
              (map-set verifiers
                { verifier: tx-sender }
                (merge ver { verifications-done: (+ (get verifications-done ver) u1) })
              )
            false
          )
          ;; Recalculate org transparency score now that report is verified
          (match (map-get? organizations { org-id: (get org-id report) })
            org
              (let (
                (t-score (calc-transparency-score
                           (not (is-eq (get ipfs-hash report) ""))
                           true
                           (get report-count org)))
                (e-score (get efficiency-score org))
                (i-score (get impact-score org))
                (comp    (calc-composite t-score e-score i-score))
              )
                (map-set organizations
                  { org-id: (get org-id report) }
                  (merge org {
                    transparency-score: t-score,
                    composite-score:    comp
                  })
                )
                (ok true)
              )
            ERR-ORG-NOT-FOUND
          )
        )
      ERR-REPORT-NOT-FOUND
    )
  )
)

;; ============================================================
;; OUTCOME REPORTING
;; ============================================================

(define-public (submit-outcome
    (org-id         uint)
    (report-id      (optional uint))
    (title          (string-ascii 150))
    (description    (string-ascii 500))
    (metric-name    (string-ascii 100))
    (target-value   uint)
    (achieved-value uint)
    (unit           (string-ascii 50))
    (period         (string-ascii 20)))
  (begin
    (asserts! (is-org-owner org-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> target-value u0) ERR-INVALID-AMOUNT)
    (let (
      (oid     (+ (var-get outcome-count) u1))
      (ach-pct (safe-pct achieved-value target-value))
    )
      (var-set outcome-count oid)
      (map-set outcomes
        { outcome-id: oid }
        {
          org-id:          org-id,
          report-id:       report-id,
          title:           title,
          description:     description,
          metric-name:     metric-name,
          target-value:    target-value,
          achieved-value:  achieved-value,
          unit:            unit,
          period:          period,
          submitted-at:    stacks-block-height,
          verified:        false,
          verified-by:     none,
          achievement-pct: (clamp-score ach-pct)
        }
      )
      ;; Update org impact score: rolling average of achievement percentages
      (match (map-get? organizations { org-id: org-id })
        org
          (let (
            (old-cnt     (get outcome-count org))
            (old-i-score (get impact-score org))
            ;; Rolling average
            (new-i-score (/ (+ (* old-i-score old-cnt) (clamp-score ach-pct))
                            (+ old-cnt u1)))
            (t-score     (get transparency-score org))
            (e-score     (get efficiency-score org))
            (comp        (calc-composite t-score e-score new-i-score))
          )
            (map-set organizations
              { org-id: org-id }
              (merge org {
                outcome-count:   (+ old-cnt u1),
                impact-score:    new-i-score,
                composite-score: comp
              })
            )
            (ok oid)
          )
        ERR-ORG-NOT-FOUND
      )
    )
  )
)

;; Verifier confirms an outcome
(define-public (verify-outcome (outcome-id uint))
  (begin
    (asserts! (is-verifier tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? outcomes { outcome-id: outcome-id })
      outcome
        (begin
          (asserts! (not (get verified outcome)) ERR-ALREADY-VERIFIED)
          (map-set outcomes
            { outcome-id: outcome-id }
            (merge outcome {
              verified:    true,
              verified-by: (some tx-sender)
            })
          )
          (match (map-get? verifiers { verifier: tx-sender })
            ver
              (map-set verifiers
                { verifier: tx-sender }
                (merge ver { verifications-done: (+ (get verifications-done ver) u1) })
              )
            false
          )
          (ok true)
        )
      ERR-OUTCOME-NOT-FOUND
    )
  )
)

;; ============================================================
;; COMMUNITY REVIEWS
;; ============================================================

(define-public (submit-review
    (org-id  uint)
    (rating  uint)
    (comment (string-ascii 400)))
  (begin
    (asserts! (not (is-org-owner org-id tx-sender)) ERR-SELF-REVIEW)
    (asserts! (>= rating MIN-RATING) ERR-INVALID-RATING)
    (asserts! (<= rating MAX-RATING) ERR-INVALID-RATING)
    (match (map-get? organizations { org-id: org-id })
      org
        (let (
          (existing      (map-get? org-reviews { org-id: org-id, reviewer: tx-sender }))
          (old-rating    (match existing e (get rating e) u0))
          (old-rev-cnt   (get review-count org))
          (is-new-review (is-none existing))
          (new-rev-cnt   (if is-new-review (+ old-rev-cnt u1) old-rev-cnt))
          (new-cumulative
            (if is-new-review
              (+ (get cumulative-rating org) rating)
              (+ (- (get cumulative-rating org) old-rating) rating)))
        )
          (map-set org-reviews
            { org-id: org-id, reviewer: tx-sender }
            {
              rating:      rating,
              comment:     comment,
              reviewed-at: stacks-block-height
            }
          )
          (map-set organizations
            { org-id: org-id }
            (merge org {
              review-count:      new-rev-cnt,
              cumulative-rating: new-cumulative
            })
          )
          (ok true)
        )
      ERR-ORG-NOT-FOUND
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get full organization profile
(define-read-only (get-organization (org-id uint))
  (map-get? organizations { org-id: org-id })
)

;; Get org-id by owner principal
(define-read-only (get-org-by-owner (owner principal))
  (map-get? principal-to-org { owner: owner })
)

;; Get a fund report by ID
(define-read-only (get-fund-report (report-id uint))
  (map-get? fund-reports { report-id: report-id })
)

;; Get the report-id for a specific org/period/type combination
(define-read-only (get-report-for-period
    (org-id        uint)
    (fiscal-period (string-ascii 20))
    (report-type   uint))
  (map-get? org-period-report
    { org-id: org-id, fiscal-period: fiscal-period, report-type: report-type })
)

;; Get an outcome by ID
(define-read-only (get-outcome (outcome-id uint))
  (map-get? outcomes { outcome-id: outcome-id })
)

;; Get a community review
(define-read-only (get-review (org-id uint) (reviewer principal))
  (map-get? org-reviews { org-id: org-id, reviewer: reviewer })
)

;; Get verifier information
(define-read-only (get-verifier (verifier-principal principal))
  (map-get? verifiers { verifier: verifier-principal })
)

;; Get the current global counters
(define-read-only (get-counters)
  {
    orgs:      (var-get org-count),
    reports:   (var-get report-count),
    outcomes:  (var-get outcome-count),
    verifiers: (var-get verifier-count)
  }
)

;; Compute an average community rating for an org (scaled x100 for two decimal precision)
(define-read-only (get-avg-rating (org-id uint))
  (match (map-get? organizations { org-id: org-id })
    org
      (let ((rev-cnt (get review-count org)))
        (if (is-eq rev-cnt u0)
          (ok u0)
          (ok (/ (* (get cumulative-rating org) u100) rev-cnt))
        )
      )
    ERR-ORG-NOT-FOUND
  )
)

;; Summarize all scores and financial data for an organization
(define-read-only (get-impact-summary (org-id uint))
  (match (map-get? organizations { org-id: org-id })
    org
      (ok {
        org-id:             org-id,
        name:               (get name org),
        status:             (get status org),
        transparency-score: (get transparency-score org),
        efficiency-score:   (get efficiency-score org),
        impact-score:       (get impact-score org),
        composite-score:    (get composite-score org),
        total-funds-in:     (get total-funds-in org),
        total-funds-out:    (get total-funds-out org),
        overhead-spent:     (get overhead-spent org),
        report-count:       (get report-count org),
        outcome-count:      (get outcome-count org),
        review-count:       (get review-count org),
        overhead-pct:       (safe-pct (get overhead-spent org) (get total-funds-in org))
      })
    ERR-ORG-NOT-FOUND
  )
)

;; Determine the transparency tier label based on overhead percentage
(define-read-only (get-transparency-tier (org-id uint))
  (match (map-get? organizations { org-id: org-id })
    org
      (let ((overhead-pct (safe-pct (get overhead-spent org) (get total-funds-in org))))
        (ok
          (if (<= overhead-pct OVERHEAD-EXCELLENT)
            "Excellent"
            (if (<= overhead-pct OVERHEAD-GOOD)
              "Good"
              (if (<= overhead-pct OVERHEAD-FAIR)
                "Fair"
                "Poor"
              )
            )
          )
        )
      )
    ERR-ORG-NOT-FOUND
  )
)

;; Check whether a fund report has been independently verified
(define-read-only (is-report-verified (report-id uint))
  (match (map-get? fund-reports { report-id: report-id })
    report (ok (get verified report))
    ERR-REPORT-NOT-FOUND
  )
)

;; Check whether an outcome has been independently verified
(define-read-only (is-outcome-verified (outcome-id uint))
  (match (map-get? outcomes { outcome-id: outcome-id })
    outcome (ok (get verified outcome))
    ERR-OUTCOME-NOT-FOUND
  )
)
