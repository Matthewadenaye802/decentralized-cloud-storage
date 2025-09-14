# Decentralized Cloud Storage Network

A community-owned, decentralized data storage network built on the Stacks blockchain using Clarity smart contracts.

## Overview

This project implements a decentralized cloud storage system where users can store files across a distributed network of storage providers. The system ensures data availability, incentivizes storage providers, and provides a transparent, community-governed storage network.

## Architecture

### Core Components

1. **Storage Network Contract** - Manages storage provider registration, capacity allocation, and payment distribution
2. **File Registry Contract** - Handles file metadata, storage tracking, and access control

### Key Features

- **Storage Provider Registration**: Anyone can become a storage provider by staking STX tokens
- **File Storage Management**: Secure file metadata tracking with redundancy guarantees
- **Payment System**: Automated payments to storage providers based on stored data
- **Capacity Monitoring**: Real-time tracking of storage usage and availability
- **Access Control**: Fine-grained permissions for file access and management

## Smart Contract Functions

### Storage Network Contract
- `register-provider`: Register as a storage provider with capacity and stake
- `deregister-provider`: Remove provider registration and claim stake
- `update-capacity`: Modify available storage capacity
- `distribute-payments`: Distribute payments to active providers
- `slash-provider`: Penalize misbehaving providers

### File Registry Contract
- `store-file`: Register new file storage with metadata
- `retrieve-file`: Get file metadata and storage locations
- `delete-file`: Remove file from network
- `update-access`: Modify file access permissions
- `verify-storage`: Verify file storage across providers

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- [Node.js](https://nodejs.org/) for running tests
- Stacks wallet for interacting with contracts

### Installation

1. Clone the repository
```bash
git clone <repository-url>
cd decentralized-cloud-storage
```

2. Install dependencies
```bash
npm install
```

3. Run tests
```bash
clarinet test
```

### Development

1. Check contract syntax
```bash
clarinet check
```

2. Run console for interactive testing
```bash
clarinet console
```

## Usage

### For Storage Providers

1. Register as a provider with minimum stake requirement
2. Advertise storage capacity and pricing
3. Receive automated payments for stored data
4. Maintain uptime to avoid slashing penalties

### For Users

1. Upload file metadata to the registry
2. Select storage providers based on capacity and price
3. Manage file access permissions
4. Monitor storage status and health

## Economic Model

- **Staking**: Providers must stake STX tokens to participate
- **Payment Distribution**: Providers earn STX based on data stored
- **Slashing**: Misbehaving providers lose staked tokens
- **Fee Structure**: Small fees support network operations

## Security Considerations

- Multi-provider redundancy ensures data availability
- Cryptographic hashes verify data integrity
- Staking mechanisms incentivize honest behavior
- Regular provider verification prevents network abuse

## Contributing

1. Fork the repository
2. Create a feature branch
3. Write tests for new functionality
4. Ensure all tests pass with `clarinet test`
5. Submit a pull request

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Roadmap

- [ ] Basic storage provider registration
- [ ] File metadata management
- [ ] Payment distribution system
- [ ] Provider slashing mechanism
- [ ] Advanced access control
- [ ] Cross-contract integration
- [ ] Web interface development
- [ ] Mobile app support

## Support

For questions and support, please open an issue on GitHub or join our community discussions.

---

*Built with ❤️ on Stacks blockchain*
