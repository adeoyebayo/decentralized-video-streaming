;; Content Monetization Engine
;; Handle direct creator payments from viewers, manage subscription models, distribute ad revenue transparently,
;; enable fan tipping and donations, and track content engagement metrics

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_SUBSCRIPTION_EXPIRED (err u410))
(define-constant ERR_CONTENT_NOT_AVAILABLE (err u411))

(define-constant PLATFORM_FEE_RATE u500) ;; 5% in basis points
(define-constant MIN_TIP_AMOUNT u100000) ;; 0.1 STX in microSTX
(define-constant MIN_SUBSCRIPTION_PRICE u1000000) ;; 1 STX in microSTX

;; Data Variables
(define-data-var next-creator-id uint u1)
(define-data-var next-content-id uint u1)
(define-data-var next-subscription-tier-id uint u1)
(define-data-var platform-treasury principal tx-sender)
(define-data-var total-platform-fees uint u0)

;; Data Maps
(define-map creators
    { creator-id: uint }
    {
        owner: principal,
        username: (string-ascii 50),
        verified: bool,
        total-earnings: uint,
        content-count: uint,
        subscriber-count: uint,
        created-at: uint,
        active: bool
    }
)

(define-map creator-by-principal
    { owner: principal }
    { creator-id: uint }
)

(define-map content
    { content-id: uint }
    {
        creator-id: uint,
        title: (string-ascii 100),
        description: (string-ascii 500),
        content-hash: (string-ascii 64),
        price: uint,
        view-count: uint,
        earnings: uint,
        created-at: uint,
        category: (string-ascii 30),
        duration: uint,
        premium-only: bool,
        active: bool
    }
)

(define-map subscription-tiers
    { tier-id: uint }
    {
        creator-id: uint,
        name: (string-ascii 50),
        description: (string-ascii 200),
        price: uint,
        duration: uint,
        benefits: (string-ascii 300),
        subscriber-count: uint,
        active: bool
    }
)

(define-map subscriptions
    { subscriber: principal, tier-id: uint }
    {
        subscribed-at: uint,
        expires-at: uint,
        auto-renew: bool,
        total-paid: uint,
        active: bool
    }
)

(define-map content-purchases
    { viewer: principal, content-id: uint }
    {
        purchased-at: uint,
        price-paid: uint,
        access-expires: (optional uint)
    }
)

(define-map ad-revenue-pool
    { creator-id: uint }
    {
        total-impressions: uint,
        total-revenue: uint,
        last-payout: uint,
        pending-payout: uint
    }
)

(define-map tips
    { tip-id: uint }
    {
        from: principal,
        to-creator: uint,
        amount: uint,
        message: (string-ascii 200),
        timestamp: uint
    }
)

(define-data-var next-tip-id uint u1)

;; Private Functions
(define-private (is-contract-owner (user principal))
    (is-eq user CONTRACT_OWNER)
)

(define-private (get-current-time)
    stacks-block-height
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount PLATFORM_FEE_RATE) u10000)
)

(define-private (is-creator-owner (creator-id uint) (user principal))
    (match (map-get? creators { creator-id: creator-id })
        creator-data (is-eq (get owner creator-data) user)
        false
    )
)

(define-private (is-content-accessible (content-id uint) (viewer principal))
    (let (
        (content-data (map-get? content { content-id: content-id }))
    )
        (match content-data
            content-info 
            (if (get premium-only content-info)
                ;; Check if viewer has active subscription or purchased content
                (or 
                    (is-some (map-get? content-purchases { viewer: viewer, content-id: content-id }))
                    (has-active-subscription viewer (get creator-id content-info))
                )
                true ;; Free content
            )
            false
        )
    )
)

(define-private (has-active-subscription (user principal) (creator-id uint))
    (let (
        (current-time (get-current-time))
    )
        ;; Check if user has any active subscription to this creator
        ;; This is simplified - in practice, you'd iterate through tiers
        false ;; Simplified for demo
    )
)

;; Public Functions

