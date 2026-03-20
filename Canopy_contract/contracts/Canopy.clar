;; Canopy - Timber Origin and Sustainable Forestry Verification
;; Links every board to a GPS-tagged harvest and replanting record
;; Every harvest event, replanting record, and board/lumber unit is tracked
;; on-chain for full chain-of-custody transparency.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-PARAMS        (err u103))
(define-constant ERR-INVALID-STATUS        (err u104))
(define-constant ERR-HARVEST-NOT-VERIFIED  (err u105))
(define-constant ERR-REPLANT-REQUIRED      (err u106))
(define-constant ERR-ALREADY-CERTIFIED     (err u107))
(define-constant ERR-BATCH-FULL            (err u108))

;; Harvest status codes
(define-constant STATUS-PENDING   u0)
(define-constant STATUS-VERIFIED  u1)
(define-constant STATUS-REJECTED  u2)

;; Sustainability rating (1 = low, 5 = highest)
(define-constant MIN-RATING u1)
(define-constant MAX-RATING u5)

;; Max boards per harvest batch
(define-constant MAX-BOARDS-PER-HARVEST u10000)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var next-harvest-id   uint u1)
(define-data-var next-replant-id   uint u1)
(define-data-var next-board-id     uint u1)

(define-data-var total-harvests    uint u0)
(define-data-var total-replants    uint u0)
(define-data-var total-boards      uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Registered forestry operators (companies / individuals licensed to harvest)
(define-map operators
  { operator: principal }
  {
    name:           (string-ascii 80),
    license-number: (string-ascii 40),
    registered-at:  uint,
    active:         bool
  }
)

;; Certified auditors who can verify harvests
(define-map auditors
  { auditor: principal }
  {
    name:         (string-ascii 80),
    certified-at: uint,
    active:       bool
  }
)

;; Harvest events - one record per GPS-tagged logging operation
;; GPS coordinates stored as signed microdegrees (integer * 1,000,000)
;; e.g. latitude 47.123456 => 47123456, longitude -122.654321 => -122654321
(define-map harvests
  { harvest-id: uint }
  {
    operator:        principal,
    latitude:        int,
    longitude:       int,
    location-name:   (string-ascii 120),
    species:         (string-ascii 60),
    volume-cubic-m:  uint,           ;; cubic metres * 1000 (3 decimal precision)
    harvest-date:    uint,           ;; block height used as on-chain timestamp
    status:          uint,           ;; 0=pending, 1=verified, 2=rejected
    auditor:         (optional principal),
    verified-at:     (optional uint),
    rejection-note:  (optional (string-ascii 200)),
    board-count:     uint,           ;; number of boards minted from this harvest
    replant-id:      (optional uint) ;; linked replanting record
  }
)

;; Replanting records - prove that trees were replanted after harvest
(define-map replants
  { replant-id: uint }
  {
    harvest-id:            uint,
    operator:              principal,
    latitude:              int,
    longitude:             int,
    location-name:         (string-ascii 120),
    species:               (string-ascii 60),
    seedlings-planted:     uint,
    replant-date:          uint,
    sustainability-rating: uint,    ;; 1-5 auditor-assigned score
    auditor:               (optional principal),
    verified:              bool,
    notes:                 (string-ascii 200)
  }
)

;; Individual board / lumber unit records
;; Dimensions in millimetres
(define-map boards
  { board-id: uint }
  {
    harvest-id:     uint,
    replant-id:     (optional uint),
    owner:          principal,
    species:        (string-ascii 60),
    length-mm:      uint,
    width-mm:       uint,
    thickness-mm:   uint,
    grade:          (string-ascii 20),  ;; e.g. "FAS", "Select", "No.1 Common"
    minted-at:      uint,
    certified:      bool,
    cert-issued-at: (optional uint),
    transferred-at: (optional uint),
    previous-owner: (optional principal)
  }
)

;; Lookup: boards owned by a given principal
(define-map board-owner-index
  { owner: principal, board-id: uint }
  { exists: bool }
)

;; Lookup: boards produced from a given harvest
(define-map harvest-board-index
  { harvest-id: uint, board-id: uint }
  { exists: bool }
)

;; Certification log - immutable audit trail of certification events
(define-map certification-log
  { board-id: uint }
  {
    certified-by: principal,
    harvest-id:   uint,
    replant-id:   (optional uint),
    issued-at:    uint
  }
)

;; Transfer history - latest transfer receipt per board
(define-map transfer-log
  { board-id: uint }
  {
    from:           principal,
    to:             principal,
    transferred-at: uint
  }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-active-operator (who principal))
  (match (map-get? operators { operator: who })
    entry (get active entry)
    false
  )
)

