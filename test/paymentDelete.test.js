'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const mongoose = require('mongoose');
const Payment = require('../src/models/Payment');
const RentPeriod = require('../src/models/RentPeriod');
const paymentService = require('../src/services/paymentService');

test('deleting a payment recalculates every period it credited', async (t) => {
  const ownerId = new mongoose.Types.ObjectId();
  const paymentId = new mongoose.Types.ObjectId();
  const periodA = new mongoose.Types.ObjectId();
  const periodB = new mongoose.Types.ObjectId();

  t.mock.method(Payment, 'findOne', () => ({
    lean: async () => ({
      _id: paymentId,
      amount: 2000,
      rentPeriodId: periodA,
      allocations: [
        { rentPeriodId: periodA, amount: 500 },
        { rentPeriodId: periodB, amount: 1500 },
      ],
    }),
  }));
  t.mock.method(Payment, 'deleteOne', async () => ({ deletedCount: 1 }));
  t.mock.method(Payment, 'aggregate', async () => []);
  const recalc = t.mock.method(RentPeriod, 'findById', async (id) => ({
    _id: id,
    rentAmount: 8000,
    endDate: new Date('2030-12-31T00:00:00.000Z'),
    waivedAmount: 0,
    save: async () => {},
  }));

  const result = await paymentService.deletePayment(String(paymentId), String(ownerId));

  assert.deepEqual(
    result.rentPeriodIds.sort(),
    [String(periodA), String(periodB)].sort()
  );
  assert.equal(result.amount, 2000);
  assert.equal(recalc.mock.callCount(), 2);
});

test('a landlord cannot delete another landlord\u2019s payment', async (t) => {
  t.mock.method(Payment, 'findOne', () => ({ lean: async () => null }));

  await assert.rejects(
    paymentService.deletePayment(
      String(new mongoose.Types.ObjectId()),
      String(new mongoose.Types.ObjectId())
    ),
    (err) => err.name === 'ValidationError' && err.errors[0].message === 'Payment not found'
  );
});

test('deleting with an invalid payment id is a validation error', async () => {
  await assert.rejects(
    paymentService.deletePayment('not-an-id', String(new mongoose.Types.ObjectId())),
    (err) => err.name === 'ValidationError' && err.errors[0].message === 'Invalid payment filter'
  );
});
