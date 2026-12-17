'use strict';

const RentPeriod = require('../models/RentPeriod');
const Member = require('../models/Member');
const Payment = require('../models/Payment');
const Landlord = require('../models/Landlord');
const { addDays, cycleAt, cycleIndexFor, isOverdue, startOfDay, today } = require('../utils/dates');
const { ValidationError } = require('../utils/validate');

/** Cycles generated ahead of today so advance payments can be recorded early. */
const FUTURE_CYCLES = 1;

/**
 * Derive paid/pending/status from server-side values only.
 * Pending = rent - paid - waived. Zero pending => Paid. Ended with pending => Overdue.
 */
function deriveTotals(rentAmount, paidAmount, endDate, reference = today(), waivedAmount = 0) {
  const rent = Number(rentAmount) || 0;
  const paid = Math.max(0, Number(paidAmount) || 0);
  const waived = Math.max(0, Number(waivedAmount) || 0);
  const pending = Math.max(0, Math.round((rent - paid - waived) * 100) / 100);
  let status;
  if (pending <= 0) {
    status = 'Paid';
  } else if (isOverdue(endDate, reference)) {
    status = 'Overdue';
  } else if (paid > 0) {
    status = 'Partial';
  } else {
    status = 'Pending';
  }
  return { rentAmount: rent, paidAmount: paid, pendingAmount: pending, status };
}

/** Last cycle a member should own: today's cycle (plus FUTURE_CYCLES) or the vacating month. */
function generationCeiling(member, reference = today()) {
  const anchor = startOfDay(member.rentStartDate);
  const lastIndex = cycleIndexFor(anchor, reference);
  if (lastIndex < 0) return -1;
  const ceiling = addDays(cycleAt(anchor, lastIndex + FUTURE_CYCLES).end, 0);
  if (member.vacatingDate) {
    const vacate = startOfDay(member.vacatingDate);
    if (vacate < ceiling) return vacate;
  }
  return ceiling;
}

/**
 * Pure planner: which cycle docs are missing for one member, given their
 * already-stored periods. No database access, so the bulk path can plan for
 * every member from a single preloaded query. Overlap rules match the old
 * per-member implementation exactly.
 */
function planMissingPeriods(member, existing, reference = today()) {
  const anchor = startOfDay(member.rentStartDate);
  const ceiling = generationCeiling(member, reference);
  if (ceiling < anchor) return [];

  const starts = existing.map((p) => startOfDay(p.startDate).getTime());
  const knownStarts = new Set(starts);
  const ranges = existing.map((p) => ({ start: startOfDay(p.startDate), end: startOfDay(p.endDate) }));

  const docs = [];
  const lastIndex = cycleIndexFor(anchor, ceiling);
  for (let index = 0; index <= lastIndex; index += 1) {
    const { start, end } = cycleAt(anchor, index);
    if (start > ceiling) break;
    if (knownStarts.has(start.getTime())) continue;
    // Guard against overlaps with an already stored period.
    const overlaps =
      ranges.some((r) => r.start < end && r.end >= start) ||
      docs.some((d) => d.startDate < end && d.endDate >= start);
    if (overlaps) continue;
    docs.push({
      ownerId: member.ownerId,
      memberId: member._id,
      roomId: member.roomId,
      startDate: start,
      endDate: end,
      rentAmount: member.monthlyRent,
      paidAmount: 0,
      pendingAmount: member.monthlyRent,
      status: 'Pending',
    });
    knownStarts.add(start.getTime());
  }
  return docs;
}

/**
 * Create any missing rent periods for one member.
 * Uses the member's own rent start date as the cycle anchor, so every member
 * gets an individual rental cycle. Never creates overlapping cycles.
 */
async function ensurePeriodsForMember(member, reference = today()) {
  const existing = await RentPeriod.find({ memberId: member._id })
    .sort({ startDate: 1 })
    .select('startDate endDate')
    .lean();
  const docs = planMissingPeriods(member, existing, reference);

  const created = [];
  for (const doc of docs) {
    try {
      created.push(await RentPeriod.create(doc));
    } catch (err) {
      if (err && err.code === 11000) continue; // created concurrently
      throw err;
    }
  }
  await refreshOverdueStatuses({ memberId: member._id, ownerId: member.ownerId, reference });
  return created;
}

/** True when a bulk-write failure is only duplicate-key conflicts (a concurrent request won the race). */
function isDupKeyOnly(err) {
  if (!err) return false;
  const writeErrors = Array.isArray(err.writeErrors) ? err.writeErrors : null;
  if (writeErrors && writeErrors.length) {
    return writeErrors.every((e) => e && (e.code === 11000 || e.code === 11001));
  }
  return err.code === 11000 || err.code === 11001;
}

/** Best-effort inserted count from a bulk-write error (informational only). */
function bulkInsertedCount(err, attempted) {
  const result = err && err.result ? err.result : null;
  if (result && Number.isFinite(result.insertedCount)) return result.insertedCount;
  if (result && Number.isFinite(result.nInserted)) return result.nInserted;
  if (err && Array.isArray(err.insertedDocs)) return err.insertedDocs.length;
  if (attempted === 0) return 0;
  return 0;
}

