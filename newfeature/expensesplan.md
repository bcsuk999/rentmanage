# Expense Tracking (Backend) Plan

## Goal

Let a landlord record money that goes **out** of the business, the same way payments
record money that comes **in**:

- Electricity bill
- Water bill
- Damages
- Other

Each expense carries exactly three user-supplied fields: **expense type**, **remark**, **amount**.
The expense total must also flow into `GET /api/landlord/summary`, and the landlord must be
able to browse expense records just like payment records (`GET /api/payments`).

This plan covers the **backend only**. The Flutter UI is a separate, later phase.

---

## Scope

### In scope (this plan)

- New `Expense` Mongoose model.
- New `expenseService` (create + list + totals).
- New `/api/landlord/expenses` routes (list + create), auth-protected and owner-scoped.
- Populate the existing `expense` field in `/api/landlord/summary`
  (both the "till date" and the `from`/`to` variants).
- Tests for validation, listing and the summary total.
- No database migration needed: MongoDB creates the collection and indexes on first use.

### Out of scope (later)

- Flutter screens for adding/listing expenses.
- Linking an expense to a specific room/member (MVP is portfolio-level).
- Editing/deleting an expense, receipts/attachments, recurring bills.
- Backdating an expense (the server stamps today, exactly like payments).

---

## Existing patterns this feature follows

| Concern | Existing example | File |
| --- | --- | --- |
| Owner scoping | `requireOwnerId(ownerId)` everywhere | `src/utils/owner.js` |
| Model + enum export | `PAYMENT_METHODS`, `ROOM_STATUSES` | `src/models/Payment.js`, `src/models/Room.js` |
| List with filters/pagination | `paymentService.listPayments` | `src/services/paymentService.js` |
| Route style | `wrap` + `sendApiError` | `src/routes/payments.js`, `src/utils/http.js` |
| Validation | `collect`, `oneOf`, `requireText`, `requireAmount` | `src/utils/validate.js` |
| Summary placeholder | `expense: 0` (already in the response) | `src/services/dashboardService.js` |

The summary already returns an `expense` field hard-coded to `0`, with a comment saying
there is no expense model yet. This feature fills that field instead of adding a new one,
so the response shape stays backward compatible.

---

## Data model

New file: `src/models/Expense.js`

```js
'use strict';

const mongoose = require('mongoose');

const EXPENSE_TYPES = ['Electricity', 'Water', 'Damages', 'Other'];

const expenseSchema = new mongoose.Schema(
  {
    // Owning landlord account. Every query is scoped to this.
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
```

### Field rules

| Field | Required | Rules |
| --- | --- | --- |
| `ownerId` | server-set | From the JWT (`req.user._id`); never accepted from the body. |
| `expenseType` | yes | One of `Electricity`, `Water`, `Damages`, `Other`. |
| `remark` | yes | Trimmed, 1-500 characters. |
| `amount` | yes | Number with up to 2 decimals, `1 .. 10000000`. |
| `expenseDate` | server-set | `today()` (India calendar day at UTC midnight), same as `Payment.paymentDate`. |
| `createdAt` / `updatedAt` | automatic | `timestamps: true`. |

---

## API design

New file: `src/routes/expenses.js`, mounted on the landlord router:

```js
// src/routes/landlord.js
router.use('/expenses', expenseRoutes); // -> /api/landlord/expenses
```

### 1. `POST /api/landlord/expenses`

Record one expense.

Request body:

```json
{
  "expenseType": "Electricity",
  "remark": "October EB bill",
  "amount": 1200
}
```

Validation errors return `422` with the standard envelope:

```json
{
  "error": "Remark is required",
  "errors": [{ "field": "Remark", "message": "Remark is required" }]
}
```

Success `201`:

```json
{
  "expense": {
    "_id": "665f...",
    "expenseType": "Electricity",
    "remark": "October EB bill",
    "amount": 1200,
    "expenseDate": "2026-12-15T00:00:00.000Z",
    "createdAt": "2026-12-15T09:31:00.000Z"
  },
  "message": "Expense recorded."
}
```

`ownerId` is never returned.

### 2. `GET /api/landlord/expenses`

Mirrors `GET /api/payments`: filterable, newest first, paginated.

Query params:

| Param | Meaning |
| --- | --- |
| `expenseType` | Exact type (`Electricity`, `Water`, `Damages`, `Other`). Ignored when unknown. |
| `q` | Free-text search over `remark` and `expenseType` (case-insensitive, matched literally). |
| `from` | `YYYY-MM-DD`, inclusive start of `expenseDate`. |
| `to` | `YYYY-MM-DD`, inclusive end of `expenseDate`. |
| `page` | Default `1`. |
| `limit` | Default `50`, clamped to `10..200`. |

Response:

