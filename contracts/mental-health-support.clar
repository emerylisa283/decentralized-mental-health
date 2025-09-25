;; Decentralized Mental Health Support Platform
;; title: mental-health-support
;; version: 1.0.0
;; summary: Anonymous mental health support platform with peer counseling and professional referrals
;; description: This contract facilitates anonymous mental health support, peer counseling matching, and professional referrals

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-USER-NOT-FOUND (err u101))
(define-constant ERR-COUNSELOR-NOT-FOUND (err u102))
(define-constant ERR-SESSION-NOT-FOUND (err u103))
(define-constant ERR-INVALID-STATUS (err u104))
(define-constant ERR-INSUFFICIENT-BALANCE (err u105))
(define-constant ERR-INVALID-CREDENTIALS (err u106))
(define-constant ERR-PLATFORM-PAUSED (err u107))
(define-constant ERR-ALREADY-REGISTERED (err u108))
(define-constant ERR-INVALID-RATING (err u109))
(define-constant ERR-SESSION-CONFLICT (err u110))
(define-constant ERR-EMERGENCY-ACTIVE (err u111))

;; Platform constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-SESSION-PAYMENT u1000000) ;; 1 STX minimum
(define-constant SESSION-DURATION u72) ;; ~12 hours in blocks
(define-constant COUNSELOR-STAKE-AMOUNT u10000000) ;; 10 STX stake
(define-constant EMERGENCY-RESPONSE-TIME u6) ;; ~1 hour in blocks
(define-constant MAX-RATING u5)
(define-constant PLATFORM-FEE-RATE u50) ;; 5% platform fee

;; User types
(define-constant USER-TYPE-SEEKER u1)
(define-constant USER-TYPE-PEER-COUNSELOR u2)
(define-constant USER-TYPE-PROFESSIONAL u3)
(define-constant USER-TYPE-ADMIN u4)

;; Session status
(define-constant SESSION-PENDING u0)
(define-constant SESSION-MATCHED u1)
(define-constant SESSION-ACTIVE u2)
(define-constant SESSION-COMPLETED u3)
(define-constant SESSION-CANCELLED u4)
(define-constant SESSION-EMERGENCY u5)

;; Support categories
(define-constant CATEGORY-ANXIETY u1)
(define-constant CATEGORY-DEPRESSION u2)
(define-constant CATEGORY-TRAUMA u3)
(define-constant CATEGORY-ADDICTION u4)
(define-constant CATEGORY-RELATIONSHIPS u5)
(define-constant CATEGORY-GENERAL u6)
(define-constant CATEGORY-CRISIS u7)

;; Data variables
(define-data-var platform-paused bool false)
(define-data-var next-user-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var total-sessions uint u0)
(define-data-var platform-fund uint u0)
(define-data-var emergency-fund uint u0)

;; User data structure
(define-map users
    { user-id: uint }
    {
        anonymous-hash: (buff 32),
        user-type: uint,
        registration-block: uint,
        is-active: bool,
        reputation-score: uint,
        total-sessions: uint,
        specialization: uint, ;; for counselors
        stake-amount: uint ;; for counselors
    }
)

;; Anonymous identity mapping
(define-map user-identities
    { anonymous-hash: (buff 32) }
    { user-id: uint }
)

;; Session data structure
(define-map sessions
    { session-id: uint }
    {
        seeker-id: uint,
        counselor-id: uint,
        category: uint,
        urgency-level: uint,
        payment-amount: uint,
        session-status: uint,
        start-block: uint,
        end-block: uint,
        rating: uint,
        is-emergency: bool
    }
)

;; Counselor availability
(define-map counselor-availability
    { counselor-id: uint }
    {
        is-available: bool,
        specializations: (list 10 uint),
        max-concurrent-sessions: uint,
        current-sessions: uint,
        next-available-block: uint
    }
)

;; Emergency response tracking
(define-map emergency-responses
    { session-id: uint }
    {
        trigger-block: uint,
        response-counselor: uint,
        professional-referral: (optional uint),
        resolution-status: uint,
        follow-up-required: bool
    }
)

;; Support request queue
(define-map support-queue
    { queue-position: uint }
    {
        seeker-id: uint,
        category: uint,
        urgency-level: uint,
        request-block: uint,
        payment-escrowed: uint
    }
)

;; Platform statistics
(define-map daily-stats
    { date-block: uint }
    {
        total-sessions: uint,
        emergency-sessions: uint,
        average-wait-time: uint,
        satisfaction-score: uint
    }
)

