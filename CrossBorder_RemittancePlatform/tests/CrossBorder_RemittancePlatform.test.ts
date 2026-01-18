import { describe, expect, it, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

const accounts = simnet.getAccounts();
const deployer = accounts.get('deployer')!;
const sender = accounts.get('wallet_1')!;
const beneficiary = accounts.get('wallet_2')!;
const liquidityProvider = accounts.get('wallet_3')!;

describe('Cross-Border Remittance Platform', () => {
  
  describe('User Registration', () => {
    it('should register user with KYC tier', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(1)], // tier-basic
        sender
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it('should prevent duplicate registration', () => {
      // First registration
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(1)],
        sender
      );

      // Second registration attempt
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(2)],
        sender
      );

      expect(result).toBeErr(Cl.uint(103)); // err-already-exists
    });

    it('should retrieve user profile after registration', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(2)], // tier-verified
        sender
      );

      const profile = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-user-profile',
        [Cl.principal(sender)],
        sender
      );

      expect(profile.result).toBeSome(
        Cl.tuple({
          'kyc-tier': Cl.uint(2),
          'daily-limit': Cl.uint(10000000),
          'monthly-limit': Cl.uint(300000000),
          'total-sent-today': Cl.uint(0),
          'total-sent-month': Cl.uint(0),
          'last-reset-day': Cl.uint(expect.any(Number)),
          'last-reset-month': Cl.uint(expect.any(Number)),
          'is-blocked': Cl.bool(false),
          'registration-time': Cl.uint(expect.any(Number))
        })
      );
    });
  });

  describe('Beneficiary Management', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(1)],
        sender
      );
    });

    it('should whitelist beneficiary', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-beneficiary',
        [
          Cl.principal(beneficiary),
          Cl.stringAscii('Mom in Lagos')
        ],
        sender
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it('should fail to add beneficiary without registration', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-beneficiary',
        [
          Cl.principal(beneficiary),
          Cl.stringAscii('Sister')
        ],
        liquidityProvider // Not registered
      );

      expect(result).toBeErr(Cl.uint(107)); // err-kyc-required
    });

    it('should retrieve beneficiary info', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-beneficiary',
        [
          Cl.principal(beneficiary),
          Cl.stringAscii('Family')
        ],
        sender
      );

      const info = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-beneficiary-info',
        [Cl.principal(sender), Cl.principal(beneficiary)],
        sender
      );

      expect(info.result).toBeSome(
        Cl.tuple({
          nickname: Cl.stringAscii('Family'),
          'added-at': Cl.uint(expect.any(Number)),
          'total-sent': Cl.uint(0),
          'is-active': Cl.bool(true)
        })
      );
    });
  });

  describe('Currency Corridor Management', () => {
    it('should create currency corridor', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('NGN'),
          Cl.uint(15000000), // 1 USD = 1,500 NGN (15000000/10000)
          Cl.uint(50) // 0.5% fee
        ],
        deployer
      );

      expect(result).toBeOk(Cl.uint(1));
    });

    it('should fail with invalid exchange rate', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('EUR'),
          Cl.uint(0), // Invalid rate
          Cl.uint(50)
        ],
        deployer
      );

      expect(result).toBeErr(Cl.uint(111)); // err-invalid-rate
    });

    it('should retrieve corridor by ID', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('STX'),
          Cl.stringAscii('BTC'),
          Cl.uint(50000), // Exchange rate
          Cl.uint(100) // 1% fee
        ],
        deployer
      );

      const corridor = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-corridor',
        [Cl.uint(1)],
        deployer
      );

      expect(corridor.result).toBeSome(
        Cl.tuple({
          'from-currency': Cl.stringAscii('STX'),
          'to-currency': Cl.stringAscii('BTC'),
          'exchange-rate': Cl.uint(50000),
          'fee-percentage': Cl.uint(100),
          'liquidity-pool': Cl.uint(0),
          'is-active': Cl.bool(true),
          'total-volume': Cl.uint(0),
          'created-at': Cl.uint(expect.any(Number)),
          operator: Cl.principal(deployer)
        })
      );
    });

    it('should retrieve corridor by currency pair', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('GBP'),
          Cl.uint(8000),
          Cl.uint(75)
        ],
        deployer
      );

      const corridor = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-corridor-by-pair',
        [Cl.stringAscii('USD'), Cl.stringAscii('GBP')],
        deployer
      );

      expect(corridor.result).toBeSome(expect.any(Object));
    });
  });

  describe('Liquidity Management', () => {
    beforeEach(() => {
      // Create corridor
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('NGN'),
          Cl.uint(15000000),
          Cl.uint(50)
        ],
        deployer
      );
    });

    it('should add liquidity to corridor', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-liquidity',
        [Cl.uint(1), Cl.uint(5000000)], // 5 STX
        liquidityProvider
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it('should track liquidity provider position', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-liquidity',
        [Cl.uint(1), Cl.uint(3000000)],
        liquidityProvider
      );

      const position = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-liquidity-position',
        [Cl.principal(liquidityProvider), Cl.uint(1)],
        liquidityProvider
      );

      expect(position.result).toBeSome(
        Cl.tuple({
          amount: Cl.uint(3000000),
          earnings: Cl.uint(0),
          'added-at': Cl.uint(expect.any(Number))
        })
      );
    });

    it('should fail to add liquidity with zero amount', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-liquidity',
        [Cl.uint(1), Cl.uint(0)],
        liquidityProvider
      );

      expect(result).toBeErr(Cl.uint(105)); // err-invalid-amount
    });
  });

  describe('Remittance Transfers', () => {
    beforeEach(() => {
      // Register sender
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(2)], // tier-verified
        sender
      );

      // Whitelist beneficiary
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-beneficiary',
        [Cl.principal(beneficiary), Cl.stringAscii('Family')],
        sender
      );

      // Create corridor
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('NGN'),
          Cl.uint(15000000),
          Cl.uint(50)
        ],
        deployer
      );

      // Add liquidity
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'add-liquidity',
        [Cl.uint(1), Cl.uint(50000000)], // 50 STX
        liquidityProvider
      );
    });

    it('should send remittance successfully', () => {
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [
          Cl.principal(beneficiary),
          Cl.uint(1000000), // 1 STX
          Cl.uint(1),
          Cl.stringAscii('REF123'),
          Cl.stringAscii('Family support')
        ],
        sender
      );

      expect(result).toBeOk(Cl.uint(1)); // First transfer ID
    });

    it('should fail without whitelisted beneficiary', () => {
      // Register another user without whitelisting
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'register-user',
        [Cl.uint(1)],
        liquidityProvider
      );

      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [
          Cl.principal(deployer), // Not whitelisted
          Cl.uint(1000000),
          Cl.uint(1),
          Cl.stringAscii('REF456'),
          Cl.stringAscii('Test')
        ],
        liquidityProvider
      );

      expect(result).toBeErr(Cl.uint(109)); // err-beneficiary-not-whitelisted
    });

    it('should retrieve transfer details', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [
          Cl.principal(beneficiary),
          Cl.uint(2000000),
          Cl.uint(1),
          Cl.stringAscii('REF789'),
          Cl.stringAscii('Birthday gift')
        ],
        sender
      );

      const transfer = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'get-transfer',
        [Cl.uint(1)],
        sender
      );

      expect(transfer.result).toBeSome(
        Cl.tuple({
          sender: Cl.principal(sender),
          beneficiary: Cl.principal(beneficiary),
          amount: Cl.uint(2000000),
          fee: Cl.uint(expect.any(Number)),
          'exchange-rate': Cl.uint(15000000),
          'expected-payout': Cl.uint(expect.any(Number)),
          'from-currency': Cl.stringAscii('USD'),
          'to-currency': Cl.stringAscii('NGN'),
          'corridor-id': Cl.uint(1),
          status: Cl.uint(1), // status-pending
          'created-at': Cl.uint(expect.any(Number)),
          'completed-at': Cl.uint(0),
          'reference-number': Cl.stringAscii('REF789'),
          purpose: Cl.stringAscii('Birthday gift')
        })
      );
    });
  });

  describe('Fee Calculations', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'create-corridor',
        [
          Cl.stringAscii('USD'),
          Cl.stringAscii('EUR'),
          Cl.uint(9000),
          Cl.uint(100) // 1% corridor fee
        ],
        deployer
      );
    });

    it('should calculate fees correctly', () => {
      const fees = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'calculate-fees',
        [Cl.uint(1000000), Cl.uint(1)],
        sender
      );

      expect(fees.result).toBeOk(
        Cl.tuple({
          'corridor-fee': Cl.uint(10000), // 1% of 1M
          'platform-fee': Cl.uint(1000), // 0.1% of 1M (default)
          'total-fee': Cl.uint(11000)
        })
      );
    });

    it('should estimate payout correctly', () => {
      const payout = simnet.callReadOnlyFn(
        'CrossBorder_RemittancePlatform',
        'estimate-payout',
        [Cl.uint(1000000), Cl.uint(1)],
        sender
      );

      // Should be: (1M - 11000 fees) * 0.9 exchange rate = 890,100
      expect(payout.result).toBeOk(Cl.uint(890100));
    });
  });

  describe('Transfer Completion and Cancellation', () => {
    beforeEach(() => {
      // Setup
      simnet.callPublicFn('CrossBorder_RemittancePlatform', 'register-user', [Cl.uint(2)], sender);
      simnet.callPublicFn('CrossBorder_RemittancePlatform', 'add-beneficiary', 
        [Cl.principal(beneficiary), Cl.stringAscii('Family')], sender);
      simnet.callPublicFn('CrossBorder_RemittancePlatform', 'create-corridor',
        [Cl.stringAscii('USD'), Cl.stringAscii('NGN'), Cl.uint(15000000), Cl.uint(50)], deployer);
      simnet.callPublicFn('CrossBorder_RemittancePlatform', 'add-liquidity',
        [Cl.uint(1), Cl.uint(50000000)], liquidityProvider);
    });

    it('should complete transfer by operator', () => {
      // Create transfer
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [Cl.principal(beneficiary), Cl.uint(1000000), Cl.uint(1), 
         Cl.stringAscii('REF001'), Cl.stringAscii('Payment')],
        sender
      );

      // Complete transfer
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'complete-transfer',
        [Cl.uint(1)],
        deployer // Operator
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it('should cancel pending transfer by sender', () => {
      // Create transfer
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [Cl.principal(beneficiary), Cl.uint(500000), Cl.uint(1),
         Cl.stringAscii('REF002'), Cl.stringAscii('Test')],
        sender
      );

      // Cancel transfer
      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'cancel-transfer',
        [Cl.uint(1)],
        sender
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it('should prevent unauthorized completion', () => {
      simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'send-remittance',
        [Cl.principal(beneficiary), Cl.uint(1000000), Cl.uint(1),
         Cl.stringAscii('REF003'), Cl.stringAscii('Payment')],
        sender
      );

      const { result } = simnet.callPublicFn(
        'CrossBorder_RemittancePlatform',
        'complete-transfer',
        [Cl.uint(1)],
        sender // Not the operator
      );

      expect(result).toBeErr(Cl.uint(102)); // err-unauthorized
    });
  });
});