;; BorderDAO Governance Contract
;; This contract manages DAO governance, proposals, voting, and member management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-proposal (err u203))
(define-constant err-voting-closed (err u204))
(define-constant err-already-voted (err u205))
(define-constant err-insufficient-stake (err u206))
(define-constant err-proposal-not-executable (err u207))
(define-constant err-member-not-active (err u208))

;; Governance Constants
(define-constant min-stake-amount u1000)
(define-constant voting-period-blocks u1440) ;; ~1 day (assuming 1 minute blocks)
(define-constant quorum-threshold u100) ;; Minimum votes needed
(define-constant approval-threshold u51) ;; 51% approval needed

;; Data Variables
(define-data-var proposal-id-nonce uint u0)
(define-data-var member-count uint u0)
(define-data-var total-stake uint u0)
(define-data-var governance-token-supply uint u10000000) ;; 10M tokens
(define-data-var proposals-created uint u0)
(define-data-var proposals-executed uint u0)

;; Data Maps
(define-map dao-proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    proposal-type: (string-ascii 50),
    created-at: uint,
    voting-deadline: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: (string-ascii 20),
    executed: bool,
    execution-data: (string-ascii 500)
  }
)

(define-map dao-members
  { member: principal }
  {
    stake-amount: uint,
    voting-power: uint,
    joined-at: uint,
    active: bool,
    total-votes-cast: uint,
    reputation-score: uint,
    member-type: (string-ascii 20),
    last-activity: uint
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    vote: (string-ascii 10),
    voting-power: uint,
    timestamp: uint,
    notes: (string-ascii 300)
  }
)

(define-map member-proposals
  { member: principal }
  { proposal-ids: (list 20 uint) }
)

(define-map proposal-supporters
  { proposal-id: uint }
  { supporters: (list 50 principal) }
)

(define-map governance-settings
  { setting-key: (string-ascii 50) }
  { setting-value: uint }
)

;; Public Functions

;; Join the DAO as a member
(define-public (join-dao (stake-amount uint) (member-type (string-ascii 20)))
  (begin
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)
    (asserts! (is-none (map-get? dao-members { member: tx-sender })) err-unauthorized)
    
    (let
      (
        (current-block burn-block-height)
        (voting-power (calculate-voting-power stake-amount))
      )
      (begin
        ;; Create member record
        (map-set dao-members
          { member: tx-sender }
          {
            stake-amount: stake-amount,
            voting-power: voting-power,
            joined-at: current-block,
            active: true,
            total-votes-cast: u0,
            reputation-score: u100,
            member-type: member-type,
            last-activity: current-block
          }
        )
        
        ;; Update DAO statistics
        (var-set member-count (+ (var-get member-count) u1))
        (var-set total-stake (+ (var-get total-stake) stake-amount))
        
        (ok true)
      )
    )
  )
)