```json
{
  "rows": [
    {
      "_id": "665f...",
      "expenseType": "Water",
      "remark": "Tanker refill",
      "amount": 800,
      "expenseDate": "2026-12-14T00:00:00.000Z",
      "createdAt": "2026-12-14T08:10:00.000Z"
    }
  ],
  "total": 1,
  "page": 1,
  "limit": 50,
  "pages": 1,
  "totalAmount": 800,
  "types": ["Electricity", "Water", "Damages", "Other"]
}
```

`totalAmount` is the sum of `amount` for the **whole filtered set**, not just the current page
(same as `listPayments`).

---

## Service layer

New file: `src/services/expenseService.js`

```js
'use strict';

const Expense = require('../models/Expense');
const { EXPENSE_TYPES } = require('../models/Expense');
const { collect, oneOf, requireAmount, requireText, ValidationError } = require('../utils/validate');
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

/** Public payload: never spread the raw document (it would leak ownerId). */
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

async function listExpenses(filters = {}, ownerId) {
  const owner = requireOwnerId(ownerId);
  const query = { ownerId: owner };

  const type = String(filters.expenseType || '').trim();
  if (type && EXPENSE_TYPES.includes(type)) query.expenseType = type;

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
    totalAmount: sumRows.length ? Math.round(sumRows[0].total * 100) / 100 : 0,
  };
}

module.exports = { addExpense, listExpenses };
```

Notes:

- `dateFilter` mirrors the private helper in `paymentService.js`. Keeping a local copy avoids
  touching the payment module; it can be promoted to `src/utils/dates.js` later if a third
  caller appears.
- `expenseDate` is stamped by the server (`today()`), exactly like `paymentDate` -
  clients cannot backdate it. If backdating is ever needed, accept an optional
  `expenseDate` in the body and validate it here.
- `requireAmount` already caps the value at `10000000`; `parseAmount` accepts
  whole rupees or up to 2 decimals.

---

## Route layer

New file: `src/routes/expenses.js`

```js
'use strict';

const express = require('express');
const expenseService = require('../services/expenseService');
const { EXPENSE_TYPES } = require('../models/Expense');
const { sendApiError, wrap } = require('../utils/http');

const router = express.Router();

/** All expense records with filters.
 *  Query: ?expenseType=&from=&to=&page=&limit= */
router.get(
  '/',
  wrap(async (req, res) => {
    try {
      const result = await expenseService.listExpenses(
        {
          expenseType: String(req.query.expenseType || '').trim(),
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
```

---

## Summary integration

`/api/landlord/summary` is served by `dashboardService.summary()` and already has an
`expense` field. Two code paths need the real total.

### 1. `tillDateSummary` (`src/services/dashboardService.js`, around line 294)

Add `Expense` to the imports:

```js
const Expense = require('../models/Expense');
```

Add an expense query to the existing `Promise.all` (no `roomId` filter - expenses are
portfolio-level, not tied to rooms):

```js
Expense.find({ ownerId: owner, expenseDate: { $lte: now } }).select('amount').lean(),
```

Replace the placeholder:

```js
// was: expense: 0,
expense: sum(expenses, (e) => e.amount),
```

### 2. Range `summary` (`src/services/dashboardService.js`, around line 363)

Add the expense query to that `Promise.all`, bounded by the reported period like
`paymentsInRange` (unlike `overdue`, which is measured against today):

```js
Expense.find({
  ownerId: owner,
  expenseDate: { $gte: range.from, $lte: range.to },
})
  .select('amount')
  .lean(),
```

Replace the placeholder and its now-stale comment:

```js
// was: expense: 0,
expense: sum(expensesInRange, (e) => e.amount),
```

### Semantics

- `expense` is total money spent: till today for the no-range call, inside `from..to` otherwise.
- `expense` is **cash out** and is deliberately not part of the rent invariant
  `totalRent = collected + due + overdue`. It sits beside the rent figures.
- Optional follow-up (not required): add `netIncome: round2(collected - expense)` and
  `netCashInRange: round2(receivedInRange - expense)` for the dashboard. Extra JSON fields
  are backward compatible, but keep the MVP to `expense` unless the UI asks for them.

---

## Router wiring

`src/routes/landlord.js`:

```js
const expenseRoutes = require('./expenses'); // with the other route imports
...
router.use('/expenses', expenseRoutes);      // /api/landlord/expenses
```

No `.env` changes. No scheduler changes.

---

## Validation and error handling

- All three fields are validated together via `collect`, so the client gets every error in one
  `422` instead of one at a time.
- Unknown `expenseType` in a **list filter** is ignored (like an unknown `paymentMethod`).
  Unknown `expenseType` on **create** is a `422`.
- Bad date filters (`from`/`to`) return `422`, never a Mongoose `CastError` `500`.
- `amount` above `10000000` or below `1` returns `422`.
- Route handlers use `wrap` + `sendApiError`, matching the rest of the API.

---

## Security / ownership

