;; IPStream - Decentralized Royalty Streaming Protocol
;; A protocol for streaming royalty payments to IP owners and contributors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-percentage (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-stream-not-active (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-no-claimable-amount (err u108))
(define-constant err-invalid-duration (err u109))

;; Data Variables
(define-data-var platform-fee-percentage uint u250) ;; 2.5% (basis points)
(define-data-var total-streams uint u0)
(define-data-var contract-timestamp uint u0)

;; Data Maps

;; IP Content Registry
(define-map ip-content
  { content-id: uint }
  {
    owner: principal,
    title: (string-ascii 100),
    content-hash: (string-ascii 64),
    total-revenue: uint,
    is-active: bool,
    created-at: uint
  }
)

;; Royalty Splits - defines revenue sharing
(define-map royalty-splits
  { content-id: uint, beneficiary: principal }
  {
    percentage: uint, ;; basis points (10000 = 100%)
    total-claimed: uint
  }
)

;; Revenue Streams - continuous payment streams
(define-map revenue-streams
  { stream-id: uint }
  {
    content-id: uint,
    payer: principal,
    amount-per-period: uint,
    total-deposited: uint,
    total-withdrawn: uint,
    start-time: uint,
    end-time: uint,
    last-claim-time: uint,
    is-active: bool
  }
)

;; Pending Claims - tracks claimable amounts
(define-map pending-claims
  { content-id: uint, beneficiary: principal }
  { amount: uint }
)

;; Content Beneficiaries List
(define-map content-beneficiaries-count
  { content-id: uint }
  { count: uint }
)

;; Platform Revenue
(define-data-var platform-balance uint u0)

;; Read-only functions

(define-read-only (get-contract-timestamp)
  (var-get contract-timestamp)
)

(define-read-only (get-ip-content (content-id uint))
  (map-get? ip-content { content-id: content-id })
)

(define-read-only (get-royalty-split (content-id uint) (beneficiary principal))
  (map-get? royalty-splits { content-id: content-id, beneficiary: beneficiary })
)

(define-read-only (get-revenue-stream (stream-id uint))
  (map-get? revenue-streams { stream-id: stream-id })
)

(define-read-only (get-pending-claims (content-id uint) (beneficiary principal))
  (default-to { amount: u0 }
    (map-get? pending-claims { content-id: content-id, beneficiary: beneficiary }))
)

(define-read-only (get-platform-fee)
  (var-get platform-fee-percentage)
)

(define-read-only (get-platform-balance)
  (var-get platform-balance)
)

(define-read-only (calculate-claimable-amount (stream-id uint) (current-time uint))
  (match (map-get? revenue-streams { stream-id: stream-id })
    stream
    (let
      (
        (elapsed-time (- current-time (get last-claim-time stream)))
        (time-duration (- (get end-time stream) (get start-time stream)))
        (claimable-amount (if (> elapsed-time u0)
                            (/ (* (get amount-per-period stream) elapsed-time) time-duration)
                            u0))
        (remaining-balance (- (get total-deposited stream) (get total-withdrawn stream)))
      )
      (ok (if (> claimable-amount remaining-balance) remaining-balance claimable-amount))
    )
    (err err-not-found)
  )
)

;; Public functions

;; Update contract timestamp (used instead of block height)
(define-public (update-timestamp (new-timestamp uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= new-timestamp (var-get contract-timestamp)) err-invalid-amount)
    (ok (var-set contract-timestamp new-timestamp))
  )
)

;; Register IP Content
(define-public (register-content (content-id uint) (title (string-ascii 100)) (content-hash (string-ascii 64)))
  (let
    (
      (current-time (var-get contract-timestamp))
    )
    (asserts! (is-none (map-get? ip-content { content-id: content-id })) err-already-exists)
    (map-set ip-content
      { content-id: content-id }
      {
        owner: tx-sender,
        title: title,
        content-hash: content-hash,
        total-revenue: u0,
        is-active: true,
        created-at: current-time
      }
    )
    (map-set content-beneficiaries-count
      { content-id: content-id }
      { count: u0 }
    )
    (ok true)
  )
)