/**
 * Generate periods for every active member (optionally scoped to one room).
 * Batched: one member query + one period query + one bulk insert, instead of
 * one period query and up to one insert per member on every rooms-list call.
 */
async function ensurePeriodsForActiveMembers({ roomId = null, reference = today(), ownerId = null } = {}) {
  if (!ownerId) {
    throw new ValidationError([{ field: 'owner', message: 'Owner is required' }]);
  }
  const filter = { status: 'active', ownerId };
  if (roomId) filter.roomId = roomId;
  const members = await Member.find(filter)
    .select('ownerId rentStartDate monthlyRent roomId vacatingDate status')
    .lean();
  if (!members.length) return { members: 0, created: 0 };

  const existing = await RentPeriod.find({ memberId: { $in: members.map((m) => m._id) } })
    .select('memberId startDate endDate')
    .lean();
  const existingByMember = new Map();
  for (const p of existing) {
    const key = p.memberId.toString();
    if (!existingByMember.has(key)) existingByMember.set(key, []);
    existingByMember.get(key).push(p);
  }

  const docs = [];
  for (const member of members) {
    docs.push(...planMissingPeriods(member, existingByMember.get(member._id.toString()) || [], reference));
  }
  let created = 0;
  if (docs.length) {
    try {
      const inserted = await RentPeriod.insertMany(docs, { ordered: false });
      created = inserted.length;
    } catch (err) {
      if (!isDupKeyOnly(err)) throw err; // real validation/write failure
      created = bulkInsertedCount(err, docs.length);
    }
  }
  const overdueRefreshed = await refreshOverdueStatuses({ reference, ownerId });
  return { members: members.length, created, overdueRefreshed };
}

/**
 * Flip lapsed cycles to Overdue. recalcPeriod() is the only other writer of
 * this transition and it runs solely on payment/vacate/close flows, so read
 * paths (rooms list, details, reports, overdue screen) would otherwise keep
 * showing stale Pending/Partial — and /api/overdue would miss members whose
 * cycles lapsed without any payment activity. Same rule as deriveTotals():
 * ended + still owed. Reference is clamped to today so a historical lookup
 * can never mark future cycles overdue early.
 */
async function refreshOverdueStatuses({ memberId = null, reference = today(), ownerId = null } = {}) {
  const effective = startOfDay(reference) > today() ? today() : startOfDay(reference);
  const filter = {
    endDate: { $lt: effective },
    pendingAmount: { $gt: 0 },
    status: { $in: ['Pending', 'Partial'] },
  };
  if (ownerId) filter.ownerId = ownerId;
  if (memberId) filter.memberId = memberId;
  const result = await RentPeriod.updateMany(filter, { $set: { status: 'Overdue' } });
  return result.modifiedCount || 0;
}

/** Round to 2dp so money maths never drifts on floats. */
function round2(value) {
  return Math.round((Number(value) || 0) * 100) / 100;
}

/**
 * Total credited to one period. New payments carry an `allocations` ledger that
 * may credit several cycles (a spanning payment clears overdue cycles first);
 * payments without one credit their single `rentPeriodId` in full.
 *
 * Both cases are summed in a single aggregation ($facet), so a recalculation
 * costs one round trip instead of two.
 */
async function paidForPeriod(periodId) {
  const [result] = await Payment.aggregate([
    {
      // Union of both cases, so each facet below starts from its own match
      // exactly as the two separate queries did.
      $match: {
        $or: [
          { 'allocations.rentPeriodId': periodId },
          { rentPeriodId: periodId },
        ],
      },
    },
    {
      $facet: {
        split: [
          { $match: { 'allocations.rentPeriodId': periodId } },
          { $unwind: '$allocations' },
          { $match: { 'allocations.rentPeriodId': periodId } },
          { $group: { _id: null, total: { $sum: '$allocations.amount' } } },
        ],
        legacy: [
          {
            $match: {
              rentPeriodId: periodId,
              $or: [
                { allocations: { $exists: false } },
                { allocations: { $size: 0 } },
              ],
            },
          },
          { $group: { _id: null, total: { $sum: '$amount' } } },
        ],
      },
    },
  ]);
  const splitTotal = result && result.split.length ? result.split[0].total : 0;
  const legacyTotal = result && result.legacy.length ? result.legacy[0].total : 0;
  return round2(splitTotal + legacyTotal);
}

/** Recompute one period from its payment records. */
async function recalcPeriod(periodId, reference = today()) {
  // The period doc and its payment total are independent reads.
  const [period, paid] = await Promise.all([
    RentPeriod.findById(periodId),
    paidForPeriod(periodId),
  ]);
  if (!period) return null;
  const next = deriveTotals(period.rentAmount, paid, period.endDate, reference, period.waivedAmount);
  period.paidAmount = next.paidAmount;
  period.pendingAmount = next.pendingAmount;
  period.status = next.status;
  await period.save();
  return period;
}

