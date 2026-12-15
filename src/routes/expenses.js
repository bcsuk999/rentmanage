'use strict';

const express = require('express');
const expenseService = require('../services/expenseService');
const { EXPENSE_TYPES } = require('../models/Expense');
const { sendApiError, wrap } = require('../utils/http');

const router = express.Router();

/** All expense records with filters.
 *  Query: ?expenseType=&q=&from=&to=&page=&limit= */
router.get(
  '/',
  wrap(async (req, res) => {
    try {
      const result = await expenseService.listExpenses(
        {
          expenseType: String(req.query.expenseType || '').trim(),
          q: String(req.query.q || '').trim(),
          from: String(req.query.from || '').trim(),
          to: String(req.query.to || '').trim(),
          page: req.query.page,
          limit: req.query.limit,
        },
        req.user._id
      );
      return res.json({ ...result, types: EXPENSE_TYPES });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Record one expense: expense type, remark and amount. */
router.post(
  '/',
  wrap(async (req, res) => {
    try {
      const expense = await expenseService.addExpense({
        expenseType: req.body.expenseType,
        remark: req.body.remark,
        amount: req.body.amount,
        ownerId: req.user._id,
      });
      return res.status(201).json({ expense, message: 'Expense recorded.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

module.exports = router;
