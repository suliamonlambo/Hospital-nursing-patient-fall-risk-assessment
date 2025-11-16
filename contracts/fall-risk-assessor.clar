;; Hospital Nursing Patient Fall Risk Assessment Contract
;; Assess patient fall risk, implement prevention interventions, monitor compliance,
;; track fall incidents, and reduce injuries

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-risk-level (err u105))

;; Risk scoring points
(define-constant points-fall-history u4)
(define-constant points-cognitive-impairment u3)
(define-constant points-mobility-limitation u3)
(define-constant points-high-risk-meds u2)
(define-constant points-age-65-74 u1)
(define-constant points-age-75-plus u2)
(define-constant points-environmental u1)

;; Risk level thresholds
(define-constant low-risk-max u3)
(define-constant moderate-risk-max u7)

;; Data Variables
(define-data-var patient-counter uint u0)
(define-data-var assessment-counter uint u0)
(define-data-var intervention-counter uint u0)
(define-data-var incident-counter uint u0)
(define-data-var total-falls uint u0)
(define-data-var authorized-providers (list 20 principal) (list))

;; Data Maps

;; Patient registry
(define-map patients
  { patient-id: uint }
  {
    patient-name: (string-ascii 100),
    age: uint,
    admission-date: uint,
    current-risk-level: (string-ascii 20),
    current-risk-score: uint,
    assessment-count: uint,
    fall-count: uint,
    registered-by: principal,
    registered-at: uint,
    last-assessment: uint,
    active: bool
  }
)

;; Fall risk assessments
(define-map assessments
  { assessment-id: uint }
  {
    patient-id: uint,
    fall-history: bool,
    cognitive-impairment: bool,
    mobility-limitation: bool,
    high-risk-medications: bool,
    environmental-risks: bool,
    age-factor-points: uint,
    total-score: uint,
    risk-level: (string-ascii 20),
    assessed-by: principal,
    assessed-at: uint,
    notes: (string-ascii 200)
  }
)

;; Prevention interventions
(define-map interventions
  { intervention-id: uint }
  {
    patient-id: uint,
    intervention-type: (string-ascii 100),
    risk-level-target: (string-ascii 20),
    implementation-status: (string-ascii 20),
    compliance-rate: uint,
    assigned-by: principal,
    assigned-at: uint,
    last-review: uint,
    effective: bool
  }
)

;; Fall incidents
(define-map incidents
  { incident-id: uint }
  {
    patient-id: uint,
    incident-location: (string-ascii 100),
    circumstances: (string-ascii 200),
    injury-severity: uint,  ;; 0=none, 1=minor, 2=moderate, 3=severe
    contributing-factors: (string-ascii 200),
    reported-by: principal,
    reported-at: uint,
    follow-up-completed: bool
  }
)

;; Unit statistics
(define-map unit-stats
  { unit-name: (string-ascii 50) }
  {
    total-patients: uint,
    high-risk-count: uint,
    total-falls: uint,
    falls-with-injury: uint,
    assessment-completion-rate: uint,
    last-updated: uint
  }
)

;; Authorization functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-provider)
  (or 
    (is-contract-owner)
    (is-some (index-of (var-get authorized-providers) tx-sender))
  )
)

(define-public (authorize-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-none (index-of (var-get authorized-providers) provider)) err-already-exists)
    (var-set authorized-providers 
      (unwrap-panic (as-max-len? (append (var-get authorized-providers) provider) u20)))
    (ok true)
  )
)

(define-public (remove-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set authorized-providers 
      (filter is-not-provider (var-get authorized-providers)))
    (ok true)
  )
)

(define-private (is-not-provider (provider principal))
  (not (is-eq provider tx-sender))
)

;; Patient management functions

(define-public (register-patient
  (patient-name (string-ascii 100))
  (age uint)
  (admission-date uint))
  (let
    (
      (patient-id (+ (var-get patient-counter) u1))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (> age u0) err-invalid-input)
    
    (map-set patients
      { patient-id: patient-id }
      {
        patient-name: patient-name,
        age: age,
        admission-date: admission-date,
        current-risk-level: "not-assessed",
        current-risk-score: u0,
        assessment-count: u0,
        fall-count: u0,
        registered-by: tx-sender,
        registered-at: block-height,
        last-assessment: u0,
        active: true
      }
    )
    
    (var-set patient-counter patient-id)
    (ok patient-id)
  )
)

;; Assessment functions

(define-private (calculate-age-points (age uint))
  (if (>= age u75)
      points-age-75-plus
      (if (>= age u65)
          points-age-65-74
          u0))
)