;; Add Royalty Split
(define-public (add-royalty-split (content-id uint) (beneficiary principal) (percentage uint))
  (let
    (
      (content (unwrap! (map-get? ip-content { content-id: content-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner content)) err-unauthorized)
    (asserts! (<= percentage u10000) err-invalid-percentage)
    (asserts! (is-none (map-get? royalty-splits { content-id: content-id, beneficiary: beneficiary })) 
              err-already-exists)
    
    (map-set royalty-splits
      { content-id: content-id, beneficiary: beneficiary }
      {
        percentage: percentage,
        total-claimed: u0
      }
    )
    
    (map-set content-beneficiaries-count
      { content-id: content-id }
      { count: (+ (default-to u0 (get count (map-get? content-beneficiaries-count { content-id: content-id }))) u1) }
    )
    (ok true)
  )
)

;; Create Revenue Stream
(define-public (create-stream 
  (content-id uint) 
  (amount-per-period uint) 
  (duration uint)
  (deposit-amount uint))
  (let
    (
      (content (unwrap! (map-get? ip-content { content-id: content-id }) err-not-found))
      (stream-id (+ (var-get total-streams) u1))
      (current-time (var-get contract-timestamp))
      (end-time (+ current-time duration))
    )
    (asserts! (get is-active content) err-stream-not-active)
    (asserts! (> amount-per-period u0) err-invalid-amount)
    (asserts! (> duration u0) err-invalid-duration)
    (asserts! (> deposit-amount u0) err-invalid-amount)
    
    ;; Transfer deposit to contract
    (try! (stx-transfer? deposit-amount tx-sender (as-contract tx-sender)))
    
    (map-set revenue-streams
      { stream-id: stream-id }
      {
        content-id: content-id,
        payer: tx-sender,
        amount-per-period: amount-per-period,
        total-deposited: deposit-amount,
        total-withdrawn: u0,
        start-time: current-time,
        end-time: end-time,
        last-claim-time: current-time,
        is-active: true
      }
    )
    
    (var-set total-streams stream-id)
    (ok stream-id)
  )
)

;; Distribute Stream Revenue
(define-public (distribute-stream-revenue (stream-id uint))
  (let
    (
      (stream (unwrap! (map-get? revenue-streams { stream-id: stream-id }) err-not-found))
      (content-id (get content-id stream))
      (current-time (var-get contract-timestamp))
      (claimable (unwrap! (calculate-claimable-amount stream-id current-time) err-no-claimable-amount))
    )
    (asserts! (get is-active stream) err-stream-not-active)
    (asserts! (> claimable u0) err-no-claimable-amount)
    
    ;; Calculate platform fee
    (let
      (
        (platform-fee (/ (* claimable (var-get platform-fee-percentage)) u10000))
        (distributable-amount (- claimable platform-fee))
      )
      
      ;; Update platform balance
      (var-set platform-balance (+ (var-get platform-balance) platform-fee))
      
      ;; Update stream
      (map-set revenue-streams
        { stream-id: stream-id }
        (merge stream {
          total-withdrawn: (+ (get total-withdrawn stream) claimable),
          last-claim-time: current-time
        })
      )
      
      ;; Add to content total revenue
      (match (map-get? ip-content { content-id: content-id })
        content
        (map-set ip-content
          { content-id: content-id }
          (merge content { total-revenue: (+ (get total-revenue content) distributable-amount) })
        )
        false
      )
      
      (ok distributable-amount)
    )
  )
)

;; Claim Royalties
(define-public (claim-royalties (content-id uint))
  (let
    (
      (content (unwrap! (map-get? ip-content { content-id: content-id }) err-not-found))
      (split (unwrap! (map-get? royalty-splits { content-id: content-id, beneficiary: tx-sender }) 
                      err-unauthorized))
      (pending (get amount (get-pending-claims content-id tx-sender)))
      (claimable-amount (/ (* (get total-revenue content) (get percentage split)) u10000))
      (already-claimed (get total-claimed split))
      (to-claim (- claimable-amount already-claimed))
    )
    (asserts! (> to-claim u0) err-no-claimable-amount)
    
    ;; Transfer payment
    (try! (as-contract (stx-transfer? to-claim tx-sender tx-sender)))
    
    ;; Update claimed amount
    (map-set royalty-splits
      { content-id: content-id, beneficiary: tx-sender }
      (merge split { total-claimed: claimable-amount })
    )
    
    (ok to-claim)
  )
)

;; Withdraw Platform Fees (owner only)
(define-public (withdraw-platform-fees (amount uint))
  (let
    (
      (balance (var-get platform-balance))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount balance) err-insufficient-balance)
    
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set platform-balance (- balance amount))
    (ok true)
  )
)

;; Update Platform Fee (owner only)
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u1000) err-invalid-percentage) ;; Max 10%
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

;; Deactivate Content
(define-public (deactivate-content (content-id uint))
  (let
    (
      (content (unwrap! (map-get? ip-content { content-id: content-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner content)) err-unauthorized)
    (map-set ip-content
      { content-id: content-id }
      (merge content { is-active: false })
    )
    (ok true)
  )
)

;; Stop Stream
(define-public (stop-stream (stream-id uint))
  (let
    (
      (stream (unwrap! (map-get? revenue-streams { stream-id: stream-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get payer stream)) err-unauthorized)
    (asserts! (get is-active stream) err-stream-not-active)
    
    (map-set revenue-streams
      { stream-id: stream-id }
      (merge stream { is-active: false })
    )
    (ok true)
  )
)