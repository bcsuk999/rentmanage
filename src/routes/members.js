'use strict';

const express = require('express');
const multer = require('multer');
const memberService = require('../services/memberService');
const Room = require('../models/Room');
const { sendApiError, wrap } = require('../utils/http');
const { cycleEnd, parseDateInput } = require('../utils/dates');

const router = express.Router();
const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 5 * 1024 * 1024, files: 1 },
});

function uploadImage(field = 'image') {
  return (req, res, next) => {
    upload.single(field)(req, res, (err) => {
      if (!err) return next();
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(422).json({ error: 'Image must be 5 MB or smaller' });
      }
      return res.status(400).json({ error: err.message || 'Invalid image upload' });
    });
  };
}

/** Global member search. Query: ?search=&roomId=&status= (default active). */
router.get(
  '/',
  wrap(async (req, res) => {
    try {
      const search = String(req.query.search || '').trim();
      const status = String(req.query.status || 'active');
      const roomId = String(req.query.roomId || '').trim();
      const members = await memberService.searchMembers({ search, roomId, status, ownerId: req.user._id });
      const rooms = await Room.find({ ownerId: req.user._id }).select('roomNumber').sort({ roomNumber: 1 }).lean();
      const roomMap = new Map(rooms.map((r) => [r._id.toString(), r.roomNumber]));
      return res.json({
        members: members.map((m) => ({ ...m, roomNumber: roomMap.get(m.roomId.toString()) || '-' })),
        rooms,
      });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Former tenants with their billed/collected/waived/outstanding totals. */
router.get(
  '/vacated',
  wrap(async (req, res) => {
    try {
      return res.json(await memberService.vacatedMembers(req.user._id));
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

router.patch(
  '/:id',
  wrap(async (req, res) => {
    try {
      const member = await memberService.updateMember(req.params.id, req.body, req.user._id);
      return res.json({ member, message: `${member.name} updated.` });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Preview the first rental cycle end for a rent start date. Query: ?rentStartDate= */
router.get(
  '/meta/cycle-preview',
  wrap(async (req, res) => {
    try {
      const parsed = parseDateInput(req.query.rentStartDate);
      return res.json({ cycleEnd: parsed ? cycleEnd(parsed) : null });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

router.post(
  '/:id/vacate',
  wrap(async (req, res) => {
    try {
      const result = await memberService.vacateMember(req.params.id, req.body, req.user._id);
      return res.json({
        member: result.member,
        outstanding: result.outstanding,
        message: `${result.member.name} marked vacated. History kept. Outstanding: ${result.outstanding}.`,
      });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

router.post(
  '/:id/waive',
  wrap(async (req, res) => {
    try {
      const result = await memberService.waiveMemberDebt(req.params.id, req.body, req.user._id);
      return res.json({
        member: result.member,
        waivedAmount: result.waivedAmount,
        outstanding: result.outstanding,
        message: `${result.member.name}: waived ${result.waivedAmount}. Still to collect: ${result.outstanding}.`,
      });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Upload an image before the member exists. The returned id is linked on create. */
router.post(
  '/images/staged/:kind',
  uploadImage('image'),
  wrap(async (req, res) => {
    try {
      const kind = String(req.params.kind || '').replace(/-/g, '_');
      const upload = await memberService.stageMemberImage(kind, req.file, req.user._id);
      return res.status(201).json({ upload, message: 'Image uploaded.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

/** Remove a staged image the user picked but then removed before saving. */
router.delete(
  '/images/staged/:id',
  wrap(async (req, res) => {
    try {
      await memberService.discardStagedImage(req.params.id, req.user._id);
      return res.json({ message: 'Image removed.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

router.post(
  '/:id/images/:kind',
  uploadImage('image'),
  wrap(async (req, res) => {
    try {
      const kind = String(req.params.kind || '').replace(/-/g, '_');
      const member = await memberService.setMemberImage(req.params.id, kind, req.file, req.user._id);
      return res.json({ member, message: 'Image uploaded.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

router.delete(
  '/:id/images/:kind',
  wrap(async (req, res) => {
    try {
      const kind = String(req.params.kind || '').replace(/-/g, '_');
      const member = await memberService.removeMemberImage(req.params.id, kind, req.user._id);
      return res.json({ member, message: 'Image removed.' });
    } catch (err) {
      return sendApiError(res, err);
    }
  })
);

module.exports = router;