(define-private (calculate-risk-score
  (fall-history bool)
  (cognitive-impairment bool)
  (mobility-limitation bool)
  (high-risk-meds bool)
  (environmental-risks bool)
  (age-points uint))
  (+ 
    (if fall-history points-fall-history u0)
    (if cognitive-impairment points-cognitive-impairment u0)
    (if mobility-limitation points-mobility-limitation u0)
    (if high-risk-meds points-high-risk-meds u0)
    (if environmental-risks points-environmental u0)
    age-points)
)

(define-private (classify-risk-level (score uint))
  (if (<= score low-risk-max)
      "low"
      (if (<= score moderate-risk-max)
          "moderate"
          "high"))
)

(define-public (conduct-fall-risk-assessment
  (patient-id uint)
  (fall-history bool)
  (cognitive-impairment bool)
  (mobility-limitation bool)
  (high-risk-meds bool)
  (environmental-risks bool)
  (notes (string-ascii 200)))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
      (assessment-id (+ (var-get assessment-counter) u1))
      (age-points (calculate-age-points (get age patient)))
      (total-score (calculate-risk-score 
                     fall-history 
                     cognitive-impairment 
                     mobility-limitation 
                     high-risk-meds 
                     environmental-risks 
                     age-points))
      (risk-level (classify-risk-level total-score))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (get active patient) err-invalid-input)
    
    ;; Record assessment
    (map-set assessments
      { assessment-id: assessment-id }
      {
        patient-id: patient-id,
        fall-history: fall-history,
        cognitive-impairment: cognitive-impairment,
        mobility-limitation: mobility-limitation,
        high-risk-medications: high-risk-meds,
        environmental-risks: environmental-risks,
        age-factor-points: age-points,
        total-score: total-score,
        risk-level: risk-level,
        assessed-by: tx-sender,
        assessed-at: block-height,
        notes: notes
      }
    )
    
    ;; Update patient record
    (map-set patients
      { patient-id: patient-id }
      (merge patient {
        current-risk-level: risk-level,
        current-risk-score: total-score,
        assessment-count: (+ (get assessment-count patient) u1),
        last-assessment: block-height
      })
    )
    
    (var-set assessment-counter assessment-id)
    (ok {
      assessment-id: assessment-id,
      risk-score: total-score,
      risk-level: risk-level
    })
  )
)

(define-public (update-patient-age (patient-id uint) (new-age uint))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (> new-age u0) err-invalid-input)
    
    (map-set patients
      { patient-id: patient-id }
      (merge patient { age: new-age })
    )
    (ok true)
  )
)

;; Intervention functions

(define-public (assign-prevention-intervention
  (patient-id uint)
  (intervention-type (string-ascii 100))
  (risk-level-target (string-ascii 20)))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
      (intervention-id (+ (var-get intervention-counter) u1))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (get active patient) err-invalid-input)
    
    (map-set interventions
      { intervention-id: intervention-id }
      {
        patient-id: patient-id,
        intervention-type: intervention-type,
        risk-level-target: risk-level-target,
        implementation-status: "assigned",
        compliance-rate: u0,
        assigned-by: tx-sender,
        assigned-at: block-height,
        last-review: block-height,
        effective: true
      }
    )
    
    (var-set intervention-counter intervention-id)
    (ok intervention-id)
  )
)