;; Create a new proposal
(define-public (create-proposal
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (proposal-type (string-ascii 50))
  (execution-data (string-ascii 500))
)
  (let
    (
      (member-data (unwrap! (map-get? dao-members { member: tx-sender }) err-unauthorized))
      (new-proposal-id (+ (var-get proposal-id-nonce) u1))
      (current-block burn-block-height)
      (voting-deadline (+ current-block voting-period-blocks))
    )
    (begin
      ;; Verify member is active
      (asserts! (get active member-data) err-member-not-active)
      ;; Verify minimum stake for proposal creation
      (asserts! (>= (get stake-amount member-data) (* min-stake-amount u5)) err-insufficient-stake)
      
      ;; Update proposal ID nonce
      (var-set proposal-id-nonce new-proposal-id)
      
      ;; Create proposal record
      (map-set dao-proposals
        { proposal-id: new-proposal-id }
        {
          proposer: tx-sender,
          title: title,
          description: description,
          proposal-type: proposal-type,
          created-at: current-block,
          voting-deadline: voting-deadline,
          votes-for: u0,
          votes-against: u0,
          total-votes: u0,
          status: "active",
          executed: false,
          execution-data: execution-data
        }
      )
      
      ;; Update member proposal history
      (try! (update-member-proposals tx-sender new-proposal-id))
      
      ;; Update member activity
      (map-set dao-members
        { member: tx-sender }
        (merge member-data { last-activity: current-block })
      )
      
      ;; Update proposals created count
      (var-set proposals-created (+ (var-get proposals-created) u1))
      
      (ok new-proposal-id)
    )
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal
  (proposal-id uint)
  (vote (string-ascii 10))
  (notes (string-ascii 300))
)
  (let
    (
      (proposal-data (unwrap! (map-get? dao-proposals { proposal-id: proposal-id }) err-not-found))
      (member-data (unwrap! (map-get? dao-members { member: tx-sender }) err-unauthorized))
      (current-block burn-block-height)
      (voting-power (get voting-power member-data))
    )
    (begin
      ;; Verify member is active
      (asserts! (get active member-data) err-member-not-active)
      ;; Verify voting is still open
      (asserts! (< current-block (get voting-deadline proposal-data)) err-voting-closed)
      ;; Verify proposal is active
      (asserts! (is-eq (get status proposal-data) "active") err-invalid-proposal)
      ;; Verify member hasn't voted yet
      (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
      ;; Verify valid vote
      (asserts! (or (is-eq vote "for") (is-eq vote "against") (is-eq vote "abstain")) err-invalid-proposal)
      
      ;; Record the vote
      (map-set proposal-votes
        { proposal-id: proposal-id, voter: tx-sender }
        {
          vote: vote,
          voting-power: voting-power,
          timestamp: current-block,
          notes: notes
        }
      )
      
      ;; Update proposal vote counts
      (let
        (
          (updated-votes-for (if (is-eq vote "for") (+ (get votes-for proposal-data) voting-power) (get votes-for proposal-data)))
          (updated-votes-against (if (is-eq vote "against") (+ (get votes-against proposal-data) voting-power) (get votes-against proposal-data)))
          (updated-total-votes (+ (get total-votes proposal-data) voting-power))
        )
        (begin
          (map-set dao-proposals
            { proposal-id: proposal-id }
            (merge proposal-data {
              votes-for: updated-votes-for,
              votes-against: updated-votes-against,
              total-votes: updated-total-votes
            })
          )
          
          ;; Update member statistics
          (map-set dao-members
            { member: tx-sender }
            (merge member-data {
              total-votes-cast: (+ (get total-votes-cast member-data) u1),
              last-activity: current-block,
              reputation-score: (+ (get reputation-score member-data) u1)
            })
          )
          
          (ok true)
        )
      )
    )
  )
)

;; Execute a proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? dao-proposals { proposal-id: proposal-id }) err-not-found))
      (current-block burn-block-height)
    )
    (begin
      ;; Verify voting period has ended
      (asserts! (>= current-block (get voting-deadline proposal-data)) err-voting-closed)
      ;; Verify proposal hasn't been executed
      (asserts! (not (get executed proposal-data)) err-proposal-not-executable)
      ;; Verify proposal is active
      (asserts! (is-eq (get status proposal-data) "active") err-invalid-proposal)
      ;; Verify quorum met
      (asserts! (>= (get total-votes proposal-data) quorum-threshold) err-proposal-not-executable)
      
      (let
        (
          (approval-percentage (if (> (get total-votes proposal-data) u0)
                                 (/ (* (get votes-for proposal-data) u100) (get total-votes proposal-data))
                                 u0))
        )
        (begin
          ;; Check if proposal passed
          (if (>= approval-percentage approval-threshold)
            (begin
              ;; Mark proposal as executed
              (map-set dao-proposals
                { proposal-id: proposal-id }
                (merge proposal-data {
                  status: "executed",
                  executed: true
                })
              )
              
              ;; Update executed proposals count
              (var-set proposals-executed (+ (var-get proposals-executed) u1))
              
              ;; Update proposer reputation
              (let
                (
                  (proposer-data (unwrap! (map-get? dao-members { member: (get proposer proposal-data) }) err-not-found))
                )
                (map-set dao-members
                  { member: (get proposer proposal-data) }
                  (merge proposer-data { reputation-score: (+ (get reputation-score proposer-data) u10) })
                )
              )
              
              (ok "executed")
            )
            (begin
              ;; Mark proposal as rejected
              (map-set dao-proposals
                { proposal-id: proposal-id }
                (merge proposal-data { status: "rejected" })
              )
              
              (ok "rejected")
            )
          )
        )
      )
    )
  )
)

