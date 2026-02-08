;; CargoLock - Logistics Escrow Smart Contract
;; Secure payment release system for cargo delivery confirmation

;; Constants and Error Codes
(define-constant CONTRACT-ADMIN tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INVALID-SHIPMENT (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-TIMEOUT-EXCEEDED (err u104))
(define-constant ERR-ALREADY-CONFIRMED (err u105))
(define-constant ERR-DISPUTE-IN-PROGRESS (err u106))
(define-constant ERR-INVALID-ROLE (err u107))
(define-constant ERR-ALREADY-EXISTS (err u108))
(define-constant ERR-PAYMENT-FAILED (err u109))

;; Data Variables
(define-data-var shipment-id-nonce uint u0)
(define-data-var contract-active bool true)

;; Shipment status enumeration
(define-constant STATUS-CREATED u0)
(define-constant STATUS-FUNDED u1)
(define-constant STATUS-ASSIGNED u2)
(define-constant STATUS-PICKED-UP u3)
(define-constant STATUS-IN-TRANSIT u4)
(define-constant STATUS-DELIVERED u5)
(define-constant STATUS-CONFIRMED u6)
(define-constant STATUS-COMPLETED u7)
(define-constant STATUS-DISPUTED u8)

;; Role definitions
(define-constant ROLE-SHIPPER u1)
(define-constant ROLE-CARRIER u2)
(define-constant ROLE-RECEIVER u3)

;; Data Maps
(define-map shipments uint {
    shipper: principal,
    carrier: (optional principal),
    receiver: (optional principal),
    cargo-description: (string-ascii 256),
    pickup-location: (string-ascii 128),
    delivery-location: (string-ascii 128),
    escrow-amount: uint,
    status: uint,
    created-at: uint,
    pickup-deadline: uint,
    delivery-deadline: uint,
    delivered-at: (optional uint),
    confirmed-at: (optional uint),
    dispute-reason: (optional (string-ascii 256)),
    is-disputed: bool
})

(define-map escrow-balances uint uint)
(define-map shipment-participants uint {
    shipper: principal,
    carrier: (optional principal),
    receiver: (optional principal)
})

(define-map participant-roles { shipment-id: uint, participant: principal } uint)
(define-map delivery-confirmations uint {
    carrier-confirmed: bool,
    receiver-confirmed: bool,
    confirmed-at: (optional uint),
    delivery-proof: (optional (string-ascii 256))
})

(define-map dispute-records uint {
    initiated-by: principal,
    reason: (string-ascii 256),
    initiated-at: uint,
    resolved: bool,
    resolution: (optional (string-ascii 256)),
    resolved-at: (optional uint)
})

;; Private Functions

(define-private (get-next-shipment-id)
    (let ((current-id (var-get shipment-id-nonce)))
        (var-set shipment-id-nonce (+ current-id u1))
        current-id
    )
)

(define-private (is-valid-status-transition (current-status uint) (new-status uint))
    (or
        ;; Created -> Funded
        (and (is-eq current-status STATUS-CREATED) (is-eq new-status STATUS-FUNDED))
        ;; Funded -> Assigned
        (and (is-eq current-status STATUS-FUNDED) (is-eq new-status STATUS-ASSIGNED))
        ;; Assigned -> Picked Up
        (and (is-eq current-status STATUS-ASSIGNED) (is-eq new-status STATUS-PICKED-UP))
        ;; Picked Up -> In Transit
        (and (is-eq current-status STATUS-PICKED-UP) (is-eq new-status STATUS-IN-TRANSIT))
        ;; In Transit -> Delivered
        (and (is-eq current-status STATUS-IN-TRANSIT) (is-eq new-status STATUS-DELIVERED))
        ;; Delivered -> Confirmed
        (and (is-eq current-status STATUS-DELIVERED) (is-eq new-status STATUS-CONFIRMED))
        ;; Confirmed -> Completed
        (and (is-eq current-status STATUS-CONFIRMED) (is-eq new-status STATUS-COMPLETED))
        ;; Any status -> Disputed
        (is-eq new-status STATUS-DISPUTED)
    )
)

(define-private (is-authorized-for-shipment (shipment-id uint) (caller principal))
    (match (map-get? shipments shipment-id)
        shipment (or
            (is-eq caller (get shipper shipment))
            (is-eq caller CONTRACT-ADMIN)
            (match (get carrier shipment)
                carrier-addr (is-eq caller carrier-addr)
                false
            )
            (match (get receiver shipment)
                receiver-addr (is-eq caller receiver-addr)
                false
            )
        )
        false
    )
)

(define-private (transfer-escrow-to-carrier (shipment-id uint))
    (let (
        (shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
        (escrow-amount (default-to u0 (map-get? escrow-balances shipment-id)))
        (carrier (unwrap! (get carrier shipment) ERR-INVALID-ROLE))
    )
        (if (> escrow-amount u0)
            (begin
                (try! (as-contract (stx-transfer? escrow-amount tx-sender carrier)))
                (map-delete escrow-balances shipment-id)
                (ok true)
            )
            (ok false)
        )
    )
)

;; Public Functions

(define-public (create-shipment 
    (cargo-description (string-ascii 256))
    (pickup-location (string-ascii 128))
    (delivery-location (string-ascii 128))
    (pickup-deadline uint)
    (delivery-deadline uint))
    
    (let ((shipment-id (get-next-shipment-id))
          (current-height stacks-block-height))
        
        ;; Validate deadlines
        (asserts! (> pickup-deadline current-height) ERR-INVALID-STATUS)
        (asserts! (> delivery-deadline pickup-deadline) ERR-INVALID-STATUS)
        (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
        
        ;; Create shipment
        (map-set shipments shipment-id {
            shipper: tx-sender,
            carrier: none,
            receiver: none,
            cargo-description: cargo-description,
            pickup-location: pickup-location,
            delivery-location: delivery-location,
            escrow-amount: u0,
            status: STATUS-CREATED,
            created-at: current-height,
            pickup-deadline: pickup-deadline,
            delivery-deadline: delivery-deadline,
            delivered-at: none,
            confirmed-at: none,
            dispute-reason: none,
            is-disputed: false
        })
        
        ;; Set participant role
        (map-set participant-roles { shipment-id: shipment-id, participant: tx-sender } ROLE-SHIPPER)
        
        ;; Initialize delivery confirmation record
        (map-set delivery-confirmations shipment-id {
            carrier-confirmed: false,
            receiver-confirmed: false,
            confirmed-at: none,
            delivery-proof: none
        })
        
        (print { action: "shipment-created", shipment-id: shipment-id, shipper: tx-sender })
        (ok shipment-id)
    )
)

(define-public (deposit-escrow (shipment-id uint) (amount uint))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender (get shipper shipment)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-CREATED) ERR-INVALID-STATUS)
        (asserts! (> amount u0) ERR-INSUFFICIENT-FUNDS)
        
        ;; Transfer STX to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update escrow balance and shipment
        (map-set escrow-balances shipment-id amount)
        (map-set shipments shipment-id (merge shipment {
            escrow-amount: amount,
            status: STATUS-FUNDED
        }))
        
        (print { action: "escrow-deposited", shipment-id: shipment-id, amount: amount })
        (ok true)
    )
)

