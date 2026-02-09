;; title: waste-marketplace
;; version: 1.0.0
;; summary: Agro-Waste Marketplace - Connecting waste producers to recyclers
;; description: A decentralized marketplace for agricultural waste trading with escrow and rating system

;; ===== CONSTANTS =====
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-listing-not-available (err u104))
(define-constant err-insufficient-payment (err u105))
(define-constant err-already-purchased (err u106))
(define-constant err-transaction-not-found (err u107))
(define-constant err-invalid-rating (err u108))
(define-constant err-already-rated (err u109))
(define-constant err-delivery-not-confirmed (err u110))
(define-constant err-dispute-exists (err u111))

;; Waste listing statuses
(define-constant status-available u1)
(define-constant status-sold u2)
(define-constant status-delivered u3)
(define-constant status-disputed u4)

;; Transaction statuses
(define-constant tx-status-pending u1)
(define-constant tx-status-paid u2)
(define-constant tx-status-delivered u3)
(define-constant tx-status-completed u4)
(define-constant tx-status-disputed u5)

;; Waste types
(define-constant waste-type-organic u1)
(define-constant waste-type-crop-residue u2)
(define-constant waste-type-livestock u3)
(define-constant waste-type-compost u4)

;; ===== DATA VARIABLES =====
(define-data-var next-listing-id uint u1)
(define-data-var next-transaction-id uint u1)
(define-data-var total-listings uint u0)
(define-data-var total-transactions uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% fee

;; ===== DATA MAPS =====

;; User profiles with reputation data
(define-map user-profiles
    { user: principal }
    {
        name: (string-ascii 50),
        user-type: (string-ascii 20), ;; "producer" or "buyer"
        location: (string-ascii 100),
        total-ratings: uint,
        average-rating: uint, ;; out of 100
        total-transactions: uint,
        registration-block: uint
    }
)

;; Waste listings
(define-map waste-listings
    { listing-id: uint }
    {
        producer: principal,
        waste-type: uint,
        title: (string-ascii 100),
        description: (string-ascii 500),
        quantity: uint, ;; in kg
        price-per-kg: uint, ;; in microSTX
        location: (string-ascii 100),
        quality-grade: uint, ;; 1-5 scale
        status: uint,
        created-block: uint,
        updated-block: uint,
        organic-certified: bool,
        buyer: (optional principal)
    }
)

;; Transactions with escrow functionality
(define-map transactions
    { transaction-id: uint }
    {
        listing-id: uint,
        buyer: principal,
        producer: principal,
        total-amount: uint,
        platform-fee: uint,
        status: uint,
        created-block: uint,
        delivery-confirmed-block: (optional uint),
        dispute-reason: (optional (string-ascii 200)),
        escrow-amount: uint
    }
)

;; Transaction ratings (both ways)
(define-map transaction-ratings
    { transaction-id: uint, rater: principal }
    {
        rating: uint, ;; 1-100 scale
        comment: (string-ascii 200),
        rated-block: uint
    }
)

;; Active disputes
(define-map disputes
    { transaction-id: uint }
    {
        initiator: principal,
        reason: (string-ascii 200),
        created-block: uint,
        resolved: bool,
        resolution: (optional (string-ascii 200))
    }
)

;; ===== PRIVATE FUNCTIONS =====

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (update-user-rating (user principal) (new-rating uint))
    (let (
        (profile (unwrap! (map-get? user-profiles { user: user }) (err u999)))
        (current-total (get total-ratings profile))
        (current-avg (get average-rating profile))
        (new-total (+ current-total u1))
        (new-avg (/ (+ (* current-avg current-total) new-rating) new-total))
    )
        (map-set user-profiles
            { user: user }
            (merge profile {
                total-ratings: new-total,
                average-rating: new-avg
            })
        )
        (ok true)
    )
)

(define-private (transfer-with-fee (amount uint) (recipient principal))
    (let (
        (fee (calculate-platform-fee amount))
        (net-amount (- amount fee))
    )
        (try! (stx-transfer? fee tx-sender contract-owner))
        (try! (stx-transfer? net-amount tx-sender recipient))
        (ok net-amount)
    )
)

;; ===== PUBLIC FUNCTIONS =====

;; Register user profile
(define-public (register-user (name (string-ascii 50)) (user-type (string-ascii 20)) (location (string-ascii 100)))
    (let (
        (current-block stacks-block-height)
    )
        (asserts! (is-none (map-get? user-profiles { user: tx-sender })) err-unauthorized)
        (map-set user-profiles
            { user: tx-sender }
            {
                name: name,
                user-type: user-type,
                location: location,
                total-ratings: u0,
                average-rating: u0,
                total-transactions: u0,
                registration-block: current-block
            }
        )
        (ok true)
    )
)