;; Peer feedback system
(define-map session-feedback
    { session-id: uint }
    {
        seeker-rating: uint,
        counselor-rating: uint,
        helpfulness-score: uint,
        would-recommend: bool,
        feedback-text: (string-ascii 500)
    }
)

;; Professional referral tracking
(define-map professional-referrals
    { referral-id: uint }
    {
        from-session: uint,
        professional-id: uint,
        referral-reason: uint,
        urgency: uint,
        status: uint
    }
)

;; Queue management
(define-data-var queue-head uint u0)
(define-data-var queue-tail uint u0)
(define-data-var next-referral-id uint u1)

;; Public Functions

;; Register new user (anonymous)
(define-public (register-user (anonymous-hash (buff 32)) (user-type uint))
    (let (
        (user-id (var-get next-user-id))
        (existing-user (map-get? user-identities { anonymous-hash: anonymous-hash }))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (is-none existing-user) ERR-ALREADY-REGISTERED)
        (asserts! (is-valid-user-type user-type) ERR-INVALID-STATUS)
        
        ;; Create user record
        (map-set users
            { user-id: user-id }
            {
                anonymous-hash: anonymous-hash,
                user-type: user-type,
                registration-block: block-height,
                is-active: true,
                reputation-score: u500, ;; Starting reputation
                total-sessions: u0,
                specialization: CATEGORY-GENERAL,
                stake-amount: u0
            }
        )
        
        ;; Create identity mapping
        (map-set user-identities
            { anonymous-hash: anonymous-hash }
            { user-id: user-id }
        )
        
        ;; If counselor, set up availability
        (if (or (is-eq user-type USER-TYPE-PEER-COUNSELOR) (is-eq user-type USER-TYPE-PROFESSIONAL))
            (map-set counselor-availability
                { counselor-id: user-id }
                {
                    is-available: false,
                    specializations: (list CATEGORY-GENERAL),
                    max-concurrent-sessions: u3,
                    current-sessions: u0,
                    next-available-block: block-height
                }
            )
            true
        )
        
        (var-set next-user-id (+ user-id u1))
        (ok user-id)
    )
)

;; Register as peer counselor with stake
(define-public (register-counselor (anonymous-hash (buff 32)) (specializations (list 10 uint)))
    (let (
        (user-id (unwrap! (get user-id (map-get? user-identities { anonymous-hash: anonymous-hash })) ERR-USER-NOT-FOUND))
        (user-data (unwrap! (map-get? users { user-id: user-id }) ERR-USER-NOT-FOUND))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (is-eq (get user-type user-data) USER-TYPE-PEER-COUNSELOR) ERR-INVALID-CREDENTIALS)
        
        ;; Stake required amount
        (try! (stx-transfer? COUNSELOR-STAKE-AMOUNT tx-sender (as-contract tx-sender)))
        
        ;; Update user with stake
        (map-set users
            { user-id: user-id }
            (merge user-data { stake-amount: COUNSELOR-STAKE-AMOUNT })
        )
        
        ;; Set counselor availability
        (map-set counselor-availability
            { counselor-id: user-id }
            {
                is-available: true,
                specializations: specializations,
                max-concurrent-sessions: u5,
                current-sessions: u0,
                next-available-block: block-height
            }
        )
        
        (ok user-id)
    )
)

