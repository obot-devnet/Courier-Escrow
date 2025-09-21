# Real-time Delivery Payments Smart Contract

A comprehensive smart contract built on the Stacks blockchain for managing delivery orders with escrow functionality, real-time tracking, and automated payments.

## Overview

This smart contract enables a decentralized delivery platform where customers can create orders, drivers can accept and fulfill them, and payments are automatically processed upon successful delivery verification. The contract includes dispute resolution mechanisms and comprehensive tracking capabilities.

## Features

- **Escrow-based Payments**: Secure fund holding until delivery completion
- **Real-time Order Tracking**: Status updates throughout the delivery process
- **Automated Payment Processing**: Instant payments upon delivery verification
- **Driver Rating System**: Customer feedback and driver reputation management
- **Dispute Resolution**: Admin-mediated conflict resolution
- **Order Expiration Handling**: Automatic refunds for expired orders
- **Platform Fee Management**: Built-in fee collection system
- **Comprehensive Event Logging**: Complete audit trail for all order activities

## Order Status Flow

1. **CREATED** (1) - Order created by customer
2. **ACCEPTED** (2) - Driver accepts the order
3. **PICKED-UP** (3) - Driver picks up the package
4. **IN-TRANSIT** (4) - Package is being delivered
5. **DELIVERED** (5) - Package delivered to destination
6. **COMPLETED** (6) - Payment processed and order finalized
7. **CANCELLED** (7) - Order cancelled
8. **DISPUTED** (8) - Order under dispute resolution

## Contract Constants

- **Platform Fee**: 2% (200 basis points)
- **Delivery Timeout**: 24 hours (144 blocks)
- **Maximum Order ID**: 999,999,999
- **Rating Range**: 1-5 stars

## Core Functions

### Customer Functions

#### `create-order`
Creates a new delivery order with escrow payment.

**Parameters:**
- `amount` (uint): Total payment amount in microSTX
- `pickup-location` (string-ascii 200): Pickup address
- `delivery-location` (string-ascii 200): Delivery address  
- `completion-code` (string-ascii 10): Verification code for delivery

**Returns:** Order ID

```clarity
(create-order u1000000 "123 Main St" "456 Oak Ave" "ABC123")
```

#### `cancel-order`
Cancels an order before driver acceptance with full refund.

**Parameters:**
- `order-id` (uint): Order identifier

```clarity
(cancel-order u1)
```

#### `rate-driver`
Submits a rating for the driver after order completion.

**Parameters:**
- `order-id` (uint): Order identifier
- `rating` (uint): Rating from 1-5

```clarity
(rate-driver u1 u5)
```

### Driver Functions

#### `accept-order`
Driver accepts an available order.

**Parameters:**
- `order-id` (uint): Order identifier

```clarity
(accept-order u1)
```

#### `update-status`
Updates order status during delivery process.

**Parameters:**
- `order-id` (uint): Order identifier
- `new-status` (uint): New status code

```clarity
(update-status u1 u3) ;; Update to PICKED-UP
```

#### `complete-delivery`
Completes delivery with verification code and processes payment.

**Parameters:**
- `order-id` (uint): Order identifier
- `provided-code` (string-ascii 10): Customer's completion code

```clarity
(complete-delivery u1 "ABC123")
```

### Dispute Functions

#### `initiate-dispute`
Initiates a dispute for an order (available to customer or driver).

**Parameters:**
- `order-id` (uint): Order identifier
- `reason` (string-ascii 500): Dispute reason

```clarity
(initiate-dispute u1 "Package was damaged during delivery")
```

#### `resolve-dispute`
Admin function to resolve disputes.

**Parameters:**
- `order-id` (uint): Order identifier
- `refund-customer` (bool): Whether to refund customer or pay driver

```clarity
(resolve-dispute u1 true) ;; Refund customer
```

### Utility Functions

#### `handle-expired-order`
Processes expired orders with automatic customer refund.

**Parameters:**
- `order-id` (uint): Order identifier

```clarity
(handle-expired-order u1)
```

#### `withdraw-platform-fees`
Admin function to withdraw collected platform fees.

**Parameters:**
- `amount` (uint): Amount to withdraw in microSTX

```clarity
(withdraw-platform-fees u50000)
```

## Read-Only Functions

### `get-order`
Retrieves complete order information.

```clarity
(get-order u1)
```

### `get-escrow-balance`
Returns escrow balance for an order.

```clarity
(get-escrow-balance u1)
```

### `get-driver-rating`
Returns driver's rating statistics.

```clarity
(get-driver-rating 'SP1234567890ABCDEF)
```

**Returns:**
```clarity
{
  average: u4,      ;; Average rating
  count: u10,       ;; Number of ratings
  total-deliveries: u15  ;; Total completed deliveries
}
```

### `get-order-events`
Returns event count for an order.

```clarity
(get-order-events u1)
```

### `get-order-event-by-index`
Retrieves specific event by index.

```clarity
(get-order-event-by-index u1 u0)
```

### `get-platform-balance`
Returns current platform fee balance.

```clarity
(get-platform-balance)
```

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 401 | ERR-UNAUTHORIZED | Caller not authorized for action |
| 402 | ERR-INSUFFICIENT-FUNDS | Insufficient balance for operation |
| 404 | ERR-ORDER-NOT-FOUND | Order does not exist |
| 405 | ERR-INVALID-STATUS | Invalid status transition |
| 406 | ERR-DELIVERY-EXPIRED | Order has exceeded deadline |
| 407 | ERR-ALREADY-EXISTS | Resource already exists |
| 408 | ERR-INVALID-PARTICIPANT | Invalid customer or driver |
| 409 | ERR-PAYMENT-LOCKED | Payment is locked in escrow |
| 410 | ERR-DISPUTE-ACTIVE | Order is under dispute |
| 411 | ERR-INVALID-INPUT | Invalid input parameters |

## Fee Structure

- **Platform Fee**: 2% of total order amount
- **Driver Fee**: 98% of total order amount (after platform fee deduction)

For a 1 STX order:
- Platform receives: 0.02 STX
- Driver receives: 0.98 STX

## Security Features

- **Input Validation**: All inputs are validated before processing
- **Access Control**: Function-level permissions for different user types
- **Escrow Protection**: Funds are held securely until delivery verification
- **Expiration Handling**: Automatic refunds for abandoned orders
- **Event Logging**: Complete audit trail for transparency