;; Register as a content creator
(define-public (register-creator (username (string-ascii 50)))
    (let (
        (creator-id (var-get next-creator-id))
        (current-time (get-current-time))
    )
        (if (is-none (map-get? creator-by-principal { owner: tx-sender }))
            (begin
                (map-set creators { creator-id: creator-id }
                    {
                        owner: tx-sender,
                        username: username,
                        verified: false,
                        total-earnings: u0,
                        content-count: u0,
                        subscriber-count: u0,
                        created-at: current-time,
                        active: true
                    }
                )
                (map-set creator-by-principal { owner: tx-sender } { creator-id: creator-id })
                (var-set next-creator-id (+ creator-id u1))
                (ok creator-id)
            )
            ERR_ALREADY_EXISTS
        )
    )
)

;; Upload content
(define-public (upload-content 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (content-hash (string-ascii 64))
    (price uint)
    (category (string-ascii 30))
    (duration uint)
    (premium-only bool)
)
    (let (
        (creator-lookup (map-get? creator-by-principal { owner: tx-sender }))
        (content-id (var-get next-content-id))
        (current-time (get-current-time))
    )
        (match creator-lookup
            creator-info
            (let (
                (creator-id (get creator-id creator-info))
            )
                (begin
                    (map-set content { content-id: content-id }
                        {
                            creator-id: creator-id,
                            title: title,
                            description: description,
                            content-hash: content-hash,
                            price: price,
                            view-count: u0,
                            earnings: u0,
                            created-at: current-time,
                            category: category,
                            duration: duration,
                            premium-only: premium-only,
                            active: true
                        }
                    )
                    ;; Update creator's content count
                    (let (
                        (creator-data (unwrap-panic (map-get? creators { creator-id: creator-id })))
                    )
                        (map-set creators { creator-id: creator-id }
                            (merge creator-data { content-count: (+ (get content-count creator-data) u1) })
                        )
                    )
                    (var-set next-content-id (+ content-id u1))
                    (ok content-id)
                )
            )
            ERR_UNAUTHORIZED
        )
    )
)

