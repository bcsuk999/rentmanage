'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const storageService = require('../src/services/storageService');

const docs = (path) => ({ path, bucket: 'member-docs' });

test('hasAadhaarDocs requires both front and back images', () => {
  assert.equal(storageService.hasAadhaarDocs({}), false);
  assert.equal(storageService.hasAadhaarDocs({ aadhaarFront: docs('front.webp') }), false);
  assert.equal(
    storageService.hasAadhaarDocs({ aadhaarFront: docs('front.webp'), aadhaarBack: docs('back.webp') }),
    true
  );
});

test('computeKycStatus stays pending until both Aadhaar images exist', () => {
  assert.equal(storageService.computeKycStatus({}), 'pending_documents');
  assert.equal(
    storageService.computeKycStatus({ aadhaarFront: docs('front.webp') }),
    'pending_documents'
  );
  assert.equal(
    storageService.computeKycStatus({ aadhaarFront: docs('front.webp'), aadhaarBack: docs('back.webp') }),
    'complete'
  );
});

test('computeKycStatus keeps an already verified member verified', () => {
  assert.equal(
    storageService.computeKycStatus({
      aadhaarFront: docs('front.webp'),
      aadhaarBack: docs('back.webp'),
      kycStatus: 'verified',
    }),
    'verified'
  );
});

test('kindConfig accepts the three API image kinds and rejects anything else', () => {
  assert.equal(storageService.kindConfig('avatar').field, 'avatar');
  assert.equal(storageService.kindConfig('aadhaar_front').field, 'aadhaarFront');
  assert.equal(storageService.kindConfig('aadhaar_back').field, 'aadhaarBack');
  assert.throws(
    () => storageService.kindConfig('passport'),
    (err) => err.name === 'ValidationError' && err.errors[0].message === 'Invalid image type'
  );
});

test('avatar removal does not change KYC completeness', () => {
  const member = {
    aadhaarFront: docs('front.webp'),
    aadhaarBack: docs('back.webp'),
  };
  assert.equal(storageService.hasAadhaarDocs(member), true);
  delete member.avatar;
  assert.equal(storageService.hasAadhaarDocs(member), true);
});
