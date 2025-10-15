;; Bandwidth Sharing Rewards System
;; Reward users for sharing bandwidth and storage, optimize video delivery networks,
;; calculate contribution metrics, distribute token incentives, and maintain service quality standards

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_INSUFFICIENT_STAKE (err u402))
(define-constant ERR_NODE_OFFLINE (err u410))
(define-constant ERR_QUALITY_TOO_LOW (err u411))

(define-constant MIN_STAKE_AMOUNT u5000000) ;; 5 STX in microSTX
(define-constant MIN_BANDWIDTH_MBPS u10) ;; 10 Mbps minimum
(define-constant MIN_STORAGE_GB u100) ;; 100 GB minimum
(define-constant REWARD_CALCULATION_PERIOD u144) ;; ~24 hours in blocks
(define-constant MIN_UPTIME_PERCENTAGE u8000) ;; 80% minimum uptime
(define-constant QUALITY_THRESHOLD u7500) ;; 75% quality score minimum

;; Data Variables
(define-data-var next-node-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var total-network-bandwidth uint u0)
(define-data-var total-network-storage uint u0)
(define-data-var reward-pool-balance uint u0)
(define-data-var current-epoch uint u1)

;; Data Maps
(define-map network-nodes
    { node-id: uint }
    {
        owner: principal,
        stake-amount: uint,
        bandwidth-capacity: uint,
        storage-capacity: uint,
        location: (string-ascii 50),
        uptime-score: uint,
        quality-score: uint,
        total-earnings: uint,
        registration-time: uint,
        last-heartbeat: uint,
        status: (string-ascii 20),
        reputation: uint
    }
)

(define-map node-by-owner
    { owner: principal }
    { node-id: uint }
)

(define-map bandwidth-contributions
    { node-id: uint, epoch: uint }
    {
        bytes-served: uint,
        sessions-served: uint,
        average-speed: uint,
        uptime-minutes: uint,
        quality-metrics: uint,
        reward-earned: uint,
        calculated: bool
    }
)

(define-map delivery-sessions
    { session-id: uint }
    {
        content-hash: (string-ascii 64),
        serving-node: uint,
        requesting-peer: principal,
        bytes-transferred: uint,
        session-duration: uint,
        quality-score: uint,
        started-at: uint,
        completed-at: (optional uint),
        status: (string-ascii 20)
    }
)

(define-map network-topology
    { node-id: uint }
    {
        connected-peers: (list 50 uint),
        peer-latencies: (list 50 uint),
        routing-efficiency: uint,
        load-balance-score: uint
    }
)

(define-map quality-reports
    { reporter: principal, node-id: uint, epoch: uint }
    {
        latency-ms: uint,
        throughput-mbps: uint,
        success-rate: uint,
        report-timestamp: uint,
        verified: bool
    }
)

(define-map reward-distributions
    { node-id: uint, epoch: uint }
    {
        base-reward: uint,
        performance-bonus: uint,
        quality-bonus: uint,
        total-reward: uint,
        distributed: bool,
        distribution-time: uint
    }
)

(define-map node-penalties
    { node-id: uint }
    {
        total-penalties: uint,
        quality-violations: uint,
        uptime-violations: uint,
        last-penalty-time: uint,
        penalty-score: uint
    }
)

;; Private Functions
(define-private (is-contract-owner (user principal))
    (is-eq user CONTRACT_OWNER)
)

(define-private (get-current-time)
    stacks-block-height
)

(define-private (calculate-base-reward (bandwidth-contributed uint) (storage-contributed uint))
    (let (
        (bandwidth-weight u60) ;; 60% weight for bandwidth
        (storage-weight u40) ;; 40% weight for storage
        (bandwidth-reward (/ (* bandwidth-contributed bandwidth-weight) u100))
        (storage-reward (/ (* storage-contributed storage-weight) u100))
    )
        (+ bandwidth-reward storage-reward)
    )
)

(define-private (calculate-quality-bonus (quality-score uint))
    (if (>= quality-score u9000) ;; 90%+ quality
        u50 ;; 50% bonus
        (if (>= quality-score u8000) ;; 80%+ quality
            u25 ;; 25% bonus
            u0 ;; No bonus
        )
    )
)

(define-private (is-node-owner (node-id uint) (user principal))
    (match (map-get? network-nodes { node-id: node-id })
        node-data (is-eq (get owner node-data) user)
        false
    )
)

(define-private (update-node-reputation (node-id uint) (performance-delta int))
    (let (
        (node-data (unwrap-panic (map-get? network-nodes { node-id: node-id })))
        (current-reputation (get reputation node-data))
        (new-reputation 
            (if (> performance-delta 0)
                (+ current-reputation (to-uint performance-delta))
                (if (> current-reputation (to-uint (* performance-delta -1)))
                    (- current-reputation (to-uint (* performance-delta -1)))
                    u0
                )
            )
        )
    )
        (map-set network-nodes { node-id: node-id }
            (merge node-data { reputation: new-reputation })
        )
    )
)