(define-public (assign-carrier (shipment-id uint) (carrier-address principal))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender (get shipper shipment)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-FUNDED) ERR-INVALID-STATUS)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        
        ;; Update shipment with carrier
        (map-set shipments shipment-id (merge shipment {
            carrier: (some carrier-address),
            status: STATUS-ASSIGNED
        }))
        
        ;; Set carrier role
        (map-set participant-roles { shipment-id: shipment-id, participant: carrier-address } ROLE-CARRIER)
        
        (print { action: "carrier-assigned", shipment-id: shipment-id, carrier: carrier-address })
        (ok true)
    )
)

(define-public (assign-receiver (shipment-id uint) (receiver-address principal))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender (get shipper shipment)) ERR-UNAUTHORIZED)
        (asserts! (>= (get status shipment) STATUS-FUNDED) ERR-INVALID-STATUS)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        
        ;; Update shipment with receiver
        (map-set shipments shipment-id (merge shipment {
            receiver: (some receiver-address)
        }))
        
        ;; Set receiver role
        (map-set participant-roles { shipment-id: shipment-id, participant: receiver-address } ROLE-RECEIVER)
        
        (print { action: "receiver-assigned", shipment-id: shipment-id, receiver: receiver-address })
        (ok true)
    )
)

(define-public (confirm-pickup (shipment-id uint))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (carrier (unwrap! (get carrier shipment) ERR-INVALID-ROLE)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender carrier) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-ASSIGNED) ERR-INVALID-STATUS)
        (asserts! (<= stacks-block-height (get pickup-deadline shipment)) ERR-TIMEOUT-EXCEEDED)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        
        ;; Update status to picked up
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-PICKED-UP
        }))
        
        (print { action: "pickup-confirmed", shipment-id: shipment-id, carrier: tx-sender })
        (ok true)
    )
)