- `/api/landlord/expenses` is mounted behind `requireAuth`.
- `ownerId` always comes from `req.user._id`; it is never read from the request body/query.
- Every read and write query includes `ownerId`, so one landlord can never see or change
  another landlord's expenses.
- Responses never include `ownerId`.

---

## Files changed

| File | Change |
| --- | --- |
| `src/models/Expense.js` | **New** - schema, enum, indexes. |
| `src/services/expenseService.js` | **New** - validation, create, list, totals. |
| `src/routes/expenses.js` | **New** - `GET /` and `POST /`. |
| `src/services/dashboardService.js` | Import `Expense`; fill `expense` in both summary paths. |
| `src/config/db.js` | Register `Expense` so its indexes sync on boot. |
| `src/routes/landlord.js` | Mount the expense router at `/expenses` (under `/api/landlord`). |
| `test/expense.test.js` | **New** - unit tests (mocked models, no DB). |
| `newfeature/expensesplan.md` | This plan. |

---

## Test plan

Tests use `node:test` with mocked Mongoose methods, matching `test/paymentDate.test.js`
(no database required).

`test/expense.test.js`:

1. **Create - valid** - mock `Expense.create`; assert `ownerId` is the caller's, `expenseDate`
   is `today()`, and the response payload has no `ownerId`.
2. **Create - invalid type** - `expenseType: 'Rent'` throws `ValidationError` (422).
3. **Create - missing remark** - blank remark throws `ValidationError`.
4. **Create - bad amount** - `0`, `-5`, `'abc'` and `10000001` each throw `ValidationError`.
5. **List - filters** - mock `find/countDocuments/aggregate`; assert `expenseType`, `from`/`to`
   land in the query and `page`/`limit` clamp correctly.
6. **List - totals** - `totalAmount` comes from the aggregate, not the page rows.
7. **List - bad date** - `from: 'nope'` throws `ValidationError` instead of casting.
8. **Summary** - mock `Expense.find` and assert `dashboardService.summary()` puts the expense
   sum in `expense` (till-date path and ranged path).

Verification commands:

```bash
npm test
npm run lint
```

---

## Edge cases

- No expenses yet: `expense: 0` in the summary (same value as today) and `totalAmount: 0`.
- An expense recorded after a rent cycle closes still counts in the summary - it is not tied
  to a rent period.
- Expenses on the report's first/last day are included (`$gte` / `$lte` on UTC-midnight dates).
- Huge `limit` is clamped to 200; tiny `limit` to 10; `page` below 1 to 1.
- A landlord with no rooms can still record and see expenses, and the summary still totals
  them (the expense query must not be gated on `roomIds.length`).

---

## Implementation order

1. Add `src/models/Expense.js`.
2. Add `src/services/expenseService.js`.
3. Add `src/routes/expenses.js` and mount it on the landlord router (`/api/landlord/expenses`).
4. Register `Expense` in `syncIndexes()` (`src/config/db.js`).
5. Integrate the expense total into `dashboardService` (both summary paths).
6. Add `test/expense.test.js`.
7. Run `npm test` and `npm run lint`, then smoke-test with curl:

```bash
curl -X POST http://localhost:3000/api/landlord/expenses \
  -H "Authorization: Bearer <token>" -H "Content-Type: application/json" \
  -d '{"expenseType":"Electricity","remark":"October EB bill","amount":1200}'

curl "http://localhost:3000/api/landlord/expenses?expenseType=Electricity&page=1" \
  -H "Authorization: Bearer <token>"

curl http://localhost:3000/api/landlord/summary -H "Authorization: Bearer <token>"
```

---

## Checklist

### Planning
- [x] `newfeature/` folder exists
- [x] `newfeature/expensesplan.md` written
- [x] Existing payment/summary patterns reviewed

### Backend
- [x] `src/models/Expense.js` added (types, fields, indexes)
- [x] `src/services/expenseService.js` added (`addExpense`, `listExpenses`)
- [x] `src/routes/expenses.js` added (`GET /`, `POST /`)
- [x] `/api/landlord/expenses` mounted with `requireAuth` on the landlord router
- [x] `Expense` registered in `syncIndexes()` (`src/config/db.js`)
- [x] `expense` filled in `tillDateSummary`
- [x] `expense` filled in ranged `summary`
- [x] Stale "no expense model yet" comment removed

### Validation / security
- [x] Required fields: expense type, remark, amount
- [x] Amount range enforced (`1..10000000`)
- [x] Invalid date filters return `422`
- [x] `ownerId` always from JWT, never from body
- [x] Responses omit `ownerId`

### Tests / verification
- [x] `test/expense.test.js` added
- [x] `npm test` passing (26 tests)
- [x] `npm run lint` clean
- [ ] Manual curl smoke test for create, list and summary

### Later (out of scope for this plan)
- [ ] Flutter expense screens (add + list)
- [ ] Edit/delete an expense
- [ ] Optional room/member link
- [ ] Receipt image upload
- [ ] `netIncome` / `netCashInRange` in the summary
