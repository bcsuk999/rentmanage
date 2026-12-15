'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const mongoose = require('mongoose');
const Expense = require('../src/models/Expense');
const Member = require('../src/models/Member');
const Room = require('../src/models/Room');
const dashboardService = require('../src/services/dashboardService');
const expenseService = require('../src/services/expenseService');
const { ValidationError } = require('../src/utils/validate');
const { today } = require('../src/utils/dates');

/** Minimal Mongoose query chain: every builder returns itself, lean() resolves. */
function chain(result) {
  const query = {
    select: () => query,
    sort: () => query,
    skip: () => query,
    limit: () => query,
    populate: () => query,
    lean: async () => result,
  };
  return query;
}

const ownerId = () => String(new mongoose.Types.ObjectId());

test('create records the expense with the owner and today\'s date', async (t) => {
  const owner = ownerId();
  let created;
  t.mock.method(Expense, 'create', async (data) => {
    created = data;
    return { _id: new mongoose.Types.ObjectId(), ...data, createdAt: new Date() };
  });

  const expense = await expenseService.addExpense({
    expenseType: 'Electricity',
    remark: 'October EB bill',
    amount: 1200.5,
    ownerId: owner,
  });

  assert.equal(String(created.ownerId), owner);
  assert.equal(created.expenseDate.toISOString(), today().toISOString());
  assert.equal(created.amount, 1200.5);
  assert.equal(expense.ownerId, undefined); // never leaked
  assert.equal(expense.expenseType, 'Electricity');
  assert.equal(expense.remark, 'October EB bill');
});

test('create rejects an unknown expense type', async () => {
  await assert.rejects(
    expenseService.addExpense({
      expenseType: 'Rent',
      remark: 'Not an expense type',
      amount: 100,
      ownerId: ownerId(),
    }),
    (err) => err instanceof ValidationError && err.status === 422
  );
});

test('create requires a remark', async () => {
  await assert.rejects(
    expenseService.addExpense({
      expenseType: 'Water',
      remark: '   ',
      amount: 100,
      ownerId: ownerId(),
    }),
    (err) => err instanceof ValidationError
  );
});

test('create rejects bad amounts', async () => {
  for (const amount of [0, -5, 'abc', 1200.456, 10000001]) {
    await assert.rejects(
      expenseService.addExpense({
        expenseType: 'Damages',
        remark: 'Broken door',
        amount,
        ownerId: ownerId(),
      }),
      (err) => err instanceof ValidationError,
      `amount ${amount} should be rejected`
    );
  }
});

test('list applies filters and clamps pagination', async (t) => {
  const owner = ownerId();
  let seen;
  t.mock.method(Expense, 'find', (query) => {
    seen = query;
    return chain([]);
  });
  t.mock.method(Expense, 'countDocuments', async () => 0);
  t.mock.method(Expense, 'aggregate', async () => []);

  const result = await expenseService.listExpenses(
    { expenseType: 'Water', from: '2026-12-01', to: '2026-12-31', page: '2', limit: '500' },
    owner
  );

  assert.equal(String(seen.ownerId), owner);
  assert.equal(seen.expenseType, 'Water');
  assert.equal(seen.expenseDate.$gte.toISOString(), '2026-12-01T00:00:00.000Z');
  assert.equal(seen.expenseDate.$lte.toISOString(), '2026-12-31T00:00:00.000Z');
  assert.equal(result.page, 2);
  assert.equal(result.limit, 200);
});

test('list applies a literal search term', async (t) => {
  let seen;
  t.mock.method(Expense, 'find', (query) => {
    seen = query;
    return chain([]);
  });
  t.mock.method(Expense, 'countDocuments', async () => 0);
  t.mock.method(Expense, 'aggregate', async () => []);

  await expenseService.listExpenses({ q: 'EB (Oct)' }, ownerId());

  assert.equal(seen.$or.length, 2);
  // Regex characters in the term are matched literally.
  assert.equal(seen.$or[0].remark.test('EB (Oct) bill'), true);
  assert.equal(seen.$or[0].remark.test('EB Oct bill'), false);
});

test('list reports the total of the whole filtered set', async (t) => {
  t.mock.method(Expense, 'find', () => chain([
    {
      _id: new mongoose.Types.ObjectId(),
      ownerId: new mongoose.Types.ObjectId(),
      expenseType: 'Other',
      remark: 'Misc',
      amount: 100,
      expenseDate: new Date(),
      createdAt: new Date(),
    },
  ]));
  t.mock.method(Expense, 'countDocuments', async () => 3);
  t.mock.method(Expense, 'aggregate', async () => [{ _id: null, total: 1500.555 }]);

  const result = await expenseService.listExpenses({}, ownerId());

  assert.equal(result.totalAmount, 1500.56);
  assert.equal(result.rows.length, 1);
  assert.equal(result.rows[0].ownerId, undefined); // public payload only
});

test('list rejects an invalid date filter', async () => {
  await assert.rejects(
    expenseService.listExpenses({ from: 'nope' }, ownerId()),
    (err) => err instanceof ValidationError
  );
});

test('summary includes expenses up to today', async (t) => {
  t.mock.method(Member, 'find', () => chain([]));
  t.mock.method(Room, 'find', () => chain([]));
  t.mock.method(Expense, 'find', () => chain([{ amount: 400 }, { amount: 250.5 }]));

  const summary = await dashboardService.summary({ ownerId: ownerId() });

  assert.equal(summary.expense, 650.5);
});

test('ranged summary includes expenses inside the period', async (t) => {
  t.mock.method(Member, 'find', () => chain([]));
  t.mock.method(Room, 'find', () => chain([]));
  t.mock.method(Expense, 'find', () => chain([{ amount: 1200 }]));

  const summary = await dashboardService.summary({
    from: '2026-12-01',
    to: '2026-12-31',
    ownerId: ownerId(),
  });

  assert.equal(summary.expense, 1200);
});