/** The member's period that contains `date`, creating cycles when needed. */
async function periodForDate(member, date, reference = today()) {
  await ensurePeriodsForMember(member, reference);
  const anchor = startOfDay(member.rentStartDate);
  const index = cycleIndexFor(anchor, date);
  if (index < 0) return null;
  const { start, end } = cycleAt(anchor, index);
  return RentPeriod.findOne({ memberId: member._id, startDate: start, endDate: end });
}

/** The member's current period: the cycle containing today (or latest started period). */
async function currentPeriodForMember(member, reference = today()) {
  await ensurePeriodsForMember(member, reference);
  const current = await RentPeriod.findOne({
    memberId: member._id,
    startDate: { $lte: reference },
    endDate: { $gte: reference },
  })
    .sort({ startDate: -1 })
    .lean();
  if (current) return current;
  // Never fall back to a future (not-yet-started) advance cycle.
  return RentPeriod.findOne({ memberId: member._id, startDate: { $lte: reference } })
    .sort({ startDate: -1 })
    .lean();
}

/** Distinct rental periods that exist in a room, newest first (room period selector). */
async function roomPeriodOptions(roomId, limit = 24) {
  return RentPeriod.aggregate([
    { $match: { roomId: roomId._id || roomId } },
    { $group: { _id: { startDate: '$startDate', endDate: '$endDate' }, rentAmount: { $sum: '$rentAmount' } } },
    { $sort: { '_id.startDate': -1 } },
    { $limit: limit },
    {
      $project: {
        _id: 0,
        startDate: '$_id.startDate',
        endDate: '$_id.endDate',
        totalRent: '$rentAmount',
      },
    },
  ]);
}

/** Pick a member's period that overlaps a room-level selected range. */
function periodOverlapping(periods, range) {
  if (!range) return null;
  const { start, end } = range;
  return (
    periods.find((p) => startOfDay(p.startDate) <= end && startOfDay(p.endDate) >= start) || null
  );
}

/** Stable member key for a period, whether memberId is populated or raw. */
function periodMemberKey(p) {
  const m = p.memberId;
  if (!m) return p._id ? p._id.toString() : String(p._id);
  if (m._id) return m._id.toString();
  return m.toString();
}

/**
 * Pick one period per member for a date range. Cycles are anchored to each
 * member's own rent start day, so a range can contain a just-ended (paid) cycle
 * *and* a just-started one. Prefer the cycle that is active at `reference` (so
 * a new cycle shows as soon as it starts); fall back to the earliest
 * overlapping period when none contains the reference.
 */
function selectPeriodsByMember(periods, reference) {
  const ref = startOfDay(reference);
  const state = new Map();
  for (const p of periods) {
    const key = periodMemberKey(p);
    const contains = startOfDay(p.startDate) <= ref && startOfDay(p.endDate) >= ref;
    const cur = state.get(key);
    if (!cur) state.set(key, { period: p, contains });
    else if (contains && !cur.contains) state.set(key, { period: p, contains });
  }
  const result = new Map();
  for (const [key, v] of state) result.set(key, v.period);
  return result;
}

/** Roll up member periods into room totals. */
function summarise(members) {
  const totals = members.reduce(
    (acc, m) => {
      acc.rent += m.rent || 0;
      acc.paid += m.paid || 0;
      acc.pending += m.pending || 0;
      return acc;
    },
    { rent: 0, paid: 0, pending: 0 }
  );
  const statuses = new Set(members.map((m) => m.status).filter(Boolean));
  let paymentState = 'None';
  if (statuses.size) {
    const list = [...statuses];
    if (list.includes('Overdue')) paymentState = 'Overdue';
    else if (list.every((s) => s === 'Paid')) paymentState = 'Fully Paid';
    else if (list.every((s) => s === 'Pending')) paymentState = 'Pending';
    else paymentState = 'Partial';
  }
  return {
    memberCount: members.length,
    totalRent: Math.round(totals.rent * 100) / 100,
    totalPaid: Math.round(totals.paid * 100) / 100,
    totalPending: Math.round(totals.pending * 100) / 100,
    paymentState,
  };
}

/**
 * Background maintenance: generate missing rent periods and sweep overdue
 * statuses for every landlord. Safe to run on server startup and from cron.
 */
async function runPeriodMaintenance({ reference = today() } = {}) {
  const landlords = await Landlord.find({}, '_id').lean();
  let created = 0;
  let overdueRefreshed = 0;
  for (const landlord of landlords) {
    const ownerId = landlord._id;
    const generated = await ensurePeriodsForActiveMembers({ ownerId, reference });
    created += generated.created || 0;
    overdueRefreshed += await refreshOverdueStatuses({ ownerId, reference });
  }
  return { landlords: landlords.length, created, overdueRefreshed };
}

module.exports = {
  FUTURE_CYCLES,
  currentPeriodForMember,
  deriveTotals,
  ensurePeriodsForActiveMembers,
  ensurePeriodsForMember,
  generationCeiling,
  periodForDate,
  periodOverlapping,
  planMissingPeriods,
  refreshOverdueStatuses,
  recalcPeriod,
  roomPeriodOptions,
  runPeriodMaintenance,
  selectPeriodsByMember,
  summarise,
};
