'use strict';

const express = require('express');
const paymentService = require('../services/paymentService');
const Room = require('../models/Room');
const Member = require('../models/Member');
const { PAYMENT_METHODS } = require('../models/Payment');
const { sendApiError, wrap } = require('../utils/http');

const router = express.Router();

/** All payment transactions with filters. Query: ?roomId=&memberId=&method=&from=&to=&page= */
router.get(
  '/',
  wrap(async (req, res) => {
    try {
      const filters = {
        roomId: String(req.query.roomId || '').trim(),
        memberId: String(req.query.memberId || '').trim(),
        paymentMethod: String(req.query.paymentMethod || '').trim(),
        rentPeriodId: String(req.query.rentPeriodId || '').trim(),
        from: String(req.query.from || '').trim(),
        to: String(req.query.to || '').trim(),
        page: req.query.page,
      };
      // The filter dropdowns are independent of the payment page, so fetch
      // everything in one parallel wave instead of waiting for the list first.
      const [result, rooms, members] = await Promise.all([
        paymentService.listPayments(filters, req.user._id),
        Room.find({ ownerId: req.user._id })
          .select('roomNumber')
          .sort({ roomNumber: 1 })
          .lean(),
        Member.find({ ownerId: req.user._id })
          .select('name mobile')
          .sort({ name: 1 })
          .limit(300)
          .lean(),
      ]);
      return res.json({ ...result, rooms, members, methods: PAYMENT_METHODS });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Record a payment against a rent period. */
router.post(
  '/',
  wrap(async (req, res) => {
    try {
      const payment = await paymentService.addPayment({
        rentPeriodId: req.body.rentPeriodId,
        amount: req.body.amount,
        paymentMethod: req.body.paymentMethod,
        reference: req.body.reference,
        notes: req.body.notes,
        ownerId: req.user._id,
      });
      return res.status(201).json({ payment, message: 'Payment recorded. Rent totals recalculated.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Edit a payment's amount and/or note, then recalculate rent totals. */
router.patch(
  '/:id',
  wrap(async (req, res) => {
    try {
      const payment = await paymentService.updatePayment({
        paymentId: req.params.id,
        amount: req.body.amount,
        notes: req.body.notes,
        ownerId: req.user._id,
      });
      return res.json({ payment, message: 'Payment updated. Rent totals recalculated.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Permanently delete a payment recorded by mistake and recalculate rent totals. */
router.delete(
  '/:id',
  wrap(async (req, res) => {
    try {
      const result = await paymentService.deletePayment(req.params.id, req.user._id);
      return res.json({ ...result, message: 'Payment deleted. Rent totals recalculated.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

module.exports = router;
