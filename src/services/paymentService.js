'use strict';

const Payment = require('../models/Payment');
const RentPeriod = require('../models/RentPeriod');
const Member = require('../models/Member');
const mongoose = require('mongoose');
const { recalcPeriod } = require('./rentService');
const { parseDateInput, startOfDay, today } = require('../utils/dates');
const { ValidationError } = require('../utils/validate');
const { PAYMENT_METHODS } = require('../models/Payment');
const { requireOwnerId } = require('../utils/owner');

/** ObjectId filter or a 422 — never let a garbage id become a 500 CastError. */
function objectIdFilter(value, field) {
  const text = String(value || '').trim();
  if (!text) return null;
  if (!mongoose.isValidObjectId(text)) {
    throw new ValidationError([{ field, message: `Invalid ${field} filter` }]);
  }
  return new mongoose.Types.ObjectId(text);
}

/** Parsed date filter or a 422 — never query on an Invalid Date. */
function dateFilter(value, field) {
  const parsed = parseDateInput(String(value || '').trim());
  if (!parsed) {
    throw new ValidationError([{ field, message: `Invalid ${field} date filter (use YYYY-MM-DD)` }]);
  }
  return startOfDay(parsed);
}

/**
 * Record a payment against a rent period.
 * The server sets paymentDate to today's India calendar date; clients cannot
 * backdate it to a rent-period boundary. createdAt retains the exact timestamp.
 * The period must exist and be open, and the amount cannot exceed the member's
 * total outstanding balance. The amount is allocated oldest-overdue-first,
 * then to the selected cycle, and each cleared cycle is credited via allocations.
 */
async function addPayment({
  rentPeriodId,
  amount,
  paymentMethod,
  reference,
  notes,
  ownerId,
}) {
  const owner = requireOwnerId(ownerId);
  const periodId = objectIdFilter(rentPeriodId, 'rentPeriod');
  const period = periodId ? await RentPeriod.findOne({ _id: periodId, ownerId: owner }) : null;
  if (!period) {
    throw new ValidationError([{ field: 'rentPeriod', message: 'Rent period not found' }]);
  }
  if (period.isClosed) {
    throw new ValidationError([
      { field: 'rentPeriod', message: 'This rent period is closed and cannot accept payments' },
    ]);
  }
  const member = await Member.findOne({ _id: period.memberId, ownerId: owner });
  if (!member) {
    throw new ValidationError([{ field: 'rentPeriod', message: 'Member not found for this period' }]);
  }
  const on = today();
  const amountValue = Number(amount);
  if (!Number.isFinite(amountValue) || amountValue <= 0) {
    throw new ValidationError([{ field: 'amount', message: 'Amount must be greater than 0' }]);
  }
  if (amountValue > 10000000) {
    throw new ValidationError([{ field: 'amount', message: 'Amount looks too large' }]);
  }
  if (!PAYMENT_METHODS.includes(paymentMethod)) {
    throw new ValidationError([{ field: 'paymentMethod', message: 'Invalid payment method' }]);
  }

  // Recalculate first so the pending amount used for validation is fresh.
  const fresh = await recalcPeriod(period._id);

  // Every open cycle this member still owes, oldest first. Overdue cycles are
  // always settled before anything else; the cycle the payment was booked
  // against comes next, so a spanning payment lands exactly where the landlord
  // pointed it even when older non-overdue cycles exist.
  const openPeriods = await RentPeriod.find({
    ownerId: owner,
    memberId: fresh.memberId,
    isClosed: { $ne: true },
  })
    .sort({ startDate: 1 })
    .lean();

  const refDay = startOfDay(today());
  const isOverduePeriod = (p) => p.status === 'Overdue' || startOfDay(p.endDate) < refDay;
  const selId = String(fresh._id);
  const anchor =
    openPeriods.find((p) => String(p._id) === selId) || {
      _id: fresh._id,
      pendingAmount: fresh.pendingAmount,
      startDate: fresh.startDate,
      endDate: fresh.endDate,
      status: fresh.status,
    };

  const ordered = [];
  for (const p of openPeriods) if (isOverduePeriod(p)) ordered.push(p);
  if (!isOverduePeriod(anchor)) ordered.push(anchor);
  for (const p of openPeriods) if (!isOverduePeriod(p) && String(p._id) !== selId) ordered.push(p);
  if (!ordered.some((p) => String(p._id) === selId)) ordered.unshift(anchor);

  const round2 = (v) => Math.round((Number(v) || 0) * 100) / 100;
  const outstanding = round2(
    ordered.reduce((sum, p) => sum + Math.max(0, Number(p.pendingAmount) || 0), 0),
  );
  if (outstanding <= 0) {
    throw new ValidationError([{ field: 'amount', message: 'This member has no outstanding balance' }]);
  }
  if (amountValue > outstanding + 0.001) {
    throw new ValidationError([
      { field: 'amount', message: `Amount exceeds the outstanding balance (${outstanding})` },
    ]);
  }

  let remaining = round2(amountValue);
  const allocations = [];
  const touched = [];
  for (const p of ordered) {
    if (remaining <= 0) break;
    const pending = round2(Math.max(0, Number(p.pendingAmount) || 0));
    if (pending <= 0) continue;
    const take = round2(Math.min(remaining, pending));
    if (take <= 0) continue;
    allocations.push({
      rentPeriodId: p._id,
      amount: take,
      overdue: isOverduePeriod(p),
      periodStart: p.startDate,
      periodEnd: p.endDate,
    });
    touched.push(p._id);
    remaining = round2(remaining - take);
  }
  if (remaining > 0.001) {
    throw new ValidationError([
      { field: 'amount', message: `Amount exceeds the outstanding balance (${outstanding})` },
    ]);
  }

  const allocOverdue = round2(
    allocations.filter((a) => a.overdue).reduce((sum, a) => sum + a.amount, 0),
  );
  const allocCurrent = round2(amountValue - allocOverdue);

  const payment = await Payment.create({
    ownerId: owner,
    rentPeriodId: fresh._id,
    memberId: fresh.memberId,
    roomId: fresh.roomId,
    amount: round2(amountValue),
    paymentDate: on,
    paymentMethod,
    allocOverdue,
    allocCurrent,
    allocations,
    reference: reference ? String(reference).trim() : undefined,
    notes: notes ? String(notes).trim() : undefined,
  });
  for (const id of touched) await recalcPeriod(id);
  return payment;
}

