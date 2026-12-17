'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const mongoose = require('mongoose');
const Payment = require('../src/models/Payment');
const paymentService = require('../src/services/paymentService');

test('payment list uses one page query and one totals query', async (t) => {
  const ownerId = new mongoose.Types.ObjectId();
  const pipelines = [];
  t.mock.method(Payment, 'aggregate', async (pipeline) => {
    pipelines.push(pipeline);
    if (pipeline.some((stage) => stage.$group)) {
      return [{ _id: null, total: 3, totalAmount: 4500.5 }];
    }
    return [{ _id: 'p1', amount: 2000 }];
  });

  const result = await paymentService.listPayments(
    { page: 2, limit: 10 },
    String(ownerId)
  );

  assert.equal(pipelines.length, 2);
  const pagePipeline = pipelines.find((p) => !p.some((s) => s.$group));
  assert.deepEqual(pagePipeline[0], {
    $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)) },
  });
  assert.deepEqual(pagePipeline[1], {
    $sort: { paymentDate: -1, createdAt: -1 },
  });
  assert.deepEqual(pagePipeline[2], { $skip: 10 });
  assert.deepEqual(pagePipeline[3], { $limit: 10 });
  assert.equal(result.rows.length, 1);
  assert.equal(result.total, 3);
  assert.equal(result.page, 2);
  assert.equal(result.pages, 1);
  assert.equal(result.totalAmount, 4500.5);
});

test('payment list applies the method and date filters to both queries', async (t) => {
  const ownerId = new mongoose.Types.ObjectId();
  const pipelines = [];
  t.mock.method(Payment, 'aggregate', async (pipeline) => {
    pipelines.push(pipeline);
    return [];
  });

  await paymentService.listPayments(
    { paymentMethod: 'UPI', from: '2026-12-01', to: '2026-12-31' },
    String(ownerId)
  );

  for (const pipeline of pipelines) {
    const match = pipeline[0].$match;
    assert.equal(match.paymentMethod, 'UPI');
    assert.ok(match.paymentDate.$gte instanceof Date);
    assert.ok(match.paymentDate.$lte instanceof Date);
  }
});
