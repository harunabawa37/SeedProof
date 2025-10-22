;; SeedProof Smart Contract - Blockchain Seed Certification System
;; Prevents counterfeit crops through immutable seed certification and supply chain tracking

;; Constants and Error Codes
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_BATCH_NOT_FOUND (err u101))
(define-constant ERR_PRODUCER_NOT_CERTIFIED (err u102))
(define-constant ERR_INVALID_QUANTITY (err u103))
(define-constant ERR_BATCH_EXPIRED (err u104))
(define-constant ERR_INSUFFICIENT_QUANTITY (err u105))
(define-constant ERR_INVALID_RECIPIENT (err u106))
(define-constant ERR_BATCH_EXISTS (err u107))
(define-constant ERR_PRODUCER_EXISTS (err u108))
(define-constant ERR_INVALID_EXPIRATION (err u109))
(define-constant ERR_BATCH_ALREADY_TRANSFERRED (err u110))

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var total-batches uint u0)
(define-data-var total-producers uint u0)
(define-data-var total-transfers uint u0)

;; Data Maps

;; Seed batch information
(define-map seed-batches
  { batch-id: (string-ascii 50) }
  {
    producer: principal,
    seed-type: (string-ascii 100),
    variety: (string-ascii 100),
    quantity: uint,
    remaining-quantity: uint,
    registration-date: uint,
    expiration-date: uint,
    quality-score: uint,
    certification-hash: (buff 32),
    is-active: bool,
    origin-location: (string-ascii 100)
  }
)

;; Certified producers
(define-map certified-producers
  { producer: principal }
  {
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    certification-date: uint,
    is-active: bool,
    total-batches: uint,
    location: (string-ascii 100)
  }
)

;; Supply chain transfers
(define-map seed-transfers
  { transfer-id: uint }
  {
    batch-id: (string-ascii 50),
    from: principal,
    to: principal,
    quantity: uint,
    transfer-date: uint,
    transfer-type: (string-ascii 20),
    notes: (string-ascii 200)
  }
)

;; Quality test results
(define-map quality-tests
  { batch-id: (string-ascii 50), test-id: uint }
  {
    test-date: uint,
    test-type: (string-ascii 50),
    result-score: uint,
    tester: principal,
    notes: (string-ascii 200)
  }
)

;; Batch ownership tracking
(define-map batch-owners
  { batch-id: (string-ascii 50), owner: principal }
  { quantity: uint }
)

;; Admin Functions

;; Update contract admin
(define-public (update-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (ok (var-set contract-admin new-admin))
  )
)

;; Certify a new producer
(define-public (certify-producer 
  (producer principal)
  (name (string-ascii 100))
  (license-number (string-ascii 50))
  (location (string-ascii 100))
)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? certified-producers { producer: producer })) ERR_PRODUCER_EXISTS)
    (map-set certified-producers
      { producer: producer }
      {
        name: name,
        license-number: license-number,
        certification-date: stacks-block-height,
        is-active: true,
        total-batches: u0,
        location: location
      }
    )
    (var-set total-producers (+ (var-get total-producers) u1))
    (ok true)
  )
)

