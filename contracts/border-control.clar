;; BorderDAO Border Control Contract
;; This contract manages immutable border crossing logs with officer verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-officer (err u103))
(define-constant err-invalid-checkpoint (err u104))
(define-constant err-duplicate-crossing (err u105))
(define-constant err-invalid-status (err u106))

;; Data Variables
(define-data-var crossing-id-nonce uint u0)
(define-data-var officer-id-nonce uint u0)
(define-data-var checkpoint-id-nonce uint u0)
(define-data-var total-crossings uint u0)
(define-data-var total-officers uint u0)
(define-data-var total-checkpoints uint u0)

;; Data Maps
(define-map border-crossings
  { crossing-id: uint }
  {
    traveler-id: (string-ascii 50),
    officer-principal: principal,
    officer-id: uint,
    checkpoint-id: uint,
    crossing-type: (string-ascii 20),
    timestamp: uint,
    documentation-status: (string-ascii 30),
    verification-level: uint,
    location: (string-ascii 100),
    notes: (string-ascii 500),
    status: (string-ascii 20),
    created-by: principal,
    last-updated: uint
  }
)

(define-map officers
  { officer-id: uint }
  {
    principal: principal,
    name: (string-ascii 100),
    badge-number: (string-ascii 20),
    checkpoint-id: uint,
    active: bool,
    created-at: uint,
    total-crossings-processed: uint,
    verification-level: uint,
    notes: (string-ascii 200)
  }
)

(define-map checkpoints
  { checkpoint-id: uint }
  {
    name: (string-ascii 100),
    location: (string-ascii 200),
    country-code: (string-ascii 5),
    checkpoint-type: (string-ascii 30),
    active: bool,
    created-at: uint,
    total-crossings: uint,
    coordinates: (string-ascii 50)
  }
)

(define-map crossing-by-traveler
  { traveler-id: (string-ascii 50) }
  { crossing-ids: (list 50 uint) }
)

(define-map crossing-by-officer
  { officer-principal: principal }
  { crossing-ids: (list 100 uint) }
)

(define-map crossing-verifications
  { crossing-id: uint }
  {
    verified-by: principal,
    verification-timestamp: uint,
    verification-notes: (string-ascii 300),
    verification-status: (string-ascii 20)
  }
)

;; Public Functions

;; Register a new officer
(define-public (register-officer
  (officer-principal principal)
  (name (string-ascii 100))
  (badge-number (string-ascii 20))
  (checkpoint-id uint)
  (verification-level uint)
  (notes (string-ascii 200))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (new-officer-id (+ (var-get officer-id-nonce) u1))
        (current-block burn-block-height)
      )
      (begin
        ;; Update officer ID nonce
        (var-set officer-id-nonce new-officer-id)
        
        ;; Create officer record
        (map-set officers
          { officer-id: new-officer-id }
          {
            principal: officer-principal,
            name: name,
            badge-number: badge-number,
            checkpoint-id: checkpoint-id,
            active: true,
            created-at: current-block,
            total-crossings-processed: u0,
            verification-level: verification-level,
            notes: notes
          }
        )
        
        ;; Increment total officers
        (var-set total-officers (+ (var-get total-officers) u1))
        
        (ok new-officer-id)
      )
    )
  )
)

;; Register a new checkpoint
(define-public (register-checkpoint
  (name (string-ascii 100))
  (location (string-ascii 200))
  (country-code (string-ascii 5))
  (checkpoint-type (string-ascii 30))
  (coordinates (string-ascii 50))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (new-checkpoint-id (+ (var-get checkpoint-id-nonce) u1))
        (current-block burn-block-height)
      )
      (begin
        ;; Update checkpoint ID nonce
        (var-set checkpoint-id-nonce new-checkpoint-id)
        
        ;; Create checkpoint record
        (map-set checkpoints
          { checkpoint-id: new-checkpoint-id }
          {
            name: name,
            location: location,
            country-code: country-code,
            checkpoint-type: checkpoint-type,
            active: true,
            created-at: current-block,
            total-crossings: u0,
            coordinates: coordinates
          }
        )
        
        ;; Increment total checkpoints
        (var-set total-checkpoints (+ (var-get total-checkpoints) u1))
        
        (ok new-checkpoint-id)
      )
    )
  )
)

;; Record a border crossing
(define-public (record-crossing
  (traveler-id (string-ascii 50))
  (officer-id uint)
  (checkpoint-id uint)
  (crossing-type (string-ascii 20))
  (documentation-status (string-ascii 30))
  (verification-level uint)
  (location (string-ascii 100))
  (notes (string-ascii 500))
)
  (let
    (
      (officer-data (unwrap! (map-get? officers { officer-id: officer-id }) err-invalid-officer))
      (checkpoint-data (unwrap! (map-get? checkpoints { checkpoint-id: checkpoint-id }) err-invalid-checkpoint))
      (new-crossing-id (+ (var-get crossing-id-nonce) u1))
      (current-block burn-block-height)
    )
    (begin
      ;; Verify caller is the officer or contract owner
      (asserts! (or (is-eq tx-sender (get principal officer-data)) (is-eq tx-sender contract-owner)) err-unauthorized)
      ;; Verify officer is active
      (asserts! (get active officer-data) err-invalid-officer)
      ;; Verify checkpoint is active
      (asserts! (get active checkpoint-data) err-invalid-checkpoint)
      
      ;; Update crossing ID nonce
      (var-set crossing-id-nonce new-crossing-id)
      
      ;; Create crossing record
      (map-set border-crossings
        { crossing-id: new-crossing-id }
        {
          traveler-id: traveler-id,
          officer-principal: (get principal officer-data),
          officer-id: officer-id,
          checkpoint-id: checkpoint-id,
          crossing-type: crossing-type,
          timestamp: current-block,
          documentation-status: documentation-status,
          verification-level: verification-level,
          location: location,
          notes: notes,
          status: "recorded",
          created-by: tx-sender,
          last-updated: current-block
        }
      )
      
      ;; Update traveler crossing history
      (try! (update-traveler-crossings traveler-id new-crossing-id))
      
      ;; Update officer crossing history
      (try! (update-officer-crossings (get principal officer-data) new-crossing-id))
      
      ;; Update officer statistics
      (map-set officers
        { officer-id: officer-id }
        (merge officer-data { total-crossings-processed: (+ (get total-crossings-processed officer-data) u1) })
      )
      
      ;; Update checkpoint statistics
      (map-set checkpoints
        { checkpoint-id: checkpoint-id }
        (merge checkpoint-data { total-crossings: (+ (get total-crossings checkpoint-data) u1) })
      )
      
      ;; Increment total crossings
      (var-set total-crossings (+ (var-get total-crossings) u1))
      
      (ok new-crossing-id)
    )
  )
)

