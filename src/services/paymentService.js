'use strict';

const Payment = require('../models/Payment');
const RentPeriod = require('../models/RentPeriod');
const Member = require('../models/Member');
const mongoose = require('mongoose');
const { recalcPeriod } = require('./rentService');
const { parseDateInput, startOfDay, today } = require('../utils/dates');
const { parseAmount } = require('../utils/format');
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

/** Round to 2dp so money maths never drifts on floats. */
function round2(value) {
  return Math.round((Number(value) || 0) * 100) / 100;
}

/**
 * Orders a member's open cycles the way a payment settles them: overdue
 * cycles first (oldest first), then the selected cycle, then the rest oldest
 * first. `anchor` is the selected cycle; it may be passed even when it is not
 * in `openPeriods`.
 */
function orderForAllocation(openPeriods, anchor, reference = today()) {
  const refDay = startOfDay(reference);
  const isOverdue = (p) => p.status === 'Overdue' || startOfDay(p.endDate) < refDay;
  const selId = String(anchor._id);
  const ordered = [];
  for (const p of openPeriods) if (isOverdue(p)) ordered.push(p);
  if (!isOverdue(anchor)) ordered.push(anchor);
  for (const p of openPeriods) if (!isOverdue(p) && String(p._id) !== selId) ordered.push(p);
  if (!ordered.some((p) => String(p._id) === selId)) ordered.unshift(anchor);
  return { ordered, isOverdue };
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

  const selId = String(fresh._id);
  const anchor =
    openPeriods.find((p) => String(p._id) === selId) || {
      _id: fresh._id,
      pendingAmount: fresh.pendingAmount,
      startDate: fresh.startDate,
      endDate: fresh.endDate,
      status: fresh.status,
    };

  const { ordered, isOverdue } = orderForAllocation(openPeriods, anchor);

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
      overdue: isOverdue(p),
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
 * Edit a saved payment: its amount and/or its note. The payment date and the
 * cycle it was booked against never change.
 *
 * Increasing the amount allocates the difference like a new payment (overdue
 * cycles first). Decreasing it takes credit back from the newest allocation
 * rows first. Every cycle the payment touched - before and after - is
 * recalculated. Older payments without an allocation ledger are first captured
 * as a single row on the cycle they were booked against.
 */
async function updatePayment({ paymentId, amount, notes, ownerId }) {
  const owner = requireOwnerId(ownerId);
  const id = objectIdFilter(paymentId, 'payment');
  if (!id) {
    throw new ValidationError([{ field: 'payment', message: 'Payment not found' }]);
  }
  const payment = await Payment.findOne({ _id: id, ownerId: owner });
  if (!payment) {
    throw new ValidationError([{ field: 'payment', message: 'Payment not found' }]);
  }

  const hasAmount = amount !== undefined && amount !== null && String(amount).trim() !== '';
  const hasNotes = notes !== undefined;
  if (!hasAmount && !hasNotes) {
    throw new ValidationError([{ field: 'amount', message: 'Nothing to update' }]);
  }

  let amountValue = round2(payment.amount);
  if (hasAmount) {
    const parsed = parseAmount(amount);
    if (Number.isNaN(parsed) || parsed <= 0) {
      throw new ValidationError([{ field: 'amount', message: 'Amount must be greater than 0' }]);
    }
    if (parsed < 1) {
      throw new ValidationError([{ field: 'amount', message: 'Amount must be at least 1' }]);
    }
    if (parsed > 10000000) {
      throw new ValidationError([{ field: 'amount', message: 'Amount looks too large' }]);
    }
    amountValue = round2(parsed);
  }

  let notesValue = payment.notes;
  if (hasNotes) {
    notesValue = String(notes ?? '').trim();
    if (notesValue.length > 500) {
      throw new ValidationError([
        { field: 'notes', message: 'Note must be 500 characters or fewer' },
      ]);
    }
  }

  const delta = round2(amountValue - payment.amount);
  if (Math.abs(delta) <= 0.001) {
    payment.notes = notesValue;
    await payment.save();
    return payment;
  }

  const touched = new Set();
  for (const a of payment.allocations || []) touched.add(String(a.rentPeriodId));
  if (payment.rentPeriodId) touched.add(String(payment.rentPeriodId));

  // Work on plain ledger rows. A legacy payment (no ledger) is captured as one
  // row for its full amount on the cycle it was booked against, so both the
  // increase and decrease paths below treat it uniformly.
  let ledger = (payment.allocations || []).map((a) => ({
    rentPeriodId: a.rentPeriodId,
    amount: round2(a.amount),
    overdue: a.overdue === true,
    periodStart: a.periodStart,
    periodEnd: a.periodEnd,
  }));
  if (ledger.length === 0) {
    const booked = await RentPeriod.findOne({
      _id: payment.rentPeriodId,
      ownerId: owner,
    }).lean();
    const { isOverdue } = orderForAllocation(
      [],
      booked || { _id: payment.rentPeriodId },
    );
    ledger = [
      {
        rentPeriodId: payment.rentPeriodId,
        amount: round2(payment.amount),
        overdue: booked ? isOverdue(booked) : false,
        periodStart: booked ? booked.startDate : undefined,
        periodEnd: booked ? booked.endDate : undefined,
      },
    ];
  }

  if (delta > 0) {
    // The extra money settles what is still open today, same order as a new
    // payment: overdue cycles first, then the booked cycle, then the rest.
    const openPeriods = await RentPeriod.find({
      ownerId: owner,
      memberId: payment.memberId,
      isClosed: { $ne: true },
    })
      .sort({ startDate: 1 })
      .lean();
    const anchor =
      openPeriods.find((p) => String(p._id) === String(payment.rentPeriodId)) ||
      openPeriods[0];
    if (!anchor) {
      throw new ValidationError([
        { field: 'amount', message: 'This member has no outstanding balance' },
      ]);
    }
    const { ordered, isOverdue } = orderForAllocation(openPeriods, anchor);
    const outstanding = round2(
      ordered.reduce((sum, p) => sum + Math.max(0, Number(p.pendingAmount) || 0), 0),
    );
    if (outstanding <= 0) {
      throw new ValidationError([
        { field: 'amount', message: 'This member has no outstanding balance' },
      ]);
    }
    if (delta > outstanding + 0.001) {
      throw new ValidationError([
        { field: 'amount', message: `Amount exceeds the outstanding balance (${outstanding})` },
      ]);
    }

    let remaining = delta;
    for (const p of ordered) {
      if (remaining <= 0) break;
      const pending = round2(Math.max(0, Number(p.pendingAmount) || 0));
      if (pending <= 0) continue;
      const take = round2(Math.min(remaining, pending));
      if (take <= 0) continue;
      const key = String(p._id);
      const row = ledger.find((a) => String(a.rentPeriodId) === key);
      if (row) {
        row.amount = round2(row.amount + take);
      } else {
        ledger.push({
          rentPeriodId: p._id,
          amount: take,
          overdue: isOverdue(p),
          periodStart: p.startDate,
          periodEnd: p.endDate,
        });
      }
      touched.add(key);
      remaining = round2(remaining - take);
    }
    if (remaining > 0.001) {
      throw new ValidationError([
        { field: 'amount', message: `Amount exceeds the outstanding balance (${outstanding})` },
      ]);
    }
  } else {
    // Take the reduction from the most recently credited rows first, so the
    // oldest dues stay settled exactly as they were.
    let toRemove = round2(-delta);
    for (let i = ledger.length - 1; i >= 0 && toRemove > 0; i -= 1) {
      const take = Math.min(toRemove, ledger[i].amount);
      ledger[i].amount = round2(ledger[i].amount - take);
      toRemove = round2(toRemove - take);
    }
    ledger = ledger.filter((a) => a.amount > 0);
  }

  payment.amount = amountValue;
  payment.notes = notesValue;
  payment.allocations = ledger;
  const allocOverdue = round2(
    ledger.filter((a) => a.overdue).reduce((sum, a) => sum + a.amount, 0),
  );
  payment.allocOverdue = allocOverdue;
  payment.allocCurrent = round2(amountValue - allocOverdue);
  await payment.save();

  // Independent periods recalculate in parallel; each keeps its own totals.
  await Promise.all([...touched].map((periodId) => recalcPeriod(periodId)));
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
  // One round trip instead of find + delete: the deleted document already
  // carries the ledger needed for the recalculation below.
  const payment = await Payment.findOneAndDelete({ _id: id, ownerId: owner }).lean();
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

  // Independent periods recalculate in parallel; each keeps its own totals.
  await Promise.all([...touched].map((periodId) => recalcPeriod(periodId)));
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

  // Two round trips instead of six: the page and its member/room/period joins
  // run in one aggregation, and count + sum in another. The old
  // find + 3 populates + countDocuments + aggregate cost one query per
  // populate, which dominated the response time on a remote database.
  const [rows, metaRows] = await Promise.all([
    Payment.aggregate([
      { $match: query },
      { $sort: { paymentDate: -1, createdAt: -1 } },
      { $skip: (page - 1) * limit },
      { $limit: limit },
      {
        $lookup: {
          from: 'members',
          localField: 'memberId',
          foreignField: '_id',
          as: 'memberId',
        },
      },
      { $unwind: { path: '$memberId', preserveNullAndEmptyArrays: true } },
      {
        $lookup: {
          from: 'rooms',
          localField: 'roomId',
          foreignField: '_id',
          as: 'roomId',
        },
      },
      { $unwind: { path: '$roomId', preserveNullAndEmptyArrays: true } },
      {
        $lookup: {
          from: 'rentperiods',
          localField: 'rentPeriodId',
          foreignField: '_id',
          as: 'rentPeriodId',
        },
      },
      { $unwind: { path: '$rentPeriodId', preserveNullAndEmptyArrays: true } },
      {
        // Same shape the populated lean docs had, trimmed to the fields the
        // app reads so the JSON stays small.
        $project: {
          ownerId: 1,
          amount: 1,
          paymentDate: 1,
          paymentMethod: 1,
          reference: 1,
          notes: 1,
          createdAt: 1,
          allocOverdue: 1,
          allocCurrent: 1,
          allocations: 1,
          memberId: {
            _id: '$memberId._id',
            name: '$memberId.name',
            mobile: '$memberId.mobile',
            status: '$memberId.status',
          },
          roomId: { _id: '$roomId._id', roomNumber: '$roomId.roomNumber' },
          rentPeriodId: {
            _id: '$rentPeriodId._id',
            startDate: '$rentPeriodId.startDate',
            endDate: '$rentPeriodId.endDate',
            status: '$rentPeriodId.status',
          },
        },
      },
    ]),
    Payment.aggregate([
      { $match: query },
      {
        $group: {
          _id: null,
          total: { $sum: 1 },
          totalAmount: { $sum: '$amount' },
        },
      },
    ]),
  ]);

  const total = metaRows.length ? metaRows[0].total : 0;
  return {
    rows,
    total,
    page,
    limit,
    pages: Math.max(1, Math.ceil(total / limit)),
    totalAmount: metaRows.length ? round2(metaRows[0].totalAmount) : 0,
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
  updatePayment,
  listPayments,
  paymentsForMember,
  paymentsForPeriod,
  totalsForRange,
};
