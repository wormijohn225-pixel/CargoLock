A decentralized logistics escrow system built on Stacks that enables secure payment releases upon delivery confirmation.

## Overview

CargoLock is a smart contract system designed to facilitate secure transactions between shippers, carriers, and receivers in logistics operations. The system holds payments in escrow and releases them automatically upon delivery confirmation, providing trust and transparency in the supply chain.

## Features

### Core Functionality
- **Escrow Management**: Create and manage escrow agreements for cargo shipments
- **Multi-Party Validation**: Support for shipper, carrier, and receiver roles
- **Delivery Confirmation**: Secure delivery verification system
- **Payment Release**: Automatic payment release upon successful delivery
- **Dispute Resolution**: Built-in dispute handling mechanisms
- **Status Tracking**: Real-time shipment status updates

### Security Features
- **Role-Based Access**: Different permissions for different parties
- **Time-Based Locks**: Configurable delivery timeouts
- **Emergency Controls**: Admin override capabilities for dispute resolution
- **Fund Protection**: Secure escrow holding with proper validation

## Smart Contract Architecture

### Core Contract: `cargo-lock.clar`
The main contract handles:
- Escrow creation and management
- Payment holding and release
- Delivery confirmation processing
- Dispute resolution mechanisms
- Multi-party role management

### Data Structures
- **Shipments**: Complete shipment information and status
- **Escrows**: Payment holding and release conditions
- **Participants**: Shipper, carrier, and receiver details
- **Deliveries**: Proof of delivery records

## Usage

### For Shippers
1. Create a new shipment with cargo details
2. Deposit payment into escrow
3. Assign carrier and receiver
4. Track shipment progress
5. Handle disputes if necessary

### For Carriers
1. Accept assigned shipments
2. Update delivery status
3. Provide delivery confirmation
4. Receive payment upon successful delivery

### For Receivers
1. Confirm delivery receipt
2. Validate cargo condition
3. Trigger payment release

## Contract Functions

### Public Functions
- `create-shipment`: Initialize new cargo shipment
- `deposit-escrow`: Add funds to shipment escrow
- `confirm-pickup`: Carrier confirms cargo pickup
- `update-status`: Update shipment status
- `confirm-delivery`: Confirm successful delivery
- `release-payment`: Release escrowed funds
- `initiate-dispute`: Start dispute resolution process
- `resolve-dispute`: Admin dispute resolution

### Read-Only Functions
- `get-shipment`: Retrieve shipment details
- `get-escrow-balance`: Check escrow amount
- `get-shipment-status`: Get current status
- `get-participant-role`: Check user's role in shipment

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Stacks wallet for testing
- Basic understanding of Clarity smart contracts

### Installation
1. Clone the repository
2. Navigate to project directory
3. Run `clarinet check` to verify contracts
4. Use `clarinet console` for testing

### Testing
```bash
clarinet test
```

### Deployment
```bash
clarinet deploy
```

## Contract Specifications

### Roles
- **Admin**: Contract deployment and dispute resolution
- **Shipper**: Creates shipments and deposits payments
- **Carrier**: Transports cargo and confirms delivery  
- **Receiver**: Confirms receipt and validates cargo

### Payment Flow
1. Shipper creates shipment and deposits payment
2. Carrier accepts and picks up cargo
3. Carrier delivers and confirms delivery
4. Receiver validates and confirms receipt
5. Payment automatically releases to carrier

### Status States
- `created`: Shipment initialized
- `funded`: Payment deposited in escrow
- `assigned`: Carrier assigned
- `picked-up`: Cargo collected by carrier
- `in-transit`: Cargo being transported
- `delivered`: Cargo delivered to receiver
- `confirmed`: Delivery confirmed by receiver
- `completed`: Payment released
- `disputed`: Under dispute resolution

## Error Codes

- `u100`: Unauthorized access
- `u101`: Invalid shipment ID
- `u102`: Insufficient funds
- `u103`: Invalid status transition
- `u104`: Delivery timeout exceeded
- `u105`: Already confirmed
- `u106`: Dispute in progress
- `u107`: Invalid participant role

## Security Considerations

- All state changes require proper authorization
- Funds are held securely in escrow until delivery
- Time-based protections prevent indefinite holds
- Multi-party confirmation reduces fraud risk
- Emergency admin controls for critical situations

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Submit a pull request

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Support

For support and questions:
- GitHub Issues: Report bugs and feature requests
- Documentation: Comprehensive guides and examples
- Community: Join our developer community

---

Built with ❤️ for the decentralized logistics ecosystem