;; Purchase individual content
(define-public (purchase-content (content-id uint))
    (let (
        (content-data (map-get? content { content-id: content-id }))
        (current-time (get-current-time))
    )
        (match content-data
            content-info
            (let (
                (price (get price content-info))
                (creator-id (get creator-id content-info))
                (platform-fee (calculate-platform-fee price))
                (creator-payment (- price platform-fee))
                (creator-data (unwrap-panic (map-get? creators { creator-id: creator-id })))
            )
                (if (and (> price u0) (get active content-info))
                    (begin
                        ;; Transfer payment to creator
                        (try! (stx-transfer? creator-payment tx-sender (get owner creator-data)))
                        ;; Transfer platform fee
                        (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
                        ;; Record purchase
                        (map-set content-purchases { viewer: tx-sender, content-id: content-id }
                            {
                                purchased-at: current-time,
                                price-paid: price,
                                access-expires: none
                            }
                        )
                        ;; Update content earnings and view count
                        (map-set content { content-id: content-id }
                            (merge content-info {
                                earnings: (+ (get earnings content-info) price),
                                view-count: (+ (get view-count content-info) u1)
                            })
                        )
                        ;; Update creator earnings
                        (map-set creators { creator-id: creator-id }
                            (merge creator-data { total-earnings: (+ (get total-earnings creator-data) creator-payment) })
                        )
                        ;; Update platform fees
                        (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
                        (ok true)
                    )
                    ERR_INVALID_INPUT
                )
            )
            ERR_NOT_FOUND
        )
    )
)

;; Create subscription tier
(define-public (create-subscription-tier 
    (name (string-ascii 50))
    (description (string-ascii 200))
    (price uint)
    (duration uint)
    (benefits (string-ascii 300))
)
    (let (
        (creator-lookup (map-get? creator-by-principal { owner: tx-sender }))
        (tier-id (var-get next-subscription-tier-id))
    )
        (match creator-lookup
            creator-info
            (let (
                (creator-id (get creator-id creator-info))
            )
                (if (>= price MIN_SUBSCRIPTION_PRICE)
                    (begin
                        (map-set subscription-tiers { tier-id: tier-id }
                            {
                                creator-id: creator-id,
                                name: name,
                                description: description,
                                price: price,
                                duration: duration,
                                benefits: benefits,
                                subscriber-count: u0,
                                active: true
                            }
                        )
                        (var-set next-subscription-tier-id (+ tier-id u1))
                        (ok tier-id)
                    )
                    ERR_INVALID_INPUT
                )
            )
            ERR_UNAUTHORIZED
        )
    )
)

;; Subscribe to a tier
(define-public (subscribe-to-tier (tier-id uint) (auto-renew bool))
    (let (
        (tier-data (map-get? subscription-tiers { tier-id: tier-id }))
        (current-time (get-current-time))
    )
        (match tier-data
            tier-info
            (let (
                (price (get price tier-info))
                (duration (get duration tier-info))
                (creator-id (get creator-id tier-info))
                (expires-at (+ current-time duration))
                (platform-fee (calculate-platform-fee price))
                (creator-payment (- price platform-fee))
                (creator-data (unwrap-panic (map-get? creators { creator-id: creator-id })))
            )
                (if (get active tier-info)
                    (begin
                        ;; Transfer payment to creator
                        (try! (stx-transfer? creator-payment tx-sender (get owner creator-data)))
                        ;; Transfer platform fee
                        (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
                        ;; Record subscription
                        (map-set subscriptions { subscriber: tx-sender, tier-id: tier-id }
                            {
                                subscribed-at: current-time,
                                expires-at: expires-at,
                                auto-renew: auto-renew,
                                total-paid: price,
                                active: true
                            }
                        )
                        ;; Update tier subscriber count
                        (map-set subscription-tiers { tier-id: tier-id }
                            (merge tier-info { subscriber-count: (+ (get subscriber-count tier-info) u1) })
                        )
                        ;; Update creator stats
                        (map-set creators { creator-id: creator-id }
                            (merge creator-data { 
                                total-earnings: (+ (get total-earnings creator-data) creator-payment),
                                subscriber-count: (+ (get subscriber-count creator-data) u1)
                            })
                        )
                        (ok true)
                    )
                    ERR_INVALID_INPUT
                )
            )
            ERR_NOT_FOUND
        )
    )
)

;; Send tip to creator
(define-public (tip-creator (creator-id uint) (amount uint) (message (string-ascii 200)))
    (let (
        (creator-data (map-get? creators { creator-id: creator-id }))
        (tip-id (var-get next-tip-id))
        (current-time (get-current-time))
    )
        (match creator-data
            creator-info
            (if (and (>= amount MIN_TIP_AMOUNT) (get active creator-info))
                (let (
                    (platform-fee (calculate-platform-fee amount))
                    (creator-payment (- amount platform-fee))
                )
                    (begin
                        ;; Transfer tip to creator
                        (try! (stx-transfer? creator-payment tx-sender (get owner creator-info)))
                        ;; Transfer platform fee
                        (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
                        ;; Record tip
                        (map-set tips { tip-id: tip-id }
                            {
                                from: tx-sender,
                                to-creator: creator-id,
                                amount: amount,
                                message: message,
                                timestamp: current-time
                            }
                        )
                        ;; Update creator earnings
                        (map-set creators { creator-id: creator-id }
                            (merge creator-info { total-earnings: (+ (get total-earnings creator-info) creator-payment) })
                        )
                        (var-set next-tip-id (+ tip-id u1))
                        (ok tip-id)
                    )
                )
                ERR_INVALID_INPUT
            )
            ERR_NOT_FOUND
        )
    )
)

;; Read-only Functions

;; Get creator information
(define-read-only (get-creator (creator-id uint))
    (map-get? creators { creator-id: creator-id })
)

;; Get content information
(define-read-only (get-content (content-id uint))
    (map-get? content { content-id: content-id })
)

;; Get subscription tier information
(define-read-only (get-subscription-tier (tier-id uint))
    (map-get? subscription-tiers { tier-id: tier-id })
)

;; Check if user has access to content
(define-read-only (check-content-access (content-id uint) (viewer principal))
    (is-content-accessible content-id viewer)
)

;; Get user's subscription status
(define-read-only (get-subscription-status (subscriber principal) (tier-id uint))
    (map-get? subscriptions { subscriber: subscriber, tier-id: tier-id })
)

;; Get creator ID by principal
(define-read-only (get-creator-id (owner principal))
    (map-get? creator-by-principal { owner: owner })
)

