'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { optionalMobile, ValidationError } = require('../src/utils/validate');

test('optionalMobile treats a blank value as missing', () => {
  assert.equal(optionalMobile(''), undefined);
  assert.equal(optionalMobile('   '), undefined);
  assert.equal(optionalMobile(undefined), undefined);
});

test('optionalMobile strips spaces and dashes', () => {
  assert.equal(optionalMobile('98765 43210'), '9876543210');
  assert.equal(optionalMobile('98765-43210'), '9876543210');
});

test('optionalMobile rejects a number that is not 10 digits', () => {
  assert.throws(
    () => optionalMobile('12345'),
    (err) => err instanceof ValidationError && err.errors[0].field === 'Mobile'
  );
});
