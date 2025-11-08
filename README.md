# Coastal Storm Surge Index

## Overview

The Coastal Storm Surge Index is a parametric insurance system built on the Stacks blockchain using Clarity smart contracts. This system provides automated coastal flood coverage based on real-world storm surge data, wave measurements, and water level thresholds.

## System Description

This parametric insurance solution monitors coastal flood conditions through three integrated oracle systems:

1. **Tide-Surge Oracle** - Tracks observed minus predicted tide residuals and ADCIRC (Advanced Circulation) model nowcasts
2. **Wave Setup Oracle** - Monitors nearshore wave height, wave period measurements, and calculates wave run-up estimations
3. **Inundation Payouts** - Automatically triggers insurance payouts when total water levels exceed predefined site-specific thresholds

## How It Works

### Data Collection & Processing

The system collects real-time oceanographic data:
- **Tide Residuals**: Difference between observed and predicted tides
- **Wave Metrics**: Height, period, and direction of nearshore waves
- **Water Levels**: Combined effects of astronomical tide, storm surge, and wave setup

### Parametric Triggers

When total water level (tide + surge + wave setup) exceeds location-specific thresholds:
- Smart contracts automatically calculate payout amounts
- No claims adjusters or lengthy approval processes needed
- Instant verification through blockchain transparency

### Use Cases

- **Coastal Property Protection**: Homeowners and businesses in flood-prone areas
- **Infrastructure Coverage**: Ports, marinas, and waterfront facilities
- **Emergency Response Funding**: Municipalities and emergency services
- **Agricultural Protection**: Coastal farming operations vulnerable to saltwater intrusion

## Smart Contracts

### tide-surge-oracle.clar
Manages tide and surge data collection, validation, and reporting. Processes ADCIRC model outputs and observed tide gauge measurements.

### wave-setup-oracle.clar
Handles nearshore wave measurements, calculates wave run-up using empirical formulas, and estimates wave setup contributions to total water level.

### inundation-payouts.clar
Coordinates payout logic based on threshold exceedances, manages policy parameters, and executes automated claim settlements.

## Technical Stack

- **Blockchain**: Stacks (Bitcoin-secured smart contracts)
- **Language**: Clarity (decidable, non-Turing complete)
- **Development**: Clarinet framework
- **Testing**: Vitest with Clarinet SDK

## Project Structure

```
Coastal-Storm-Surge-Index/
├── contracts/
│   ├── tide-surge-oracle.clar
│   ├── wave-setup-oracle.clar
│   └── inundation-payouts.clar
├── tests/
│   ├── tide-surge-oracle.test.ts
│   ├── wave-setup-oracle.test.ts
│   └── inundation-payouts.test.ts
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
├── package.json
└── README.md
```

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity runtime and development tool
- [Node.js](https://nodejs.org/) (v16 or higher)
- [Git](https://git-scm.com/)

### Installation

```bash
# Clone the repository
git clone https://github.com/oejfbfwmpp79768779-cyber/Coastal-Storm-Surge-Index.git

# Navigate to project directory
cd Coastal-Storm-Surge-Index

# Install dependencies
npm install
```

### Development

```bash
# Check contract syntax
clarinet check

# Run tests
npm test

# Open Clarinet console for interactive testing
clarinet console
```

## Testing

The project includes comprehensive test suites for each contract:

```bash
# Run all tests
npm test

# Run specific test file
npm test tide-surge-oracle.test.ts
```

## Deployment

### Devnet (Local)

```bash
clarinet integrate
```

### Testnet

```bash
clarinet deployment generate --testnet
clarinet deployment apply --testnet
```

### Mainnet

```bash
clarinet deployment generate --mainnet
clarinet deployment apply --mainnet
```

## Security Considerations

- All oracle data inputs are validated and bounded
- Payout amounts are capped with configurable limits
- Multi-signature requirements for critical parameter updates
- Time-locked administrative functions
- Read-only functions for transparency

## Advantages of Parametric Insurance

1. **Speed**: Automatic payouts without claims processing
2. **Transparency**: Blockchain-verified trigger events
3. **Efficiency**: Reduced administrative overhead
4. **Trust**: Immutable smart contract logic
5. **Accessibility**: Lower costs enable broader coverage

## Data Sources

The system is designed to integrate with:
- NOAA tide gauge networks
- ADCIRC storm surge models
- Coastal wave buoy systems
- Nearshore wave measurement stations

## License

MIT License

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

## Contact

For questions or support, please open an issue in the GitHub repository.

## Acknowledgments

- Built on Stacks blockchain infrastructure
- Utilizes ADCIRC modeling framework concepts
- Inspired by parametric insurance innovations in climate risk management