;; Request mental health support
(define-public (request-support (anonymous-hash (buff 32)) (category uint) (urgency-level uint) (payment-amount uint))
    (let (
        (user-id (unwrap! (get user-id (map-get? user-identities { anonymous-hash: anonymous-hash })) ERR-USER-NOT-FOUND))
        (user-data (unwrap! (map-get? users { user-id: user-id }) ERR-USER-NOT-FOUND))
        (queue-pos (var-get queue-tail))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (is-eq (get user-type user-data) USER-TYPE-SEEKER) ERR-UNAUTHORIZED)
        (asserts! (>= payment-amount MIN-SESSION-PAYMENT) ERR-INSUFFICIENT-BALANCE)
        (asserts! (is-valid-category category) ERR-INVALID-STATUS)
        
        ;; Escrow payment
        (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
        
        ;; Add to support queue
        (map-set support-queue
            { queue-position: queue-pos }
            {
                seeker-id: user-id,
                category: category,
                urgency-level: urgency-level,
                request-block: block-height,
                payment-escrowed: payment-amount
            }
        )
        
        (var-set queue-tail (+ queue-pos u1))
        
        ;; If emergency, trigger immediate response
        (if (is-eq category CATEGORY-CRISIS)
            (begin
                (try! (activate-emergency-protocol user-id category payment-amount))
                true
            )
            true
        )
        
        (ok queue-pos)
    )
)

;; Match seeker with available counselor
(define-public (match-counselor (queue-position uint))
    (let (
        (request (unwrap! (map-get? support-queue { queue-position: queue-position }) ERR-SESSION-NOT-FOUND))
        (counselor-id (unwrap! (find-available-counselor (get category request)) ERR-COUNSELOR-NOT-FOUND))
        (session-id (var-get next-session-id))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        
        ;; Create session
        (map-set sessions
            { session-id: session-id }
            {
                seeker-id: (get seeker-id request),
                counselor-id: counselor-id,
                category: (get category request),
                urgency-level: (get urgency-level request),
                payment-amount: (get payment-escrowed request),
                session-status: SESSION-MATCHED,
                start-block: block-height,
                end-block: u0,
                rating: u0,
                is-emergency: (is-eq (get category request) CATEGORY-CRISIS)
            }
        )
        
        ;; Update counselor availability
        (let (
            (counselor-avail (unwrap! (map-get? counselor-availability { counselor-id: counselor-id }) ERR-COUNSELOR-NOT-FOUND))
        )
            (map-set counselor-availability
                { counselor-id: counselor-id }
                (merge counselor-avail {
                    current-sessions: (+ (get current-sessions counselor-avail) u1),
                    is-available: (< (+ (get current-sessions counselor-avail) u1) (get max-concurrent-sessions counselor-avail))
                })
            )
        )
        
        ;; Remove from queue
        (map-delete support-queue { queue-position: queue-position })
        
        (var-set next-session-id (+ session-id u1))
        (var-set total-sessions (+ (var-get total-sessions) u1))
        
        (ok session-id)
    )
)

;; Complete session and process payment
(define-public (complete-session (session-id uint) (rating uint))
    (let (
        (session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
        (payment (get payment-amount session))
        (platform-fee (/ (* payment PLATFORM-FEE-RATE) u1000))
        (counselor-payment (- payment platform-fee))
        (counselor (unwrap! (map-get? users { user-id: (get counselor-id session) }) ERR-COUNSELOR-NOT-FOUND))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (or (is-eq (get seeker-id session) (get-user-from-tx))
                     (is-eq (get counselor-id session) (get-user-from-tx))) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get session-status session) SESSION-ACTIVE) ERR-INVALID-STATUS)
        (asserts! (and (<= rating MAX-RATING) (>= rating u1)) ERR-INVALID-RATING)
        
        ;; Pay counselor
        (try! (as-contract (stx-transfer? counselor-payment tx-sender (get-principal-from-user (get counselor-id session)))))
        
        ;; Add to platform fund
        (var-set platform-fund (+ (var-get platform-fund) platform-fee))
        
        ;; Update session
        (map-set sessions
            { session-id: session-id }
            (merge session {
                session-status: SESSION-COMPLETED,
                end-block: block-height,
                rating: rating
            })
        )
        
        ;; Update counselor availability
        (let (
            (counselor-avail (unwrap! (map-get? counselor-availability { counselor-id: (get counselor-id session) }) ERR-COUNSELOR-NOT-FOUND))
        )
            (map-set counselor-availability
                { counselor-id: (get counselor-id session) }
                (merge counselor-avail {
                    current-sessions: (- (get current-sessions counselor-avail) u1),
                    is-available: true
                })
            )
        )
        
        ;; Update user reputation
        (try! (update-reputation (get counselor-id session) rating))
        
        (ok true)
    )
)

;; Activate emergency protocol
(define-public (activate-emergency-protocol (seeker-id uint) (category uint) (payment-amount uint))
    (let (
        (session-id (var-get next-session-id))
        (crisis-counselor (unwrap! (find-crisis-counselor) ERR-COUNSELOR-NOT-FOUND))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (is-eq category CATEGORY-CRISIS) ERR-INVALID-STATUS)
        
        ;; Create emergency session
        (map-set sessions
            { session-id: session-id }
            {
                seeker-id: seeker-id,
                counselor-id: crisis-counselor,
                category: category,
                urgency-level: u5, ;; Maximum urgency
                payment-amount: payment-amount,
                session-status: SESSION-EMERGENCY,
                start-block: block-height,
                end-block: u0,
                rating: u0,
                is-emergency: true
            }
        )
        
        ;; Create emergency response record
        (map-set emergency-responses
            { session-id: session-id }
            {
                trigger-block: block-height,
                response-counselor: crisis-counselor,
                professional-referral: none,
                resolution-status: u0,
                follow-up-required: true
            }
        )
        
        (var-set next-session-id (+ session-id u1))
        (ok session-id)
    )
)

;; Create professional referral
(define-public (create-professional-referral (session-id uint) (professional-id uint) (referral-reason uint) (urgency uint))
    (let (
        (session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
        (referral-id (var-get next-referral-id))
    )
        (asserts! (not (var-get platform-paused)) ERR-PLATFORM-PAUSED)
        (asserts! (is-eq (get counselor-id session) (get-user-from-tx)) ERR-UNAUTHORIZED)
        (asserts! (is-professional professional-id) ERR-INVALID-CREDENTIALS)
        
        ;; Create referral record
        (map-set professional-referrals
            { referral-id: referral-id }
            {
                from-session: session-id,
                professional-id: professional-id,
                referral-reason: referral-reason,
                urgency: urgency,
                status: u0 ;; Pending
            }
        )
        
        (var-set next-referral-id (+ referral-id u1))
        (ok referral-id)
    )
)

;; Read-only functions

;; Get user information by anonymous hash
(define-read-only (get-user-by-hash (anonymous-hash (buff 32)))
    (match (map-get? user-identities { anonymous-hash: anonymous-hash })
        identity (map-get? users { user-id: (get user-id identity) })
        none
    )
)

;; Get session details
(define-read-only (get-session (session-id uint))
    (map-get? sessions { session-id: session-id })
)

;; Get counselor availability
(define-read-only (get-counselor-availability (counselor-id uint))
    (map-get? counselor-availability { counselor-id: counselor-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-sessions: (var-get total-sessions),
        platform-fund: (var-get platform-fund),
        emergency-fund: (var-get emergency-fund),
        platform-paused: (var-get platform-paused),
        active-users: (- (var-get next-user-id) u1)
    }
)

;; Get support queue status
(define-read-only (get-queue-status)
    {
        queue-length: (- (var-get queue-tail) (var-get queue-head)),
        head-position: (var-get queue-head),
        tail-position: (var-get queue-tail)
    }
)

;; Private helper functions

;; Validate user type
(define-private (is-valid-user-type (user-type uint))
    (or (is-eq user-type USER-TYPE-SEEKER)
        (is-eq user-type USER-TYPE-PEER-COUNSELOR)
        (is-eq user-type USER-TYPE-PROFESSIONAL)
        (is-eq user-type USER-TYPE-ADMIN))
)

;; Validate support category
(define-private (is-valid-category (category uint))
    (or (is-eq category CATEGORY-ANXIETY)
        (is-eq category CATEGORY-DEPRESSION)
        (is-eq category CATEGORY-TRAUMA)
        (is-eq category CATEGORY-ADDICTION)
        (is-eq category CATEGORY-RELATIONSHIPS)
        (is-eq category CATEGORY-GENERAL)
        (is-eq category CATEGORY-CRISIS))
)

;; Find available counselor for category
(define-private (find-available-counselor (category uint))
    ;; Simplified matching - in practice would implement sophisticated algorithm
    (if (is-valid-category category)
        (some u1) ;; Return mock counselor ID
        none
    )
)

;; Find crisis counselor
(define-private (find-crisis-counselor)
    ;; Return specialized crisis counselor
    (some u1)
)

;; Get user ID from transaction sender
(define-private (get-user-from-tx)
    ;; Simplified - would implement proper identity resolution
    u1
)

;; Get principal from user ID
(define-private (get-principal-from-user (user-id uint))
    ;; Simplified - would implement proper principal resolution
    tx-sender
)

;; Check if user is professional
(define-private (is-professional (user-id uint))
    (match (map-get? users { user-id: user-id })
        user (is-eq (get user-type user) USER-TYPE-PROFESSIONAL)
        false
    )
)

;; Update counselor reputation
(define-private (update-reputation (counselor-id uint) (rating uint))
    (let (
        (counselor (unwrap! (map-get? users { user-id: counselor-id }) ERR-COUNSELOR-NOT-FOUND))
        (current-rep (get reputation-score counselor))
        (session-count (get total-sessions counselor))
        ;; Simple weighted average
        (new-rep (/ (+ (* current-rep session-count) (* rating u100)) (+ session-count u1)))
    )
        (map-set users
            { user-id: counselor-id }
            (merge counselor {
                reputation-score: new-rep,
                total-sessions: (+ session-count u1)
            })
        )
        (ok true)
    )
)

;; Admin function to pause platform
(define-public (set-platform-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set platform-paused paused)
        (ok paused)
    )
)