(define-public (update-status-in-transit (shipment-id uint))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (carrier (unwrap! (get carrier shipment) ERR-INVALID-ROLE)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender carrier) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-PICKED-UP) ERR-INVALID-STATUS)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        
        ;; Update status to in transit
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-IN-TRANSIT
        }))
        
        (print { action: "status-updated", shipment-id: shipment-id, status: "in-transit" })
        (ok true)
    )
)

(define-public (confirm-delivery (shipment-id uint) (delivery-proof (optional (string-ascii 256))))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (carrier (unwrap! (get carrier shipment) ERR-INVALID-ROLE))
          (confirmation (unwrap! (map-get? delivery-confirmations shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender carrier) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-IN-TRANSIT) ERR-INVALID-STATUS)
        (asserts! (<= stacks-block-height (get delivery-deadline shipment)) ERR-TIMEOUT-EXCEEDED)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        
        ;; Update delivery confirmation
        (map-set delivery-confirmations shipment-id (merge confirmation {
            carrier-confirmed: true,
            delivery-proof: delivery-proof
        }))
        
        ;; Update shipment status
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-DELIVERED,
            delivered-at: (some stacks-block-height)
        }))
        
        (print { action: "delivery-confirmed", shipment-id: shipment-id, carrier: tx-sender })
        (ok true)
    )
)

(define-public (confirm-receipt (shipment-id uint))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (receiver (unwrap! (get receiver shipment) ERR-INVALID-ROLE))
          (confirmation (unwrap! (map-get? delivery-confirmations shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization and status
        (asserts! (is-eq tx-sender receiver) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status shipment) STATUS-DELIVERED) ERR-INVALID-STATUS)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        (asserts! (get carrier-confirmed confirmation) ERR-INVALID-STATUS)
        
        ;; Update delivery confirmation
        (map-set delivery-confirmations shipment-id (merge confirmation {
            receiver-confirmed: true,
            confirmed-at: (some stacks-block-height)
        }))
        
        ;; Update shipment status
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-CONFIRMED,
            confirmed-at: (some stacks-block-height)
        }))
        
        (print { action: "receipt-confirmed", shipment-id: shipment-id, receiver: tx-sender })
        (ok true)
    )
)

(define-public (release-payment (shipment-id uint))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (confirmation (unwrap! (map-get? delivery-confirmations shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate status and confirmations
        (asserts! (is-eq (get status shipment) STATUS-CONFIRMED) ERR-INVALID-STATUS)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        (asserts! (get carrier-confirmed confirmation) ERR-INVALID-STATUS)
        (asserts! (get receiver-confirmed confirmation) ERR-INVALID-STATUS)
        (asserts! (is-authorized-for-shipment shipment-id tx-sender) ERR-UNAUTHORIZED)
        
        ;; Transfer escrow to carrier
        (try! (transfer-escrow-to-carrier shipment-id))
        
        ;; Update shipment status
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-COMPLETED
        }))
        
        (print { action: "payment-released", shipment-id: shipment-id, carrier: (get carrier shipment) })
        (ok true)
    )
)

