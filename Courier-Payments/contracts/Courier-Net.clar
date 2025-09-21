;; Real-time Delivery Payments Smart Contract
;; This contract manages delivery orders with escrow, tracking, and automated payments

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-ORDER-NOT-FOUND (err u404))
(define-constant ERR-INVALID-STATUS (err u405))
(define-constant ERR-DELIVERY-EXPIRED (err u406))
(define-constant ERR-ALREADY-EXISTS (err u407))
(define-constant ERR-INVALID-PARTICIPANT (err u408))
(define-constant ERR-PAYMENT-LOCKED (err u409))
(define-constant ERR-DISPUTE-ACTIVE (err u410))
(define-constant ERR-INVALID-INPUT (err u411))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Order status constants
(define-constant STATUS-CREATED u1)
(define-constant STATUS-ACCEPTED u2)
(define-constant STATUS-PICKED-UP u3)
(define-constant STATUS-IN-TRANSIT u4)
(define-constant STATUS-DELIVERED u5)
(define-constant STATUS-COMPLETED u6)
(define-constant STATUS-CANCELLED u7)
(define-constant STATUS-DISPUTED u8)

;; Platform fee (2% = 200 basis points)
(define-constant PLATFORM-FEE-BPS u200)
(define-constant BASIS-POINTS u10000)

;; Delivery timeout (24 hours in blocks, assuming 10 min per block)
(define-constant DELIVERY-TIMEOUT-BLOCKS u144)

;; Input validation constants
(define-constant MAX-ORDER-ID u999999999)
(define-constant MIN-RATING u1)
(define-constant MAX-RATING u5)

;; Data structures
(define-map orders
  { order-id: uint }
  {
    customer: principal,
    driver: (optional principal),
    amount: uint,
    platform-fee: uint,
    driver-fee: uint,
    pickup-location: (string-ascii 200),
    delivery-location: (string-ascii 200),
    status: uint,
    created-at: uint,
    deadline: uint,
    completion-code: (optional (string-ascii 10)),
    dispute-reason: (optional (string-ascii 500))
  }
)

(define-map escrow-balances
  { order-id: uint }
  { amount: uint }
)

(define-map driver-ratings
  { driver: principal }
  { total-rating: uint, rating-count: uint, total-deliveries: uint }
)

(define-map customer-orders
  { customer: principal, order-index: uint }
  { order-id: uint }
)

(define-map driver-orders
  { driver: principal, order-index: uint }
  { order-id: uint }
)

;; Tracking data variables
(define-data-var next-order-id uint u1)
(define-data-var platform-balance uint u0)

;; Events
(define-map order-events
  { order-id: uint, event-index: uint }
  { event-type: (string-ascii 50), timestamp: uint, data: (string-ascii 500) }
)

(define-map order-event-count
  { order-id: uint }
  { count: uint }
)

;; Input validation functions
(define-private (is-valid-order-id (order-id uint))
  (and (> order-id u0) (<= order-id MAX-ORDER-ID))
)

(define-private (is-valid-rating (rating uint))
  (and (>= rating MIN-RATING) (<= rating MAX-RATING))
)

(define-private (is-non-empty-string (str (string-ascii 200)))
  (> (len str) u0)
)

(define-private (is-non-empty-string-10 (str (string-ascii 10)))
  (> (len str) u0)
)

(define-private (is-non-empty-string-500 (str (string-ascii 500)))
  (> (len str) u0)
)

;; Helper functions
(define-private (is-valid-status (status uint))
  (and (>= status STATUS-CREATED) (<= status STATUS-DISPUTED))
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) BASIS-POINTS)
)

(define-private (add-order-event (order-id uint) (event-type (string-ascii 50)) (data (string-ascii 500)))
  (let (
    (current-count (default-to u0 (get count (map-get? order-event-count { order-id: order-id }))))
    (new-count (+ current-count u1))
  )
    (map-set order-events 
      { order-id: order-id, event-index: current-count }
      { event-type: event-type, timestamp: stacks-block-height, data: data }
    )
    (map-set order-event-count { order-id: order-id } { count: new-count })
    true
  )
)

(define-private (is-order-expired (order-id uint))
  (match (map-get? orders { order-id: order-id })
    order (> stacks-block-height (get deadline order))
    true
  )
)

(define-private (get-customer-order-count (customer principal))
  u0 ;; Simplified - would need proper implementation with counter maps
)

;; Read-only functions
(define-read-only (get-order (order-id uint))
  (begin
    (asserts! (is-valid-order-id order-id) none)
    (map-get? orders { order-id: order-id })
  )
)

(define-read-only (get-escrow-balance (order-id uint))
  (begin
    (asserts! (is-valid-order-id order-id) none)
    (map-get? escrow-balances { order-id: order-id })
  )
)

(define-read-only (get-driver-rating (driver principal))
  (match (map-get? driver-ratings { driver: driver })
    rating {
      average: (if (> (get rating-count rating) u0)
                 (/ (get total-rating rating) (get rating-count rating))
                 u0),
      count: (get rating-count rating),
      total-deliveries: (get total-deliveries rating)
    }
    { average: u0, count: u0, total-deliveries: u0 }
  )
)