;; Deactivate producer certification
(define-public (deactivate-producer (producer principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (match (map-get? certified-producers { producer: producer })
      producer-data
      (begin
        (map-set certified-producers
          { producer: producer }
          (merge producer-data { is-active: false })
        )
        (ok true)
      )
      ERR_PRODUCER_NOT_CERTIFIED
    )
  )
)

;; Producer Functions

;; Register a new seed batch
(define-public (register-seed-batch
  (batch-id (string-ascii 50))
  (seed-type (string-ascii 100))
  (variety (string-ascii 100))
  (quantity uint)
  (expiration-date uint)
  (quality-score uint)
  (origin-location (string-ascii 100))
)
  (let
    (
      (producer-info (unwrap! (map-get? certified-producers { producer: tx-sender }) ERR_PRODUCER_NOT_CERTIFIED))
      (certification-hash (keccak256 (concat (concat (unwrap-panic (to-consensus-buff? batch-id)) (unwrap-panic (to-consensus-buff? tx-sender))) (unwrap-panic (to-consensus-buff? stacks-block-height)))))
    )
    (asserts! (get is-active producer-info) ERR_PRODUCER_NOT_CERTIFIED)
    (asserts! (> quantity u0) ERR_INVALID_QUANTITY)
    (asserts! (> expiration-date stacks-block-height) ERR_INVALID_EXPIRATION)
    (asserts! (is-none (map-get? seed-batches { batch-id: batch-id })) ERR_BATCH_EXISTS)
    
    ;; Create seed batch record
    (map-set seed-batches
      { batch-id: batch-id }
      {
        producer: tx-sender,
        seed-type: seed-type,
        variety: variety,
        quantity: quantity,
        remaining-quantity: quantity,
        registration-date: stacks-block-height,
        expiration-date: expiration-date,
        quality-score: quality-score,
        certification-hash: certification-hash,
        is-active: true,
        origin-location: origin-location
      }
    )
    
    ;; Update producer stats
    (map-set certified-producers
      { producer: tx-sender }
      (merge producer-info { total-batches: (+ (get total-batches producer-info) u1) })
    )
    
    ;; Set initial ownership
    (map-set batch-owners
      { batch-id: batch-id, owner: tx-sender }
      { quantity: quantity }
    )
    
    (var-set total-batches (+ (var-get total-batches) u1))
    (ok batch-id)
  )
)

;; Update seed batch status
(define-public (update-batch-status (batch-id (string-ascii 50)) (is-active bool))
  (match (map-get? seed-batches { batch-id: batch-id })
    batch-info
    (begin
      (asserts! (is-eq tx-sender (get producer batch-info)) ERR_UNAUTHORIZED)
      (map-set seed-batches
        { batch-id: batch-id }
        (merge batch-info { is-active: is-active })
      )
      (ok true)
    )
    ERR_BATCH_NOT_FOUND
  )
)

;; Transfer seed ownership
(define-public (transfer-seeds
  (batch-id (string-ascii 50))
  (recipient principal)
  (quantity uint)
  (transfer-type (string-ascii 20))
  (notes (string-ascii 200))
)
  (let
    (
      (batch-info (unwrap! (map-get? seed-batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
      (current-ownership (default-to { quantity: u0 } (map-get? batch-owners { batch-id: batch-id, owner: tx-sender })))
      (transfer-id (var-get total-transfers))
    )
    (asserts! (get is-active batch-info) ERR_BATCH_NOT_FOUND)
    (asserts! (< stacks-block-height (get expiration-date batch-info)) ERR_BATCH_EXPIRED)
    (asserts! (> quantity u0) ERR_INVALID_QUANTITY)
    (asserts! (>= (get quantity current-ownership) quantity) ERR_INSUFFICIENT_QUANTITY)
    (asserts! (not (is-eq tx-sender recipient)) ERR_INVALID_RECIPIENT)
    
    ;; Update batch remaining quantity
    (map-set seed-batches
      { batch-id: batch-id }
      (merge batch-info { remaining-quantity: (- (get remaining-quantity batch-info) quantity) })
    )
    
    ;; Update sender ownership
    (if (is-eq (get quantity current-ownership) quantity)
      (map-delete batch-owners { batch-id: batch-id, owner: tx-sender })
      (map-set batch-owners
        { batch-id: batch-id, owner: tx-sender }
        { quantity: (- (get quantity current-ownership) quantity) }
      )
    )
    
    ;; Update recipient ownership
    (let
      (
        (recipient-ownership (default-to { quantity: u0 } (map-get? batch-owners { batch-id: batch-id, owner: recipient })))
      )
      (map-set batch-owners
        { batch-id: batch-id, owner: recipient }
        { quantity: (+ (get quantity recipient-ownership) quantity) }
      )
    )
    
    ;; Record transfer
    (map-set seed-transfers
      { transfer-id: transfer-id }
      {
        batch-id: batch-id,
        from: tx-sender,
        to: recipient,
        quantity: quantity,
        transfer-date: stacks-block-height,
        transfer-type: transfer-type,
        notes: notes
      }
    )
    
    (var-set total-transfers (+ transfer-id u1))
    (ok transfer-id)
  )
)

;; Quality Testing Functions

;; Add quality test result
(define-public (add-quality-test
  (batch-id (string-ascii 50))
  (test-id uint)
  (test-type (string-ascii 50))
  (result-score uint)
  (notes (string-ascii 200))
)
  (let
    (
      (batch-info (unwrap! (map-get? seed-batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
    )
    (asserts! (or (is-eq tx-sender (get producer batch-info)) (is-eq tx-sender (var-get contract-admin))) ERR_UNAUTHORIZED)
    (asserts! (get is-active batch-info) ERR_BATCH_NOT_FOUND)
    
    (map-set quality-tests
      { batch-id: batch-id, test-id: test-id }
      {
        test-date: stacks-block-height,
        test-type: test-type,
        result-score: result-score,
        tester: tx-sender,
        notes: notes
      }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get seed batch information
(define-read-only (get-seed-batch (batch-id (string-ascii 50)))
  (map-get? seed-batches { batch-id: batch-id })
)

;; Verify seed authenticity
(define-read-only (verify-seed (batch-id (string-ascii 50)))
  (match (map-get? seed-batches { batch-id: batch-id })
    batch-info
    (ok {
      is-authentic: true,
      producer: (get producer batch-info),
      seed-type: (get seed-type batch-info),
      variety: (get variety batch-info),
      is-active: (get is-active batch-info),
      is-expired: (>= stacks-block-height (get expiration-date batch-info)),
      certification-hash: (get certification-hash batch-info)
    })
    (ok {
      is-authentic: false,
      producer: 'SP000000000000000000002Q6VF78,
      seed-type: "",
      variety: "",
      is-active: false,
      is-expired: true,
      certification-hash: 0x00
    })
  )
)

;; Get producer information
(define-read-only (get-producer-info (producer principal))
  (map-get? certified-producers { producer: producer })
)

;; Get batch ownership
(define-read-only (get-batch-ownership (batch-id (string-ascii 50)) (owner principal))
  (map-get? batch-owners { batch-id: batch-id, owner: owner })
)

;; Get transfer information
(define-read-only (get-transfer-info (transfer-id uint))
  (map-get? seed-transfers { transfer-id: transfer-id })
)

;; Get quality test results
(define-read-only (get-quality-test (batch-id (string-ascii 50)) (test-id uint))
  (map-get? quality-tests { batch-id: batch-id, test-id: test-id })
)

;; Check if producer is certified
(define-read-only (is-producer-certified (producer principal))
  (match (map-get? certified-producers { producer: producer })
    producer-info (get is-active producer-info)
    false
  )
)

;; Check if batch is valid and not expired
(define-read-only (is-batch-valid (batch-id (string-ascii 50)))
  (match (map-get? seed-batches { batch-id: batch-id })
    batch-info
    (and 
      (get is-active batch-info)
      (< stacks-block-height (get expiration-date batch-info))
      (> (get remaining-quantity batch-info) u0)
    )
    false
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-batches: (var-get total-batches),
    total-producers: (var-get total-producers),
    total-transfers: (var-get total-transfers),
    contract-admin: (var-get contract-admin)
  }
)

;; Utility Functions

;; Calculate batch age in blocks
(define-read-only (get-batch-age (batch-id (string-ascii 50)))
  (match (map-get? seed-batches { batch-id: batch-id })
    batch-info
    (ok (- stacks-block-height (get registration-date batch-info)))
    ERR_BATCH_NOT_FOUND
  )
)

;; Get remaining shelf life
(define-read-only (get-remaining-shelf-life (batch-id (string-ascii 50)))
  (match (map-get? seed-batches { batch-id: batch-id })
    batch-info
    (if (>= stacks-block-height (get expiration-date batch-info))
      (ok u0)
      (ok (- (get expiration-date batch-info) stacks-block-height))
    )
    ERR_BATCH_NOT_FOUND
  )
)

;; title: seed-proof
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

