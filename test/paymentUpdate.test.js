'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const mongoose = require('mongoose');
const Payment = require('../src/models/Payment');
const RentPeriod = require('../src/models/RentPeriod');
const paymentService = require('../src/services/paymentService');

function ownerId() {
  return new mongoose.Types.ObjectId();
}

function mockRecalcPeriod(t) {
  t.mock.method(Payment, 'aggregate', async () => []);
  return t.mock.method(RentPeriod, 'findById', async (id) => ({
    _id: id,
    rentAmount: 8000,
    endDate: new Date('2030-12-31T00:00:00.000Z'),
    waivedAmount: 0,
    save: async () => {},
  }));
}

test('editing only the note saves it without touching rent periods', async (t) => {
  let saved = 0;
  const payment = {
    _id: new mongoose.Types.ObjectId(),
    amount: 1000,
    notes: '',
    rentPeriodId: new mongoose.Types.ObjectId(),
    allocations: [],
    save: async () => {
      saved += 1;
    },
  };
  t.mock.method(Payment, 'findOne', async () => payment);
  const recalc = t.mock.method(RentPeriod, 'findById', async () => null);

  await paymentService.updatePayment({
    paymentId: String(payment._id),
    notes: '  corrected note  ',
    ownerId: String(ownerId()),
  });

  assert.equal(payment.notes, 'corrected note');
  assert.equal(payment.amount, 1000);
  assert.equal(saved, 1);
  assert.equal(recalc.mock.callCount(), 0);
});

test('increasing the amount allocates the difference and recalculates', async (t) => {
  const periodId = new mongoose.Types.ObjectId();
  const payment = {
    _id: new mongoose.Types.ObjectId(),
    amount: 1000,
    notes: '',
    memberId: new mongoose.Types.ObjectId(),
    rentPeriodId: periodId,
    allocOverdue: 0,
    allocCurrent: 1000,
    allocations: [
      {
        rentPeriodId: periodId,
        amount: 1000,
        overdue: false,
        periodStart: new Date('2026-12-01T00:00:00.000Z'),
        periodEnd: new Date('2026-12-31T00:00:00.000Z'),
      },
    ],
    save: async () => {},
  };
  t.mock.method(Payment, 'findOne', async () => payment);
  t.mock.method(RentPeriod, 'find', () => ({
    sort: () => ({
      lean: async () => [
        {
          _id: periodId,
          pendingAmount: 2000,
          status: 'Partial',
          startDate: new Date('2026-12-01T00:00:00.000Z'),
          endDate: new Date('2026-12-31T00:00:00.000Z'),
        },
      ],
    }),
  }));
  const recalc = mockRecalcPeriod(t);

  await paymentService.updatePayment({
    paymentId: String(payment._id),
    amount: '1500',
    ownerId: String(ownerId()),
  });

  assert.equal(payment.amount, 1500);
  assert.equal(payment.allocations[0].amount, 1500);
  assert.equal(payment.allocCurrent, 1500);
  assert.equal(recalc.mock.callCount(), 1);
});

test('decreasing the amount takes credit from the newest rows first', async (t) => {
  const periodA = new mongoose.Types.ObjectId();
  const periodB = new mongoose.Types.ObjectId();
  const payment = {
    _id: new mongoose.Types.ObjectId(),
    amount: 2000,
    notes: '',
    memberId: new mongoose.Types.ObjectId(),
    rentPeriodId: periodA,
    allocations: [
      { rentPeriodId: periodA, amount: 500, overdue: true },
      { rentPeriodId: periodB, amount: 1500, overdue: false },
    ],
    save: async () => {},
  };
  t.mock.method(Payment, 'findOne', async () => payment);
  const recalc = mockRecalcPeriod(t);

  await paymentService.updatePayment({
    paymentId: String(payment._id),
    amount: 1200,
    ownerId: String(ownerId()),
  });

  assert.equal(payment.amount, 1200);
  assert.equal(payment.allocations.length, 2);
  assert.equal(payment.allocations[0].amount, 500);
  assert.equal(payment.allocations[1].amount, 700);
  assert.equal(payment.allocOverdue, 500);
  assert.equal(payment.allocCurrent, 700);
  assert.equal(recalc.mock.callCount(), 2);
});

test('an increase beyond the outstanding balance is rejected', async (t) => {
  const periodId = new mongoose.Types.ObjectId();
  let saved = 0;
  const payment = {
    _id: new mongoose.Types.ObjectId(),
    amount: 1000,
    notes: '',
    memberId: new mongoose.Types.ObjectId(),
    rentPeriodId: periodId,
    allocations: [{ rentPeriodId: periodId, amount: 1000, overdue: false }],
    save: async () => {
      saved += 1;
    },
  };
  t.mock.method(Payment, 'findOne', async () => payment);
  t.mock.method(RentPeriod, 'find', () => ({
    sort: () => ({
      lean: async () => [
        {
          _id: periodId,
          pendingAmount: 200,
          status: 'Partial',
          startDate: new Date('2026-12-01T00:00:00.000Z'),
          endDate: new Date('2026-12-31T00:00:00.000Z'),
        },
      ],
    }),
  }));

  await assert.rejects(
    paymentService.updatePayment({
      paymentId: String(payment._id),
      amount: 1500,
      ownerId: String(ownerId()),
    }),
    (err) =>
      err.name === 'ValidationError' &&
      /exceeds the outstanding balance/.test(err.errors[0].message)
  );
  assert.equal(saved, 0);
});

test('a landlord cannot edit another landlord\u2019s payment', async (t) => {
  t.mock.method(Payment, 'findOne', async () => null);

  await assert.rejects(
    paymentService.updatePayment({
      paymentId: String(new mongoose.Types.ObjectId()),
      amount: 500,
      ownerId: String(ownerId()),
    }),
    (err) => err.name === 'ValidationError' && err.errors[0].message === 'Payment not found'
  );
});