;; Verify a crossing (additional verification)
(define-public (verify-crossing
  (crossing-id uint)
  (verification-notes (string-ascii 300))
  (verification-status (string-ascii 20))
)
  (let
    (
      (crossing-data (unwrap! (map-get? border-crossings { crossing-id: crossing-id }) err-not-found))
      (current-block burn-block-height)
    )
    (begin
      ;; Only authorized officers or contract owner can verify
      (asserts! (or (is-eq tx-sender contract-owner)
                    (is-eq tx-sender (get officer-principal crossing-data))) err-unauthorized)
      
      ;; Add verification record
      (map-set crossing-verifications
        { crossing-id: crossing-id }
        {
          verified-by: tx-sender,
          verification-timestamp: current-block,
          verification-notes: verification-notes,
          verification-status: verification-status
        }
      )
      
      ;; Update crossing status
      (map-set border-crossings
        { crossing-id: crossing-id }
        (merge crossing-data {
          status: verification-status,
          last-updated: current-block
        })
      )
      
      (ok true)
    )
  )
)

;; Update crossing status
(define-public (update-crossing-status
  (crossing-id uint)
  (new-status (string-ascii 20))
  (notes (string-ascii 500))
)
  (let
    (
      (crossing-data (unwrap! (map-get? border-crossings { crossing-id: crossing-id }) err-not-found))
      (current-block burn-block-height)
    )
    (begin
      ;; Only the original officer or contract owner can update
      (asserts! (or (is-eq tx-sender contract-owner)
                    (is-eq tx-sender (get officer-principal crossing-data))) err-unauthorized)
      
      ;; Update crossing status and notes
      (map-set border-crossings
        { crossing-id: crossing-id }
        (merge crossing-data {
          status: new-status,
          notes: notes,
          last-updated: current-block
        })
      )
      
      (ok true)
    )
  )
)

;; Read-only functions

;; Get crossing information
(define-read-only (get-crossing-info (crossing-id uint))
  (map-get? border-crossings { crossing-id: crossing-id })
)

;; Get officer information
(define-read-only (get-officer-info (officer-id uint))
  (map-get? officers { officer-id: officer-id })
)

;; Get checkpoint information
(define-read-only (get-checkpoint-info (checkpoint-id uint))
  (map-get? checkpoints { checkpoint-id: checkpoint-id })
)

;; Get crossing verification
(define-read-only (get-crossing-verification (crossing-id uint))
  (map-get? crossing-verifications { crossing-id: crossing-id })
)

;; Get crossings by traveler
(define-read-only (get-crossings-by-traveler (traveler-id (string-ascii 50)))
  (map-get? crossing-by-traveler { traveler-id: traveler-id })
)

;; Get crossings by officer
(define-read-only (get-crossings-by-officer (officer-principal principal))
  (map-get? crossing-by-officer { officer-principal: officer-principal })
)

;; Get total statistics
(define-read-only (get-total-crossings)
  (var-get total-crossings)
)

(define-read-only (get-total-officers)
  (var-get total-officers)
)

(define-read-only (get-total-checkpoints)
  (var-get total-checkpoints)
)

;; Get current nonces
(define-read-only (get-crossing-nonce)
  (var-get crossing-id-nonce)
)

(define-read-only (get-officer-nonce)
  (var-get officer-id-nonce)
)

(define-read-only (get-checkpoint-nonce)
  (var-get checkpoint-id-nonce)
)

;; Private Functions

;; Helper function to update traveler crossing history
(define-private (update-traveler-crossings (traveler-id (string-ascii 50)) (crossing-id uint))
  (let
    (
      (existing-crossings (default-to { crossing-ids: (list) } (map-get? crossing-by-traveler { traveler-id: traveler-id })))
      (current-list (get crossing-ids existing-crossings))
    )
    (match (as-max-len? (append current-list crossing-id) u50)
      updated-list
        (begin
          (map-set crossing-by-traveler
            { traveler-id: traveler-id }
            { crossing-ids: updated-list }
          )
          (ok true)
        )
      (err u999)
    )
  )
)

;; Helper function to update officer crossing history
(define-private (update-officer-crossings (officer-principal principal) (crossing-id uint))
  (let
    (
      (existing-crossings (default-to { crossing-ids: (list) } (map-get? crossing-by-officer { officer-principal: officer-principal })))
      (current-list (get crossing-ids existing-crossings))
    )
    (match (as-max-len? (append current-list crossing-id) u100)
      updated-list
        (begin
          (map-set crossing-by-officer
            { officer-principal: officer-principal }
            { crossing-ids: updated-list }
          )
          (ok true)
        )
      (err u999)
    )
  )
)

;; title: border-control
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