;; Public Functions

;; Register as a bandwidth sharing node
(define-public (register-node 
    (stake-amount uint)
    (bandwidth-capacity uint)
    (storage-capacity uint)
    (location (string-ascii 50))
)
    (let (
        (node-id (var-get next-node-id))
        (current-time (get-current-time))
    )
        (if (and 
            (>= stake-amount MIN_STAKE_AMOUNT)
            (>= bandwidth-capacity MIN_BANDWIDTH_MBPS)
            (>= storage-capacity MIN_STORAGE_GB)
            (is-none (map-get? node-by-owner { owner: tx-sender }))
        )
            (begin
                ;; Transfer stake to contract
                (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
                ;; Register node
                (map-set network-nodes { node-id: node-id }
                    {
                        owner: tx-sender,
                        stake-amount: stake-amount,
                        bandwidth-capacity: bandwidth-capacity,
                        storage-capacity: storage-capacity,
                        location: location,
                        uptime-score: u10000, ;; Start with 100%
                        quality-score: u10000, ;; Start with 100%
                        total-earnings: u0,
                        registration-time: current-time,
                        last-heartbeat: current-time,
                        status: "active",
                        reputation: u1000 ;; Starting reputation
                    }
                )
                (map-set node-by-owner { owner: tx-sender } { node-id: node-id })
                ;; Initialize node penalties
                (map-set node-penalties { node-id: node-id }
                    {
                        total-penalties: u0,
                        quality-violations: u0,
                        uptime-violations: u0,
                        last-penalty-time: u0,
                        penalty-score: u0
                    }
                )
                ;; Update network totals
                (var-set total-network-bandwidth (+ (var-get total-network-bandwidth) bandwidth-capacity))
                (var-set total-network-storage (+ (var-get total-network-storage) storage-capacity))
                (var-set next-node-id (+ node-id u1))
                (ok node-id)
            )
            ERR_INVALID_INPUT
        )
    )
)

;; Update node heartbeat and status
(define-public (send-heartbeat (node-id uint) (current-load uint) (available-bandwidth uint))
    (let (
        (node-data (map-get? network-nodes { node-id: node-id }))
        (current-time (get-current-time))
    )
        (match node-data
            node-info
            (if (is-node-owner node-id tx-sender)
                (begin
                    (map-set network-nodes { node-id: node-id }
                        (merge node-info {
                            last-heartbeat: current-time,
                            status: "active"
                        })
                    )
                    (ok true)
                )
                ERR_UNAUTHORIZED
            )
            ERR_NOT_FOUND
        )
    )
)

;; Start a content delivery session
(define-public (start-delivery-session 
    (content-hash (string-ascii 64))
    (serving-node-id uint)
    (estimated-bytes uint)
)
    (let (
        (session-id (var-get next-session-id))
        (current-time (get-current-time))
        (node-data (map-get? network-nodes { node-id: serving-node-id }))
    )
        (match node-data
            node-info
            (if (is-eq (get status node-info) "active")
                (begin
                    (map-set delivery-sessions { session-id: session-id }
                        {
                            content-hash: content-hash,
                            serving-node: serving-node-id,
                            requesting-peer: tx-sender,
                            bytes-transferred: u0,
                            session-duration: u0,
                            quality-score: u0,
                            started-at: current-time,
                            completed-at: none,
                            status: "active"
                        }
                    )
                    (var-set next-session-id (+ session-id u1))
                    (ok session-id)
                )
                ERR_NODE_OFFLINE
            )
            ERR_NOT_FOUND
        )
    )
)

;; Complete a delivery session
(define-public (complete-delivery-session 
    (session-id uint)
    (bytes-transferred uint)
    (quality-score uint)
)
    (let (
        (session-data (map-get? delivery-sessions { session-id: session-id }))
        (current-time (get-current-time))
    )
        (match session-data
            session-info
            (if (or 
                (is-eq tx-sender (get requesting-peer session-info))
                (is-node-owner (get serving-node session-info) tx-sender)
            )
                (let (
                    (session-duration (- current-time (get started-at session-info)))
                    (serving-node-id (get serving-node session-info))
                    (active-epoch (var-get current-epoch))
                )
                    (begin
                        ;; Update session
                        (map-set delivery-sessions { session-id: session-id }
                            (merge session-info {
                                bytes-transferred: bytes-transferred,
                                session-duration: session-duration,
                                quality-score: quality-score,
                                completed-at: (some current-time),
                                status: "completed"
                            })
                        )
                        ;; Update node contributions
                        (let (
                            (current-contribution (default-to 
                                {
                                    bytes-served: u0,
                                    sessions-served: u0,
                                    average-speed: u0,
                                    uptime-minutes: u0,
                                    quality-metrics: u0,
                                    reward-earned: u0,
                                    calculated: false
                                }
                                (map-get? bandwidth-contributions { node-id: serving-node-id, epoch: active-epoch })
                            ))
                        )
                            (map-set bandwidth-contributions { node-id: serving-node-id, epoch: active-epoch }
                                (merge current-contribution {
                                    bytes-served: (+ (get bytes-served current-contribution) bytes-transferred),
                                    sessions-served: (+ (get sessions-served current-contribution) u1),
                                    quality-metrics: quality-score
                                })
                            )
                        )
                        (ok true)
                    )
                )
                ERR_UNAUTHORIZED
            )
            ERR_NOT_FOUND
        )
    )
)

;; Submit quality report for a node
(define-public (submit-quality-report 
    (node-id uint)
    (latency-ms uint)
    (throughput-mbps uint)
    (success-rate uint)
)
    (let (
        (current-time (get-current-time))
        (active-epoch (var-get current-epoch))
    )
        (if (and 
            (<= latency-ms u1000) ;; Max 1 second latency
            (>= success-rate u0)
            (<= success-rate u10000) ;; 0-100%
        )
            (begin
                (map-set quality-reports { reporter: tx-sender, node-id: node-id, epoch: active-epoch }
                    {
                        latency-ms: latency-ms,
                        throughput-mbps: throughput-mbps,
                        success-rate: success-rate,
                        report-timestamp: current-time,
                        verified: false
                    }
                )
                (ok true)
            )
            ERR_INVALID_INPUT
        )
    )
)

;; Calculate and distribute rewards for an epoch
(define-public (distribute-epoch-rewards (node-id uint) (epoch uint))
    (let (
        (contribution-data (map-get? bandwidth-contributions { node-id: node-id, epoch: epoch }))
        (node-data (map-get? network-nodes { node-id: node-id }))
    )
        (if (and (is-some contribution-data) (is-some node-data))
            (let (
                (contribution (unwrap-panic contribution-data))
                (node-info (unwrap-panic node-data))
                (base-reward (calculate-base-reward (get bytes-served contribution) u0))
                (quality-bonus-pct (calculate-quality-bonus (get quality-metrics contribution)))
                (quality-bonus (/ (* base-reward quality-bonus-pct) u100))
                (total-reward (+ base-reward quality-bonus))
            )
                (if (not (get calculated contribution))
                    (begin
                        ;; Record reward distribution
                        (map-set reward-distributions { node-id: node-id, epoch: epoch }
                            {
                                base-reward: base-reward,
                                performance-bonus: u0,
                                quality-bonus: quality-bonus,
                                total-reward: total-reward,
                                distributed: true,
                                distribution-time: (get-current-time)
                            }
                        )
                        ;; Transfer reward to node owner
                        (try! (as-contract (stx-transfer? total-reward tx-sender (get owner node-info))))
                        ;; Update node earnings
                        (map-set network-nodes { node-id: node-id }
                            (merge node-info { total-earnings: (+ (get total-earnings node-info) total-reward) })
                        )
                        ;; Mark contribution as calculated
                        (map-set bandwidth-contributions { node-id: node-id, epoch: epoch }
                            (merge contribution { reward-earned: total-reward, calculated: true })
                        )
                        ;; Update reputation
                        (update-node-reputation node-id 10)
                        (ok total-reward)
                    )
                    ERR_ALREADY_EXISTS ;; Already calculated
                )
            )
            ERR_NOT_FOUND
        )
    )
)

;; Advance to next epoch (admin function)
(define-public (advance-epoch)
    (if (is-contract-owner tx-sender)
        (begin
            (var-set current-epoch (+ (var-get current-epoch) u1))
            (ok (var-get current-epoch))
        )
        ERR_UNAUTHORIZED
    )
)

;; Read-only Functions

;; Get node information
(define-read-only (get-node (node-id uint))
    (map-get? network-nodes { node-id: node-id })
)

;; Get delivery session information
(define-read-only (get-delivery-session (session-id uint))
    (map-get? delivery-sessions { session-id: session-id })
)

;; Get node contributions for an epoch
(define-read-only (get-node-contributions (node-id uint) (epoch uint))
    (map-get? bandwidth-contributions { node-id: node-id, epoch: epoch })
)

;; Get network statistics
(define-read-only (get-network-stats)
    {
        total-bandwidth: (var-get total-network-bandwidth),
        total-storage: (var-get total-network-storage),
        current-epoch: (var-get current-epoch),
        reward-pool: (var-get reward-pool-balance)
    }
)

;; Get node ID by owner
(define-read-only (get-node-id-by-owner (owner principal))
    (map-get? node-by-owner { owner: owner })
)

