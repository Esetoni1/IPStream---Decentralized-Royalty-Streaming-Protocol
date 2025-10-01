import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

const accounts = simnet.getAccounts();
const deployer = accounts.get('deployer');
const user1 = accounts.get('wallet_1');
const user2 = accounts.get('wallet_2');
const user3 = accounts.get('wallet_3');

describe('IPStream - Decentralized Royalty Streaming Protocol', () => {
  
  describe('IP Content Registration', () => {
    it('should register new IP content', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'register-content',
        [
          Cl.uint(1),
          Cl.stringAscii('My First Song'),
          Cl.stringAscii('QmHash123456789')
        ],
        user1
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should not allow duplicate content registration', () => {
      simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(1), Cl.stringAscii('Song 1'), Cl.stringAscii('Hash1')],
        user1
      );
      
      const { result } = simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(1), Cl.stringAscii('Song 1 Duplicate'), Cl.stringAscii('Hash2')],
        user1
      );
      
      expect(result).toBeErr(Cl.uint(103)); // err-already-exists
    });

    it('should retrieve registered content', () => {
      simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(2), Cl.stringAscii('Test Song'), Cl.stringAscii('TestHash')],
        user1
      );
      
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-ip-content',
        [Cl.uint(2)],
        user1
      );
      
      expect(result).toBeSome();
    });
  });

  describe('Royalty Splits', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(10), Cl.stringAscii('Collaborative Track'), Cl.stringAscii('CollabHash')],
        user1
      );
    });

    it('should add royalty split for beneficiary', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'add-royalty-split',
        [
          Cl.uint(10),
          Cl.standardPrincipal(user2),
          Cl.uint(3000) // 30%
        ],
        user1
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should not allow non-owner to add splits', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'add-royalty-split',
        [
          Cl.uint(10),
          Cl.standardPrincipal(user3),
          Cl.uint(2000)
        ],
        user2
      );
      
      expect(result).toBeErr(Cl.uint(102)); // err-unauthorized
    });

    it('should reject invalid percentage over 100%', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'add-royalty-split',
        [
          Cl.uint(10),
          Cl.standardPrincipal(user2),
          Cl.uint(15000) // 150% - invalid
        ],
        user1
      );
      
      expect(result).toBeErr(Cl.uint(104)); // err-invalid-percentage
    });

    it('should retrieve royalty split information', () => {
      simnet.callPublicFn(
        'ipstream',
        'add-royalty-split',
        [Cl.uint(10), Cl.standardPrincipal(user2), Cl.uint(4000)],
        user1
      );
      
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-royalty-split',
        [Cl.uint(10), Cl.standardPrincipal(user2)],
        user1
      );
      
      expect(result).toBeSome();
    });
  });

  describe('Timestamp Management', () => {
    it('should update contract timestamp', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'update-timestamp',
        [Cl.uint(1000)],
        deployer
      );
      
      expect(result).toBeOk(Cl.uint(1000));
    });

    it('should not allow non-owner to update timestamp', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'update-timestamp',
        [Cl.uint(2000)],
        user1
      );
      
      expect(result).toBeErr(Cl.uint(100)); // err-owner-only
    });

    it('should get current timestamp', () => {
      simnet.callPublicFn(
        'ipstream',
        'update-timestamp',
        [Cl.uint(5000)],
        deployer
      );
      
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-contract-timestamp',
        [],
        user1
      );
      
      expect(result).toBeUint(5000);
    });
  });

  describe('Revenue Streams', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(20), Cl.stringAscii('Stream Song'), Cl.stringAscii('StreamHash')],
        user1
      );
      
      simnet.callPublicFn(
        'ipstream',
        'update-timestamp',
        [Cl.uint(10000)],
        deployer
      );
    });

    it('should create revenue stream with deposit', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'create-stream',
        [
          Cl.uint(20),
          Cl.uint(1000), // amount per period
          Cl.uint(86400), // duration (1 day in seconds)
          Cl.uint(10000) // deposit
        ],
        user2
      );
      
      expect(result).toBeOk(Cl.uint(1)); // stream-id
    });

    it('should not create stream with zero amount', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'create-stream',
        [
          Cl.uint(20),
          Cl.uint(0),
          Cl.uint(86400),
          Cl.uint(10000)
        ],
        user2
      );
      
      expect(result).toBeErr(Cl.uint(107)); // err-invalid-amount
    });

    it('should retrieve stream information', () => {
      simnet.callPublicFn(
        'ipstream',
        'create-stream',
        [Cl.uint(20), Cl.uint(500), Cl.uint(3600), Cl.uint(5000)],
        user2
      );
      
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-revenue-stream',
        [Cl.uint(1)],
        user1
      );
      
      expect(result).toBeSome();
    });
  });

  describe('Platform Management', () => {
    it('should get platform fee', () => {
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-platform-fee',
        [],
        user1
      );
      
      expect(result).toBeUint(250); // 2.5% default
    });

    it('should allow owner to update platform fee', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'set-platform-fee',
        [Cl.uint(500)], // 5%
        deployer
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should not allow setting fee over 10%', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'set-platform-fee',
        [Cl.uint(1500)], // 15%
        deployer
      );
      
      expect(result).toBeErr(Cl.uint(104)); // err-invalid-percentage
    });

    it('should get platform balance', () => {
      const { result } = simnet.callReadOnlyFn(
        'ipstream',
        'get-platform-balance',
        [],
        user1
      );
      
      expect(result).toBeUint(0);
    });
  });

  describe('Content Deactivation', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'ipstream',
        'register-content',
        [Cl.uint(30), Cl.stringAscii('Deactivate Test'), Cl.stringAscii('DeactHash')],
        user1
      );
    });

    it('should allow owner to deactivate content', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'deactivate-content',
        [Cl.uint(30)],
        user1
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should not allow non-owner to deactivate', () => {
      const { result } = simnet.callPublicFn(
        'ipstream',
        'deactivate-content',
        [Cl.uint(30)],
        user2
      );
      
      expect(result).toBeErr(Cl.uint(102)); // err-unauthorized
    });
  });
});