;; List waste for sale
(define-public (list-waste 
    (waste-type uint)
    (title (string-ascii 100))
    (description (string-ascii 500))
    (quantity uint)
    (price-per-kg uint)
    (location (string-ascii 100))
    (quality-grade uint)
    (organic-certified bool)
)
    (let (
        (listing-id (var-get next-listing-id))
        (current-block stacks-block-height)
    )
        (asserts! (is-some (map-get? user-profiles { user: tx-sender })) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-amount)
        (asserts! (> price-per-kg u0) err-invalid-amount)
        (asserts! (and (>= quality-grade u1) (<= quality-grade u5)) err-invalid-amount)
        
        (map-set waste-listings
            { listing-id: listing-id }
            {
                producer: tx-sender,
                waste-type: waste-type,
                title: title,
                description: description,
                quantity: quantity,
                price-per-kg: price-per-kg,
                location: location,
                quality-grade: quality-grade,
                status: status-available,
                created-block: current-block,
                updated-block: current-block,
                organic-certified: organic-certified,
                buyer: none
            }
        )
        
        (var-set next-listing-id (+ listing-id u1))
        (var-set total-listings (+ (var-get total-listings) u1))
        (ok listing-id)
    )
)

;; Purchase waste with escrow
(define-public (purchase-waste (listing-id uint))
    (let (
        (listing (unwrap! (map-get? waste-listings { listing-id: listing-id }) err-not-found))
        (total-amount (* (get quantity listing) (get price-per-kg listing)))
        (platform-fee (calculate-platform-fee total-amount))
        (transaction-id (var-get next-transaction-id))
        (current-block stacks-block-height)
    )
        (asserts! (is-eq (get status listing) status-available) err-listing-not-available)
        (asserts! (not (is-eq tx-sender (get producer listing))) err-unauthorized)
        (asserts! (is-some (map-get? user-profiles { user: tx-sender })) err-unauthorized)
        
        ;; Transfer payment to escrow (contract)
        (try! (stx-transfer? (+ total-amount platform-fee) tx-sender (as-contract tx-sender)))
        
        ;; Update listing status
        (map-set waste-listings
            { listing-id: listing-id }
            (merge listing {
                status: status-sold,
                buyer: (some tx-sender),
                updated-block: current-block
            })
        )
        
        ;; Create transaction record
        (map-set transactions
            { transaction-id: transaction-id }
            {
                listing-id: listing-id,
                buyer: tx-sender,
                producer: (get producer listing),
                total-amount: total-amount,
                platform-fee: platform-fee,
                status: tx-status-paid,
                created-block: current-block,
                delivery-confirmed-block: none,
                dispute-reason: none,
                escrow-amount: (+ total-amount platform-fee)
            }
        )
        
        (var-set next-transaction-id (+ transaction-id u1))
        (var-set total-transactions (+ (var-get total-transactions) u1))
        (ok transaction-id)
    )
)

;; Confirm delivery and release payment
(define-public (confirm-delivery (transaction-id uint))
    (let (
        (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-transaction-not-found))
        (current-block stacks-block-height)
    )
        (asserts! (is-eq tx-sender (get buyer transaction)) err-unauthorized)
        (asserts! (is-eq (get status transaction) tx-status-paid) err-unauthorized)
        
        ;; Transfer payment to producer (minus platform fee)
        (try! (as-contract (stx-transfer? (get total-amount transaction) tx-sender (get producer transaction))))
        (try! (as-contract (stx-transfer? (get platform-fee transaction) tx-sender contract-owner)))
        
        ;; Update transaction status
        (map-set transactions
            { transaction-id: transaction-id }
            (merge transaction {
                status: tx-status-delivered,
                delivery-confirmed-block: (some current-block)
            })
        )
        
        ;; Update listing status
        (let (
            (listing (unwrap! (map-get? waste-listings { listing-id: (get listing-id transaction) }) err-not-found))
        )
            (map-set waste-listings
                { listing-id: (get listing-id transaction) }
                (merge listing {
                    status: status-delivered,
                    updated-block: current-block
                })
            )
        )
        
        (ok true)
    )
)