(define-public (initiate-dispute (shipment-id uint) (reason (string-ascii 256)))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Validate authorization
        (asserts! (is-authorized-for-shipment shipment-id tx-sender) ERR-UNAUTHORIZED)
        (asserts! (not (get is-disputed shipment)) ERR-DISPUTE-IN-PROGRESS)
        (asserts! (< (get status shipment) STATUS-COMPLETED) ERR-INVALID-STATUS)
        
        ;; Create dispute record
        (map-set dispute-records shipment-id {
            initiated-by: tx-sender,
            reason: reason,
            initiated-at: stacks-block-height,
            resolved: false,
            resolution: none,
            resolved-at: none
        })
        
        ;; Update shipment to disputed status
        (map-set shipments shipment-id (merge shipment {
            status: STATUS-DISPUTED,
            is-disputed: true,
            dispute-reason: (some reason)
        }))
        
        (print { action: "dispute-initiated", shipment-id: shipment-id, initiator: tx-sender })
        (ok true)
    )
)

(define-public (resolve-dispute (shipment-id uint) (resolution (string-ascii 256)) (release-to-carrier bool))
    (let ((shipment (unwrap! (map-get? shipments shipment-id) ERR-INVALID-SHIPMENT))
          (dispute (unwrap! (map-get? dispute-records shipment-id) ERR-INVALID-SHIPMENT)))
        
        ;; Only admin can resolve disputes
        (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-UNAUTHORIZED)
        (asserts! (get is-disputed shipment) ERR-INVALID-STATUS)
        (asserts! (not (get resolved dispute)) ERR-ALREADY-CONFIRMED)
        
        ;; Update dispute record
        (map-set dispute-records shipment-id (merge dispute {
            resolved: true,
            resolution: (some resolution),
            resolved-at: (some stacks-block-height)
        }))
        
        ;; Handle payment based on resolution
        (if release-to-carrier
            (begin
                (try! (transfer-escrow-to-carrier shipment-id))
                (map-set shipments shipment-id (merge shipment {
                    status: STATUS-COMPLETED,
                    is-disputed: false
                }))
            )
            (let ((escrow-amount (default-to u0 (map-get? escrow-balances shipment-id))))
                (if (> escrow-amount u0)
                    (begin
                        (try! (as-contract (stx-transfer? escrow-amount tx-sender (get shipper shipment))))
                        (map-delete escrow-balances shipment-id)
                        (map-set shipments shipment-id (merge shipment {
                            status: STATUS-CREATED,
                            is-disputed: false
                        }))
                    )
                    (map-set shipments shipment-id (merge shipment {
                        status: STATUS-CREATED,
                        is-disputed: false
                    }))
                )
            )
        )
        
        (print { action: "dispute-resolved", shipment-id: shipment-id, release-to-carrier: release-to-carrier })
        (ok true)
    )
)

;; Emergency function to pause contract
(define-public (toggle-contract-active)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-ADMIN) ERR-UNAUTHORIZED)
        (var-set contract-active (not (var-get contract-active)))
        (ok (var-get contract-active))
    )
)

;; Read-only Functions

(define-read-only (get-shipment (shipment-id uint))
    (map-get? shipments shipment-id)
)

(define-read-only (get-escrow-balance (shipment-id uint))
    (default-to u0 (map-get? escrow-balances shipment-id))
)

(define-read-only (get-shipment-status (shipment-id uint))
    (match (map-get? shipments shipment-id)
        shipment (ok (get status shipment))
        ERR-INVALID-SHIPMENT
    )
)

(define-read-only (get-participant-role (shipment-id uint) (participant principal))
    (default-to u0 (map-get? participant-roles { shipment-id: shipment-id, participant: participant }))
)

(define-read-only (get-delivery-confirmation (shipment-id uint))
    (map-get? delivery-confirmations shipment-id)
)

(define-read-only (get-dispute-details (shipment-id uint))
    (map-get? dispute-records shipment-id)
)

(define-read-only (is-contract-active)
    (var-get contract-active)
)

(define-read-only (get-current-shipment-id)
    (var-get shipment-id-nonce)
)