/**
 * Permanently delete a payment recorded by mistake and recalculate the rent
 * totals of every cycle it credited. Nothing about the transaction is kept.
 * Works on closed periods too, so a mistake can always be corrected.
 */
async function deletePayment(paymentId, ownerId) {
  const owner = requireOwnerId(ownerId);
  const id = objectIdFilter(paymentId, 'payment');
  if (!id) {
    throw new ValidationError([{ field: 'payment', message: 'Payment not found' }]);
  }
  const payment = await Payment.findOne({ _id: id, ownerId: owner }).lean();
  if (!payment) {
    throw new ValidationError([{ field: 'payment', message: 'Payment not found' }]);
  }

  // Every cycle the money was credited to: the allocation ledger when present,
  // otherwise the single period the payment was booked against.
  const touched = new Set();
  for (const allocation of payment.allocations || []) {
    touched.add(String(allocation.rentPeriodId));
  }
  if (payment.rentPeriodId) touched.add(String(payment.rentPeriodId));

  const result = await Payment.deleteOne({ _id: id, ownerId: owner });
  if (!result.deletedCount) {
    throw new ValidationError([{ field: 'payment', message: 'Payment not found' }]);
  }
  for (const periodId of touched) await recalcPeriod(periodId);
  return {
    paymentId: String(id),
    amount: payment.amount,
    rentPeriodIds: [...touched],
  };
}

async function paymentsForPeriod(rentPeriodId, ownerId) {
  return Payment.find({ ownerId: requireOwnerId(ownerId), rentPeriodId })
    .sort({ paymentDate: 1, createdAt: 1 })
    .populate('memberId', 'name mobile')
    .populate('roomId', 'roomNumber')
    .lean();
}

async function paymentsForMember(memberId, ownerId) {
  return Payment.find({ ownerId: requireOwnerId(ownerId), memberId })
    .sort({ paymentDate: -1, createdAt: -1 })
    .populate('rentPeriodId', 'startDate endDate rentAmount status')
    .populate('roomId', 'roomNumber')
    .lean();
}

/** Payments page: filterable, newest first, with optional pagination. */
async function listPayments(filters = {}, ownerId) {
  const { roomId, memberId, paymentMethod, from, to, rentPeriodId } = filters;
  const query = { ownerId: requireOwnerId(ownerId) };
  const roomObjectId = objectIdFilter(roomId, 'roomId');
  if (roomObjectId) query.roomId = roomObjectId;
  const memberObjectId = objectIdFilter(memberId, 'memberId');
  if (memberObjectId) query.memberId = memberObjectId;
  const periodObjectId = objectIdFilter(rentPeriodId, 'rentPeriodId');
  if (periodObjectId) query.rentPeriodId = periodObjectId;
  if (paymentMethod && PAYMENT_METHODS.includes(paymentMethod)) {
    query.paymentMethod = paymentMethod;
  }
  if (from || to) {
    query.paymentDate = {};
    if (from) query.paymentDate.$gte = dateFilter(from, 'from');
    if (to) query.paymentDate.$lte = dateFilter(to, 'to');
  }
  const page = Math.max(1, Number(filters.page) || 1);
  const limit = Math.min(200, Math.max(10, Number(filters.limit) || 50));
  const [rows, total, sumRows] = await Promise.all([
    Payment.find(query)
      .sort({ paymentDate: -1, createdAt: -1 })
      .skip((page - 1) * limit)
      .limit(limit)
      .populate('memberId', 'name mobile status')
      .populate('roomId', 'roomNumber')
      .populate('rentPeriodId', 'startDate endDate status')
      .lean(),
    Payment.countDocuments(query),
    Payment.aggregate([{ $match: query }, { $group: { _id: null, total: { $sum: '$amount' } } }]),
  ]);
  return {
    rows,
    total,
    page,
    limit,
    pages: Math.max(1, Math.ceil(total / limit)),
    totalAmount: sumRows.length ? Math.round(sumRows[0].total * 100) / 100 : 0,
  };
}

/** Cash received per day inside a range (used by reports). */
async function totalsForRange(from, to, ownerId) {
  const match = { ownerId: requireOwnerId(ownerId), paymentDate: { $gte: from, $lte: to } };
  const [result] = await Payment.aggregate([
    { $match: match },
    { $group: { _id: null, total: { $sum: '$amount' }, count: { $sum: 1 } } },
  ]);
  return { total: result ? result.total : 0, count: result ? result.count : 0 };
}

module.exports = {
  addPayment,
  deletePayment,
  listPayments,
  paymentsForMember,
  paymentsForPeriod,
  totalsForRange,
};