(define-read-only (get-order-events (order-id uint))
  (begin
    (asserts! (is-valid-order-id order-id) u0)
    (let (
      (event-count (default-to u0 (get count (map-get? order-event-count { order-id: order-id }))))
    )
      ;; Return event count for now - full implementation would return list of events
      event-count
    )
  )
)

(define-read-only (get-order-event-by-index (order-id uint) (index uint))
  (begin
    (asserts! (is-valid-order-id order-id) none)
    (map-get? order-events { order-id: order-id, event-index: index })
  )
)

(define-read-only (get-platform-balance)
  (var-get platform-balance)
)

;; Public functions

;; Create a new delivery order
(define-public (create-order 
  (amount uint)
  (pickup-location (string-ascii 200))
  (delivery-location (string-ascii 200))
  (completion-code (string-ascii 10))
)
  (let (
    (order-id (var-get next-order-id))
    (platform-fee (calculate-platform-fee amount))
    (driver-fee (- amount platform-fee))
  )
    ;; Validate all inputs first
    (asserts! (> amount u0) ERR-INSUFFICIENT-FUNDS)
    (asserts! (>= (stx-get-balance tx-sender) amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (is-non-empty-string pickup-location) ERR-INVALID-INPUT)
    (asserts! (is-non-empty-string delivery-location) ERR-INVALID-INPUT)
    (asserts! (is-non-empty-string-10 completion-code) ERR-INVALID-INPUT)
    
    ;; Transfer STX to escrow
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Create order - inputs are now validated and safe to use
    (map-set orders 
      { order-id: order-id }
      {
        customer: tx-sender,
        driver: none,
        amount: amount,
        platform-fee: platform-fee,
        driver-fee: driver-fee,
        pickup-location: pickup-location,
        delivery-location: delivery-location,
        status: STATUS-CREATED,
        created-at: stacks-block-height,
        deadline: (+ stacks-block-height DELIVERY-TIMEOUT-BLOCKS),
        completion-code: (some completion-code),
        dispute-reason: none
      }
    )
    
    ;; Set escrow balance
    (map-set escrow-balances { order-id: order-id } { amount: amount })
    
    ;; Update next order ID
    (var-set next-order-id (+ order-id u1))
    
    ;; Add creation event
    (add-order-event order-id "ORDER_CREATED" "Order created successfully")
    
    (ok order-id)
  )
)

;; Driver accepts an order
(define-public (accept-order (order-id uint))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
  )
    ;; Validate input first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-eq (get status order) STATUS-CREATED) ERR-INVALID-STATUS)
    (asserts! (not (is-order-expired order-id)) ERR-DELIVERY-EXPIRED)
    (asserts! (is-none (get driver order)) ERR-ALREADY-EXISTS)
    
    ;; Update order with driver - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { 
        driver: (some tx-sender), 
        status: STATUS-ACCEPTED 
      })
    )
    
    ;; Add event
    (add-order-event order-id "ORDER_ACCEPTED" "Driver assigned to order")
    
    (ok true)
  )
)

;; Update order status (for tracking)
(define-public (update-status (order-id uint) (new-status uint))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (driver (unwrap! (get driver order) ERR-INVALID-PARTICIPANT))
  )
    ;; Validate inputs first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-eq tx-sender driver) ERR-UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    (asserts! (not (is-order-expired order-id)) ERR-DELIVERY-EXPIRED)
    (asserts! (< (get status order) new-status) ERR-INVALID-STATUS)
    
    ;; Update status - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { status: new-status })
    )
    
    ;; Add status update event
    (add-order-event order-id "STATUS_UPDATE" "Status updated by driver")
    
    (ok true)
  )
)

;; Complete delivery with verification code
(define-public (complete-delivery (order-id uint) (provided-code (string-ascii 10)))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (driver (unwrap! (get driver order) ERR-INVALID-PARTICIPANT))
    (expected-code (unwrap! (get completion-code order) ERR-INVALID-STATUS))
    (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
  )
    ;; Validate inputs first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-non-empty-string-10 provided-code) ERR-INVALID-INPUT)
    (asserts! (is-eq tx-sender driver) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status order) STATUS-DELIVERED) ERR-INVALID-STATUS)
    (asserts! (is-eq provided-code expected-code) ERR-UNAUTHORIZED)
    (asserts! (not (is-order-expired order-id)) ERR-DELIVERY-EXPIRED)
    
    ;; Process payments
    (try! (as-contract (stx-transfer? (get driver-fee order) tx-sender driver)))
    (var-set platform-balance (+ (var-get platform-balance) (get platform-fee order)))
    
    ;; Update order status - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { status: STATUS-COMPLETED })
    )
    
    ;; Clear escrow
    (map-delete escrow-balances { order-id: order-id })
    
    ;; Update driver stats
    (match (map-get? driver-ratings { driver: driver })
      existing-rating (map-set driver-ratings 
        { driver: driver }
        (merge existing-rating { 
          total-deliveries: (+ (get total-deliveries existing-rating) u1) 
        }))
      (map-set driver-ratings 
        { driver: driver }
        { total-rating: u0, rating-count: u0, total-deliveries: u1 })
    )
    
    ;; Add completion event
    (add-order-event order-id "DELIVERY_COMPLETED" "Payment processed")
    
    (ok true)
  )
)

