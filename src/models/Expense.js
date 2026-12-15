'use strict';

const mongoose = require('mongoose');

// The kinds of expense a landlord can record. Extend this list to add more;
// the model enum, API validation and the list response all read from it.
const EXPENSE_TYPES = ['Electricity', 'Water', 'Damages', 'Other'];

const expenseSchema = new mongoose.Schema(
  {
    // Owning landlord account. Every query is scoped to this so one landlord
    // can never see or touch another's expenses.
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      required: true,
      index: true,
    },
    expenseType: {
      type: String,
      enum: EXPENSE_TYPES,
      required: [true, 'Expense type is required'],
    },
    remark: {
      type: String,
      required: [true, 'Remark is required'],
      trim: true,
      maxlength: 500,
    },
    amount: {
      type: Number,
      required: [true, 'Amount is required'],
      min: [1, 'Amount must be greater than 0'],
      max: [10000000, 'Amount looks too large'],
    },
    // India calendar day the expense belongs to; createdAt keeps the exact time.
    expenseDate: { type: Date, required: true },
  },
  { timestamps: true }
);

// Expense list and cash-out reports, newest first.
expenseSchema.index({ ownerId: 1, expenseDate: -1 });
// Type-filtered list.
expenseSchema.index({ ownerId: 1, expenseType: 1, expenseDate: -1 });

module.exports = mongoose.model('Expense', expenseSchema);
module.exports.EXPENSE_TYPES = EXPENSE_TYPES;