(define-private (is-active-auditor (who principal))
  (match (map-get? auditors { auditor: who })
    entry (get active entry)
    false
  )
)

;; ============================================================
;; Admin: Operator Management
;; ============================================================

;; Register a new forestry operator
(define-public (register-operator
    (operator principal)
    (name (string-ascii 80))
    (license-number (string-ascii 40)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len license-number) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? operators { operator: operator })) ERR-ALREADY-EXISTS)
    (map-set operators
      { operator: operator }
      {
        name:           name,
        license-number: license-number,
        registered-at:  stacks-block-height,
        active:         true
      }
    )
    (ok operator)
  )
)

;; Deactivate an operator
(define-public (deactivate-operator (operator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? operators { operator: operator })
      entry
        (begin
          (map-set operators
            { operator: operator }
            (merge entry { active: false })
          )
          (ok operator)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Admin: Auditor Management
;; ============================================================

;; Register a certified auditor
(define-public (register-auditor
    (auditor principal)
    (name (string-ascii 80)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? auditors { auditor: auditor })) ERR-ALREADY-EXISTS)
    (map-set auditors
      { auditor: auditor }
      {
        name:         name,
        certified-at: stacks-block-height,
        active:       true
      }
    )
    (ok auditor)
  )
)

;; Deactivate an auditor
(define-public (deactivate-auditor (auditor principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? auditors { auditor: auditor })
      entry
        (begin
          (map-set auditors
            { auditor: auditor }
            (merge entry { active: false })
          )
          (ok auditor)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Operator: Harvest Registration
;; ============================================================

;; Record a new harvest event with GPS coordinates in microdegrees
(define-public (register-harvest
    (latitude int)
    (longitude int)
    (location-name (string-ascii 120))
    (species (string-ascii 60))
    (volume-cubic-m uint))
  (let ((harvest-id (var-get next-harvest-id)))
    (asserts! (is-active-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len location-name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len species) u0) ERR-INVALID-PARAMS)
    (asserts! (> volume-cubic-m u0) ERR-INVALID-PARAMS)
    ;; Validate lat/lon ranges (microdegrees: +/-90,000,000 and +/-180,000,000)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-PARAMS)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-PARAMS)
    (map-set harvests
      { harvest-id: harvest-id }
      {
        operator:        tx-sender,
        latitude:        latitude,
        longitude:       longitude,
        location-name:   location-name,
        species:         species,
        volume-cubic-m:  volume-cubic-m,
        harvest-date:    stacks-block-height,
        status:          STATUS-PENDING,
        auditor:         none,
        verified-at:     none,
        rejection-note:  none,
        board-count:     u0,
        replant-id:      none
      }
    )
    (var-set next-harvest-id (+ harvest-id u1))
    (var-set total-harvests (+ (var-get total-harvests) u1))
    (ok harvest-id)
  )
)

;; ============================================================
;; Auditor: Harvest Verification
;; ============================================================

;; Verify (approve) a pending harvest
(define-public (verify-harvest (harvest-id uint))
  (begin
    (asserts! (is-active-auditor tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? harvests { harvest-id: harvest-id })
      entry
        (begin
          (asserts! (is-eq (get status entry) STATUS-PENDING) ERR-INVALID-STATUS)
          (map-set harvests
            { harvest-id: harvest-id }
            (merge entry {
              status:      STATUS-VERIFIED,
              auditor:     (some tx-sender),
              verified-at: (some stacks-block-height)
            })
          )
          (ok harvest-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Reject a pending harvest with a reason note
(define-public (reject-harvest
    (harvest-id uint)
    (rejection-note (string-ascii 200)))
  (begin
    (asserts! (is-active-auditor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len rejection-note) u0) ERR-INVALID-PARAMS)
    (match (map-get? harvests { harvest-id: harvest-id })
      entry
        (begin
          (asserts! (is-eq (get status entry) STATUS-PENDING) ERR-INVALID-STATUS)
          (map-set harvests
            { harvest-id: harvest-id }
            (merge entry {
              status:         STATUS-REJECTED,
              auditor:        (some tx-sender),
              verified-at:    (some stacks-block-height),
              rejection-note: (some rejection-note)
            })
          )
          (ok harvest-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Operator: Replanting Records
;; ============================================================

;; Register a replanting event linked to a verified harvest
(define-public (register-replant
    (harvest-id uint)
    (latitude int)
    (longitude int)
    (location-name (string-ascii 120))
    (species (string-ascii 60))
    (seedlings-planted uint)
    (notes (string-ascii 200)))
  (let ((replant-id (var-get next-replant-id)))
    (asserts! (is-active-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len location-name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len species) u0) ERR-INVALID-PARAMS)
    (asserts! (> seedlings-planted u0) ERR-INVALID-PARAMS)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-PARAMS)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-PARAMS)
    (match (map-get? harvests { harvest-id: harvest-id })
      harvest-entry
        (begin
          ;; Operator must own this harvest
          (asserts! (is-eq (get operator harvest-entry) tx-sender) ERR-NOT-AUTHORIZED)
          ;; Harvest must be verified before a replanting can be registered
          (asserts! (is-eq (get status harvest-entry) STATUS-VERIFIED) ERR-HARVEST-NOT-VERIFIED)
          (map-set replants
            { replant-id: replant-id }
            {
              harvest-id:            harvest-id,
              operator:              tx-sender,
              latitude:              latitude,
              longitude:             longitude,
              location-name:         location-name,
              species:               species,
              seedlings-planted:     seedlings-planted,
              replant-date:          stacks-block-height,
              sustainability-rating: u0,
              auditor:               none,
              verified:              false,
              notes:                 notes
            }
          )
          ;; Link the replant back to the harvest record
          (map-set harvests
            { harvest-id: harvest-id }
            (merge harvest-entry { replant-id: (some replant-id) })
          )
          (var-set next-replant-id (+ replant-id u1))
          (var-set total-replants (+ (var-get total-replants) u1))
          (ok replant-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Auditor: Replant Verification
;; ============================================================

;; Verify a replanting record and assign a sustainability rating (1-5)
(define-public (verify-replant
    (replant-id uint)
    (sustainability-rating uint))
  (begin
    (asserts! (is-active-auditor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= sustainability-rating MIN-RATING) (<= sustainability-rating MAX-RATING))
              ERR-INVALID-PARAMS)
    (match (map-get? replants { replant-id: replant-id })
      entry
        (begin
          (asserts! (not (get verified entry)) ERR-INVALID-STATUS)
          (map-set replants
            { replant-id: replant-id }
            (merge entry {
              sustainability-rating: sustainability-rating,
              auditor:               (some tx-sender),
              verified:              true
            })
          )
          (ok replant-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Operator: Mint Board Records
;; ============================================================

;; Mint a single board record linked to a verified harvest.
;; The harvest must already have a verified replanting record.
(define-public (mint-board
    (harvest-id uint)
    (length-mm uint)
    (width-mm uint)
    (thickness-mm uint)
    (grade (string-ascii 20)))
  (let ((board-id (var-get next-board-id)))
    (asserts! (is-active-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> length-mm u0) ERR-INVALID-PARAMS)
    (asserts! (> width-mm u0) ERR-INVALID-PARAMS)
    (asserts! (> thickness-mm u0) ERR-INVALID-PARAMS)
    (asserts! (> (len grade) u0) ERR-INVALID-PARAMS)
    (match (map-get? harvests { harvest-id: harvest-id })
      harvest-entry
        (begin
          (asserts! (is-eq (get operator harvest-entry) tx-sender) ERR-NOT-AUTHORIZED)
          (asserts! (is-eq (get status harvest-entry) STATUS-VERIFIED) ERR-HARVEST-NOT-VERIFIED)
          (asserts! (is-some (get replant-id harvest-entry)) ERR-REPLANT-REQUIRED)
          (asserts! (< (get board-count harvest-entry) MAX-BOARDS-PER-HARVEST) ERR-BATCH-FULL)
          (match (get replant-id harvest-entry)
            rid
              (match (map-get? replants { replant-id: rid })
                replant-entry
                  (begin
                    (asserts! (get verified replant-entry) ERR-REPLANT-REQUIRED)
                    (map-set boards
                      { board-id: board-id }
                      {
                        harvest-id:     harvest-id,
                        replant-id:     (some rid),
                        owner:          tx-sender,
                        species:        (get species harvest-entry),
                        length-mm:      length-mm,
                        width-mm:       width-mm,
                        thickness-mm:   thickness-mm,
                        grade:          grade,
                        minted-at:      stacks-block-height,
                        certified:      false,
                        cert-issued-at: none,
                        transferred-at: none,
                        previous-owner: none
                      }
                    )
                    (map-set board-owner-index
                      { owner: tx-sender, board-id: board-id }
                      { exists: true }
                    )
                    (map-set harvest-board-index
                      { harvest-id: harvest-id, board-id: board-id }
                      { exists: true }
                    )
                    (map-set harvests
                      { harvest-id: harvest-id }
                      (merge harvest-entry
                        { board-count: (+ (get board-count harvest-entry) u1) })
                    )
                    (var-set next-board-id (+ board-id u1))
                    (var-set total-boards (+ (var-get total-boards) u1))
                    (ok board-id)
                  )
                ERR-NOT-FOUND
              )
            ERR-REPLANT-REQUIRED
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Auditor: Issue Chain-of-Custody Certificate
;; ============================================================

;; Issue a sustainability certificate for a board
(define-public (certify-board (board-id uint))
  (begin
    (asserts! (is-active-auditor tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? boards { board-id: board-id })
      board-entry
        (begin
          (asserts! (not (get certified board-entry)) ERR-ALREADY-CERTIFIED)
          (asserts! (is-some (get replant-id board-entry)) ERR-REPLANT-REQUIRED)
          (map-set boards
            { board-id: board-id }
            (merge board-entry {
              certified:      true,
              cert-issued-at: (some stacks-block-height)
            })
          )
          (map-set certification-log
            { board-id: board-id }
            {
              certified-by: tx-sender,
              harvest-id:   (get harvest-id board-entry),
              replant-id:   (get replant-id board-entry),
              issued-at:    stacks-block-height
            }
          )
          (ok board-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Board Transfer
;; ============================================================

;; Transfer ownership of a board to another principal
(define-public (transfer-board (board-id uint) (new-owner principal))
  (begin
    (asserts! (not (is-eq tx-sender new-owner)) ERR-INVALID-PARAMS)
    (match (map-get? boards { board-id: board-id })
      board-entry
        (begin
          (asserts! (is-eq (get owner board-entry) tx-sender) ERR-NOT-AUTHORIZED)
          (map-delete board-owner-index { owner: tx-sender, board-id: board-id })
          (map-set board-owner-index
            { owner: new-owner, board-id: board-id }
            { exists: true }
          )
          (map-set boards
            { board-id: board-id }
            (merge board-entry {
              owner:          new-owner,
              previous-owner: (some tx-sender),
              transferred-at: (some stacks-block-height)
            })
          )
          (map-set transfer-log
            { board-id: board-id }
            {
              from:           tx-sender,
              to:             new-owner,
              transferred-at: stacks-block-height
            }
          )
          (ok board-id)
        )
      ERR-NOT-FOUND
    )
  )
)

;; ============================================================
;; Read-Only: Operators and Auditors
;; ============================================================

(define-read-only (get-operator (operator principal))
  (map-get? operators { operator: operator })
)

(define-read-only (get-auditor (auditor principal))
  (map-get? auditors { auditor: auditor })
)

(define-read-only (is-operator-active (operator principal))
  (is-active-operator operator)
)

(define-read-only (is-auditor-active (auditor principal))
  (is-active-auditor auditor)
)

;; ============================================================
;; Read-Only: Harvests
;; ============================================================

(define-read-only (get-harvest (harvest-id uint))
  (map-get? harvests { harvest-id: harvest-id })
)

(define-read-only (get-harvest-status (harvest-id uint))
  (match (map-get? harvests { harvest-id: harvest-id })
    entry (ok (get status entry))
    ERR-NOT-FOUND
  )
)

(define-read-only (harvest-is-verified (harvest-id uint))
  (match (map-get? harvests { harvest-id: harvest-id })
    entry (is-eq (get status entry) STATUS-VERIFIED)
    false
  )
)

;; ============================================================
;; Read-Only: Replants
;; ============================================================

(define-read-only (get-replant (replant-id uint))
  (map-get? replants { replant-id: replant-id })
)

(define-read-only (replant-is-verified (replant-id uint))
  (match (map-get? replants { replant-id: replant-id })
    entry (get verified entry)
    false
  )
)

;; ============================================================
;; Read-Only: Boards
;; ============================================================

(define-read-only (get-board (board-id uint))
  (map-get? boards { board-id: board-id })
)

(define-read-only (get-board-owner (board-id uint))
  (match (map-get? boards { board-id: board-id })
    entry (ok (get owner entry))
    ERR-NOT-FOUND
  )
)

(define-read-only (is-board-certified (board-id uint))
  (match (map-get? boards { board-id: board-id })
    entry (get certified entry)
    false
  )
)

(define-read-only (get-certification-log (board-id uint))
  (map-get? certification-log { board-id: board-id })
)

(define-read-only (get-transfer-log (board-id uint))
  (map-get? transfer-log { board-id: board-id })
)

(define-read-only (owns-board (owner principal) (board-id uint))
  (is-some (map-get? board-owner-index { owner: owner, board-id: board-id }))
)

(define-read-only (board-in-harvest (harvest-id uint) (board-id uint))
  (is-some (map-get? harvest-board-index { harvest-id: harvest-id, board-id: board-id }))
)

;; ============================================================
;; Read-Only: Full Provenance Trace
;; ============================================================

;; Returns the full provenance chain for a board:
;; board details + harvest details + replant details + certificate
(define-read-only (trace-board-provenance (board-id uint))
  (match (map-get? boards { board-id: board-id })
    board-entry
      (let (
        (harvest-entry (map-get? harvests { harvest-id: (get harvest-id board-entry) }))
        (replant-entry
          (match (get replant-id board-entry)
            rid (map-get? replants { replant-id: rid })
            none
          )
        )
        (cert-entry (map-get? certification-log { board-id: board-id }))
      )
        (ok {
          board:       board-entry,
          harvest:     harvest-entry,
          replant:     replant-entry,
          certificate: cert-entry
        })
      )
    ERR-NOT-FOUND
  )
)

;; ============================================================
;; Read-Only: Global Statistics
;; ============================================================

(define-read-only (get-stats)
  {
    total-harvests:  (var-get total-harvests),
    total-replants:  (var-get total-replants),
    total-boards:    (var-get total-boards),
    next-harvest-id: (var-get next-harvest-id),
    next-replant-id: (var-get next-replant-id),
    next-board-id:   (var-get next-board-id)
  }
)

(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)