;; Rate driver (customer only)
(define-public (rate-driver (order-id uint) (rating uint))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (driver (unwrap! (get driver order) ERR-INVALID-PARTICIPANT))
  )
    ;; Validate inputs first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-valid-rating rating) ERR-INVALID-INPUT)
    (asserts! (is-eq tx-sender (get customer order)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status order) STATUS-COMPLETED) ERR-INVALID-STATUS)
    
    ;; Update driver rating - inputs are now validated
    (match (map-get? driver-ratings { driver: driver })
      existing-rating (map-set driver-ratings 
        { driver: driver }
        {
          total-rating: (+ (get total-rating existing-rating) rating),
          rating-count: (+ (get rating-count existing-rating) u1),
          total-deliveries: (get total-deliveries existing-rating)
        })
      (map-set driver-ratings 
        { driver: driver }
        { total-rating: rating, rating-count: u1, total-deliveries: u0 })
    )
    
    ;; Add rating event
    (add-order-event order-id "DRIVER_RATED" "Driver rating submitted")
    
    (ok true)
  )
)

;; Cancel order (customer only, before driver accepts)
(define-public (cancel-order (order-id uint))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
  )
    ;; Validate input first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-eq tx-sender (get customer order)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status order) STATUS-CREATED) ERR-INVALID-STATUS)
    
    ;; Refund customer
    (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get customer order))))
    
    ;; Update order status - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { status: STATUS-CANCELLED })
    )
    
    ;; Clear escrow
    (map-delete escrow-balances { order-id: order-id })
    
    ;; Add cancellation event
    (add-order-event order-id "ORDER_CANCELLED" "Customer cancellation")
    
    (ok true)
  )
)

;; Initiate dispute
(define-public (initiate-dispute (order-id uint) (reason (string-ascii 500)))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
  )
    ;; Validate inputs first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-non-empty-string-500 reason) ERR-INVALID-INPUT)
    (asserts! (or (is-eq tx-sender (get customer order))
                  (is-eq tx-sender (unwrap! (get driver order) ERR-INVALID-PARTICIPANT))) 
              ERR-UNAUTHORIZED)
    (asserts! (>= (get status order) STATUS-ACCEPTED) ERR-INVALID-STATUS)
    (asserts! (< (get status order) STATUS-COMPLETED) ERR-INVALID-STATUS)
    
    ;; Update order with dispute - inputs are now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { 
        status: STATUS-DISPUTED,
        dispute-reason: (some reason)
      })
    )
    
    ;; Add dispute event
    (add-order-event order-id "DISPUTE_INITIATED" reason)
    
    (ok true)
  )
)

;; Resolve dispute (admin only)
(define-public (resolve-dispute (order-id uint) (refund-customer bool))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (driver (unwrap! (get driver order) ERR-INVALID-PARTICIPANT))
  )
    ;; Validate input first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status order) STATUS-DISPUTED) ERR-INVALID-STATUS)
    
    (if refund-customer
      ;; Refund customer
      (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get customer order))))
      ;; Pay driver
      (try! (as-contract (stx-transfer? (get driver-fee order) tx-sender driver)))
    )
    
    ;; Platform keeps fee regardless
    (var-set platform-balance (+ (var-get platform-balance) (get platform-fee order)))
    
    ;; Update order status - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { status: STATUS-COMPLETED })
    )
    
    ;; Clear escrow
    (map-delete escrow-balances { order-id: order-id })
    
    ;; Add resolution event
    (add-order-event order-id "DISPUTE_RESOLVED" 
      (if refund-customer "Customer refunded" "Driver paid"))
    
    (ok true)
  )
)

;; Emergency function to handle expired orders
(define-public (handle-expired-order (order-id uint))
  (let (
    (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
  )
    ;; Validate input first
    (asserts! (is-valid-order-id order-id) ERR-INVALID-INPUT)
    (asserts! (is-order-expired order-id) ERR-INVALID-STATUS)
    (asserts! (< (get status order) STATUS-COMPLETED) ERR-INVALID-STATUS)
    
    ;; Refund customer for expired orders
    (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get customer order))))
    
    ;; Update order status - order-id is now validated
    (map-set orders 
      { order-id: order-id }
      (merge order { status: STATUS-CANCELLED })
    )
    
    ;; Clear escrow
    (map-delete escrow-balances { order-id: order-id })
    
    ;; Add expiration event
    (add-order-event order-id "ORDER_EXPIRED" "Automatic refund processed")
    
    (ok true)
  )
)

;; Admin function to withdraw platform fees
(define-public (withdraw-platform-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= amount (var-get platform-balance)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (> amount u0) ERR-INVALID-INPUT)
    
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (var-set platform-balance (- (var-get platform-balance) amount))
    
    (ok true)
  )
)