(define-public (update-intervention-status
  (intervention-id uint)
  (new-status (string-ascii 20)))
  (let
    (
      (intervention (unwrap! (map-get? interventions { intervention-id: intervention-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    
    (map-set interventions
      { intervention-id: intervention-id }
      (merge intervention {
        implementation-status: new-status,
        last-review: block-height
      })
    )
    (ok true)
  )
)

(define-public (record-compliance
  (intervention-id uint)
  (compliance-percentage uint))
  (let
    (
      (intervention (unwrap! (map-get? interventions { intervention-id: intervention-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (<= compliance-percentage u100) err-invalid-input)
    
    (map-set interventions
      { intervention-id: intervention-id }
      (merge intervention {
        compliance-rate: compliance-percentage,
        last-review: block-height
      })
    )
    (ok true)
  )
)

;; Incident management

(define-public (report-fall-incident
  (patient-id uint)
  (location (string-ascii 100))
  (circumstances (string-ascii 200))
  (injury-severity uint)
  (contributing-factors (string-ascii 200)))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
      (incident-id (+ (var-get incident-counter) u1))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (<= injury-severity u3) err-invalid-input)
    
    ;; Record incident
    (map-set incidents
      { incident-id: incident-id }
      {
        patient-id: patient-id,
        incident-location: location,
        circumstances: circumstances,
        injury-severity: injury-severity,
        contributing-factors: contributing-factors,
        reported-by: tx-sender,
        reported-at: block-height,
        follow-up-completed: false
      }
    )
    
    ;; Update patient fall count
    (map-set patients
      { patient-id: patient-id }
      (merge patient {
        fall-count: (+ (get fall-count patient) u1)
      })
    )
    
    (var-set incident-counter incident-id)
    (var-set total-falls (+ (var-get total-falls) u1))
    (ok incident-id)
  )
)

(define-public (complete-incident-follow-up (incident-id uint))
  (let
    (
      (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    
    (map-set incidents
      { incident-id: incident-id }
      (merge incident { follow-up-completed: true })
    )
    (ok true)
  )
)

;; Unit statistics management

(define-public (update-unit-statistics
  (unit-name (string-ascii 50))
  (total-patients uint)
  (high-risk-count uint)
  (unit-total-falls uint)
  (falls-with-injury uint)
  (completion-rate uint))
  (begin
    (asserts! (is-authorized-provider) err-unauthorized)
    (asserts! (<= completion-rate u100) err-invalid-input)
    
    (map-set unit-stats
      { unit-name: unit-name }
      {
        total-patients: total-patients,
        high-risk-count: high-risk-count,
        total-falls: unit-total-falls,
        falls-with-injury: falls-with-injury,
        assessment-completion-rate: completion-rate,
        last-updated: block-height
      }
    )
    (ok true)
  )
)

;; Query functions

(define-read-only (get-patient-details (patient-id uint))
  (ok (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
)

(define-read-only (get-assessment-details (assessment-id uint))
  (ok (unwrap! (map-get? assessments { assessment-id: assessment-id }) err-not-found))
)

(define-read-only (get-intervention-details (intervention-id uint))
  (ok (unwrap! (map-get? interventions { intervention-id: intervention-id }) err-not-found))
)

(define-read-only (get-incident-details (incident-id uint))
  (ok (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
)

(define-read-only (get-unit-statistics (unit-name (string-ascii 50)))
  (ok (unwrap! (map-get? unit-stats { unit-name: unit-name }) err-not-found))
)

(define-read-only (get-patient-risk-profile (patient-id uint))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
    )
    (ok {
      risk-level: (get current-risk-level patient),
      risk-score: (get current-risk-score patient),
      assessment-count: (get assessment-count patient),
      fall-count: (get fall-count patient),
      last-assessment: (get last-assessment patient)
    })
  )
)

(define-read-only (get-total-patients)
  (ok (var-get patient-counter))
)

(define-read-only (get-total-assessments)
  (ok (var-get assessment-counter))
)

(define-read-only (get-total-interventions)
  (ok (var-get intervention-counter))
)

(define-read-only (get-total-incidents)
  (ok (var-get incident-counter))
)

(define-read-only (get-total-falls)
  (ok (var-get total-falls))
)

(define-read-only (is-provider-authorized (provider principal))
  (ok (or 
    (is-eq provider contract-owner)
    (is-some (index-of (var-get authorized-providers) provider))
  ))
)

(define-read-only (calculate-patient-risk-score-preview
  (age uint)
  (fall-history bool)
  (cognitive-impairment bool)
  (mobility-limitation bool)
  (high-risk-meds bool)
  (environmental-risks bool))
  (let
    (
      (age-points (calculate-age-points age))
      (total-score (calculate-risk-score 
                     fall-history 
                     cognitive-impairment 
                     mobility-limitation 
                     high-risk-meds 
                     environmental-risks 
                     age-points))
      (risk-level (classify-risk-level total-score))
    )
    (ok {
      score: total-score,
      level: risk-level,
      age-points: age-points
    })
  )
)

;; Administrative functions

(define-public (deactivate-patient (patient-id uint))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    
    (map-set patients
      { patient-id: patient-id }
      (merge patient { active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-patient (patient-id uint))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    
    (map-set patients
      { patient-id: patient-id }
      (merge patient { active: true })
    )
    (ok true)
  )
)

(define-public (mark-intervention-ineffective (intervention-id uint))
  (let
    (
      (intervention (unwrap! (map-get? interventions { intervention-id: intervention-id }) err-not-found))
    )
    (asserts! (is-authorized-provider) err-unauthorized)
    
    (map-set interventions
      { intervention-id: intervention-id }
      (merge intervention { effective: false })
    )
    (ok true)
  )
)


;; title: fall-risk-assessor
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

