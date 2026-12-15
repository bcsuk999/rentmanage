'use strict';

const Expense = require('../models/Expense');
const { EXPENSE_TYPES } = require('../models/Expense');
const {
  ValidationError,
  collect,
  oneOf,
  requireAmount,
  requireText,
} = require('../utils/validate');
const { parseDateInput, startOfDay, today } = require('../utils/dates');
const { requireOwnerId } = require('../utils/owner');

/** Parsed date filter or a 422 - never query on an Invalid Date. */
function dateFilter(value, field) {
  const parsed = parseDateInput(String(value || '').trim());
  if (!parsed) {
    throw new ValidationError([{ field, message: `Invalid ${field} date filter (use YYYY-MM-DD)` }]);
  }
  return startOfDay(parsed);
}

/** The three required fields, validated together so every error is reported at once. */
function parseExpenseInput({ expenseType, remark, amount } = {}) {
  return collect((safe) => ({
    expenseType: safe(() => oneOf(expenseType, EXPENSE_TYPES, 'Expense type')),
    remark: safe(() => requireText(remark, 'Remark', { max: 500 })),
    amount: safe(() => requireAmount(amount, 'Amount')),
  }));
}

/** Public payload. Never spread the raw document: that would leak ownerId. */
function publicExpense(doc) {
  return {
    _id: doc._id,
    expenseType: doc.expenseType,
    remark: doc.remark,
    amount: doc.amount,
    expenseDate: doc.expenseDate,
    createdAt: doc.createdAt,
  };
}

/**
 * Record one expense (electricity, water, damages, other).
 * The server stamps expenseDate with today's India calendar date, exactly like
 * a payment's paymentDate; createdAt keeps the exact timestamp.
 */
async function addExpense({ expenseType, remark, amount, ownerId }) {
  const owner = requireOwnerId(ownerId);
  const input = parseExpenseInput({ expenseType, remark, amount });
  const expense = await Expense.create({
    ownerId: owner,
    ...input,
    expenseDate: today(),
  });
  return publicExpense(expense);
}

/** Expenses page: filterable by type and date, newest first, paginated. */
async function listExpenses(filters = {}, ownerId) {
  const owner = requireOwnerId(ownerId);
  const query = { ownerId: owner };

  // An unknown type is ignored, like an unknown payment method.
  const type = String(filters.expenseType || '').trim();
  if (type && EXPENSE_TYPES.includes(type)) query.expenseType = type;

  // Free-text search over the remark and the type. The term is escaped, so a
  // remark containing regex characters ("EB (Oct)") is matched literally.
  const q = String(filters.q || '').trim();
  if (q) {
    const pattern = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
    query.$or = [{ remark: pattern }, { expenseType: pattern }];
  }

  if (filters.from || filters.to) {
    query.expenseDate = {};
    if (filters.from) query.expenseDate.$gte = dateFilter(filters.from, 'from');
    if (filters.to) query.expenseDate.$lte = dateFilter(filters.to, 'to');
  }

  const page = Math.max(1, Number(filters.page) || 1);
  const limit = Math.min(200, Math.max(10, Number(filters.limit) || 50));
  const [rows, total, sumRows] = await Promise.all([
    Expense.find(query)
      .sort({ expenseDate: -1, createdAt: -1 })
      .skip((page - 1) * limit)
      .limit(limit)
      .lean(),
    Expense.countDocuments(query),
    Expense.aggregate([{ $match: query }, { $group: { _id: null, total: { $sum: '$amount' } } }]),
  ]);
  return {
    rows: rows.map(publicExpense),
    total,
    page,
    limit,
    pages: Math.max(1, Math.ceil(total / limit)),
    // Whole filtered set, not just this page.
    totalAmount: sumRows.length ? Math.round(sumRows[0].total * 100) / 100 : 0,
  };
}

module.exports = {
  addExpense,
  listExpenses,
};