;; Rate a completed transaction
(define-public (rate-transaction (transaction-id uint) (rating uint) (comment (string-ascii 200)))
    (let (
        (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-transaction-not-found))
        (current-block stacks-block-height)
        (counterparty (if (is-eq tx-sender (get buyer transaction))
                         (get producer transaction)
                         (get buyer transaction)))
    )
        (asserts! (or (is-eq tx-sender (get buyer transaction)) 
                     (is-eq tx-sender (get producer transaction))) err-unauthorized)
        (asserts! (is-eq (get status transaction) tx-status-delivered) err-delivery-not-confirmed)
        (asserts! (and (>= rating u1) (<= rating u100)) err-invalid-rating)
        (asserts! (is-none (map-get? transaction-ratings { transaction-id: transaction-id, rater: tx-sender })) err-already-rated)
        
        ;; Store rating
        (map-set transaction-ratings
            { transaction-id: transaction-id, rater: tx-sender }
            {
                rating: rating,
                comment: comment,
                rated-block: current-block
            }
        )
        
        ;; Update counterparty's rating
        (try! (update-user-rating counterparty rating))
        
        ;; Check if both parties have rated to mark transaction complete
        (let (
            (buyer-rated (is-some (map-get? transaction-ratings { transaction-id: transaction-id, rater: (get buyer transaction) })))
            (producer-rated (is-some (map-get? transaction-ratings { transaction-id: transaction-id, rater: (get producer transaction) })))
        )
            (if (and buyer-rated producer-rated)
                (map-set transactions
                    { transaction-id: transaction-id }
                    (merge transaction { status: tx-status-completed })
                )
                true
            )
        )
        
        (ok true)
    )
)

;; Update waste listing status (producer only)
(define-public (update-waste-status (listing-id uint) (new-status uint))
    (let (
        (listing (unwrap! (map-get? waste-listings { listing-id: listing-id }) err-not-found))
        (current-block stacks-block-height)
    )
        (asserts! (is-eq tx-sender (get producer listing)) err-unauthorized)
        (map-set waste-listings
            { listing-id: listing-id }
            (merge listing {
                status: new-status,
                updated-block: current-block
            })
        )
        (ok true)
    )
)

;; Initiate dispute
(define-public (initiate-dispute (transaction-id uint) (reason (string-ascii 200)))
    (let (
        (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-transaction-not-found))
        (current-block stacks-block-height)
    )
        (asserts! (or (is-eq tx-sender (get buyer transaction)) 
                     (is-eq tx-sender (get producer transaction))) err-unauthorized)
        (asserts! (is-none (map-get? disputes { transaction-id: transaction-id })) err-dispute-exists)
        
        (map-set disputes
            { transaction-id: transaction-id }
            {
                initiator: tx-sender,
                reason: reason,
                created-block: current-block,
                resolved: false,
                resolution: none
            }
        )
        
        (map-set transactions
            { transaction-id: transaction-id }
            (merge transaction {
                status: tx-status-disputed,
                dispute-reason: (some reason)
            })
        )
        
        (ok true)
    )
)

;; Resolve dispute (contract owner only)
(define-public (resolve-dispute (transaction-id uint) (resolution (string-ascii 200)) (refund-buyer bool))
    (let (
        (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-transaction-not-found))
        (dispute (unwrap! (map-get? disputes { transaction-id: transaction-id }) err-not-found))
        (current-block stacks-block-height)
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (get resolved dispute)) err-not-found)
        
        ;; Handle escrow based on resolution
        (if refund-buyer
            ;; Refund buyer (minus platform fee)
            (try! (as-contract (stx-transfer? (get total-amount transaction) tx-sender (get buyer transaction))))
            ;; Pay producer (minus platform fee)
            (try! (as-contract (stx-transfer? (get total-amount transaction) tx-sender (get producer transaction))))
        )
        
        ;; Platform fee goes to contract owner
        (try! (as-contract (stx-transfer? (get platform-fee transaction) tx-sender contract-owner)))
        
        ;; Mark dispute as resolved
        (map-set disputes
            { transaction-id: transaction-id }
            (merge dispute {
                resolved: true,
                resolution: (some resolution)
            })
        )
        
        (map-set transactions
            { transaction-id: transaction-id }
            (merge transaction {
                status: tx-status-completed
            })
        )
        
        (ok true)
    )
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get waste listing details
(define-read-only (get-waste-listing (listing-id uint))
    (map-get? waste-listings { listing-id: listing-id })
)

;; Get user profile
(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles { user: user })
)

;; Get transaction details
(define-read-only (get-transaction (transaction-id uint))
    (map-get? transactions { transaction-id: transaction-id })
)

;; Get transaction rating
(define-read-only (get-transaction-rating (transaction-id uint) (rater principal))
    (map-get? transaction-ratings { transaction-id: transaction-id, rater: rater })
)

;; Get dispute details
(define-read-only (get-dispute (transaction-id uint))
    (map-get? disputes { transaction-id: transaction-id })
)

;; Get contract stats
(define-read-only (get-contract-stats)
    {
        total-listings: (var-get total-listings),
        total-transactions: (var-get total-transactions),
        next-listing-id: (var-get next-listing-id),
        next-transaction-id: (var-get next-transaction-id),
        platform-fee-rate: (var-get platform-fee-rate)
    }
)

;; Check if listing is available
(define-read-only (is-listing-available (listing-id uint))
    (match (map-get? waste-listings { listing-id: listing-id })
        listing (is-eq (get status listing) status-available)
        false
    )
)

;; Get platform fee for amount
(define-read-only (get-platform-fee (amount uint))
    (calculate-platform-fee amount)
)