;; Increase stake (increase voting power)
(define-public (increase-stake (additional-stake uint))
  (let
    (
      (member-data (unwrap! (map-get? dao-members { member: tx-sender }) err-unauthorized))
      (current-block burn-block-height)
      (new-stake (+ (get stake-amount member-data) additional-stake))
      (new-voting-power (calculate-voting-power new-stake))
    )
    (begin
      (asserts! (get active member-data) err-member-not-active)
      (asserts! (> additional-stake u0) err-insufficient-stake)
      
      ;; Update member record
      (map-set dao-members
        { member: tx-sender }
        (merge member-data {
          stake-amount: new-stake,
          voting-power: new-voting-power,
          last-activity: current-block
        })
      )
      
      ;; Update total stake
      (var-set total-stake (+ (var-get total-stake) additional-stake))
      
      (ok new-voting-power)
    )
  )
)

;; Deactivate member (only by contract owner)
(define-public (deactivate-member (member principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (member-data (unwrap! (map-get? dao-members { member: member }) err-not-found))
      )
      (begin
        (map-set dao-members
          { member: member }
          (merge member-data { active: false })
        )
        
        (ok true)
      )
    )
  )
)

;; Read-only functions

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? dao-proposals { proposal-id: proposal-id })
)

;; Get member information
(define-read-only (get-member-info (member principal))
  (map-get? dao-members { member: member })
)

;; Get vote information
(define-read-only (get-vote-info (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; Get member proposals
(define-read-only (get-member-proposals (member principal))
  (map-get? member-proposals { member: member })
)

;; Get DAO statistics
(define-read-only (get-dao-stats)
  {
    member-count: (var-get member-count),
    total-stake: (var-get total-stake),
    proposals-created: (var-get proposals-created),
    proposals-executed: (var-get proposals-executed),
    token-supply: (var-get governance-token-supply),
    current-proposal-id: (var-get proposal-id-nonce)
  }
)

;; Check if member can vote
(define-read-only (can-member-vote (member principal) (proposal-id uint))
  (match (map-get? dao-members { member: member })
    member-data
      (and
        (get active member-data)
        (> (get voting-power member-data) u0)
        (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: member }))
      )
    false
  )
)

;; Get proposal status
(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? dao-proposals { proposal-id: proposal-id })
    proposal-data
      (some {
        status: (get status proposal-data),
        votes-for: (get votes-for proposal-data),
        votes-against: (get votes-against proposal-data),
        total-votes: (get total-votes proposal-data),
        deadline-passed: (>= burn-block-height (get voting-deadline proposal-data)),
        quorum-met: (>= (get total-votes proposal-data) quorum-threshold),
        approval-rate: (if (> (get total-votes proposal-data) u0)
                         (/ (* (get votes-for proposal-data) u100) (get total-votes proposal-data))
                         u0)
      })
    none
  )
)

;; Private Functions

;; Calculate voting power based on stake
(define-private (calculate-voting-power (stake uint))
  (if (<= stake (* min-stake-amount u10))
    (/ stake u100)
    (if (<= stake (* min-stake-amount u50))
      (+ (/ (* min-stake-amount u10) u100) (/ (- stake (* min-stake-amount u10)) u200))
      (+ (/ (* min-stake-amount u10) u100) (/ (* min-stake-amount u40) u200) (/ (- stake (* min-stake-amount u50)) u500))
    )
  )
)

;; Update member proposals list
(define-private (update-member-proposals (member principal) (proposal-id uint))
  (let
    (
      (existing-proposals (default-to { proposal-ids: (list) } (map-get? member-proposals { member: member })))
      (current-list (get proposal-ids existing-proposals))
    )
    (match (as-max-len? (append current-list proposal-id) u20)
      updated-list
        (begin
          (map-set member-proposals
            { member: member }
            { proposal-ids: updated-list }
          )
          (ok true)
        )
      (err u999)
    )
  )
)

;; title: dao-governance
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

