# Multi-Property Support Plan

## Goal

Let one landlord account manage **more than one property** (building / hostel / apartment), and make
every screen show data for **one selected property**:

- The home page header currently shows the title `Dashboard`. It becomes the **selected property
  name** with a dropdown to switch property.
- Every list, summary, payment, expense, overdue and search result is scoped to the selected property.
- The header offers an **Add Property** action (also an item at the bottom of the dropdown).
- Existing data is moved into an automatically created **"Main Property"** by a one-time migration
  script, so nothing is lost and the upgrade is invisible to the user.

Old app versions that do not know about properties must keep working unchanged.

---

## Product rules (final)

- Every landlord always has **at least one** property. The header is never empty.
- **Exactly one property is selected at a time.** There is no "All properties" view in the app
  (the API still supports "no filter" for old clients and exports).
- The selected property is remembered on the device and restored on the next launch.
- Room numbers are unique **per property**: "101" can exist in two different properties.
- Expenses belong to a property (they have no room to derive it from).
- Members, rent periods and payments get their property **through their room**, so moving a room to
  another property moves its whole history automatically.
- Old data goes to `Main Property` (`isDefault: true`). The landlord can later create more
  properties and move rooms out of it.
- A landlord can have at most **20 properties** (a small abuse guard; easy to change).

---

## Scope

### In scope

- New `Property` Mongoose model + `propertyService`.
- `propertyId` on `Room` (source of truth) and `Expense`.
- New `/api/properties` routes: list, create, update, delete.
- Property scoping (`?propertyId=` or `X-Property-Id`) on the landlord dashboard, rooms, members,
  payments, overdue and expenses endpoints.
- Room creation/move with property validation; per-property room-number uniqueness.
- One-time migration script: create `Main Property` per landlord and move all existing rooms and
  expenses into it.
- Flutter header dropdown + Add Property flow + persisted selection + property-scoped API client.
- Tests for property CRUD, scoping, default fallback and migration idempotency.

### Out of scope (later)

- Property-level photos, address maps, rent settings, per-property staff/roles.
- Combined "All properties" dashboard in the app (API supports it, UI does not show it).
- Merging/deleting a property that still has data (it is blocked; move rooms first).
- Moving an expense between properties after it is recorded.
- Per-property invoice numbering / branding.

---

## Existing patterns this feature follows

| Concern | Existing example | File |
| --- | --- | --- |
| Owner scoping | `requireOwnerId(ownerId)` everywhere | `src/utils/owner.js` |
| Lowercase lookup key | `Room.roomNumberKey` + pre-validate hook | `src/models/Room.js` |
| Compound indexes | `{ ownerId, roomNumberKey }` unique | `src/models/Room.js` |
| Route style | `wrap` + `sendApiError` | `src/routes/rooms.js`, `src/utils/http.js` |
| Validation | `collect`, `requireText`, `optionalText`, `oneOf` | `src/utils/validate.js` |
| List + filters | `dashboardService.listRooms` | `src/services/dashboardService.js` |
| Summary totals | `dashboardService.summary` | `src/services/dashboardService.js` |
| Index sync on boot | `syncIndexes()` model list | `src/config/db.js` |
| One-time scripts | `scripts/seed.js`, `scripts/cron.js` | `scripts/` |
| API client headers | `ApiClient._headers` | `mobile/lib/api.dart` |
| Persisted state | `SessionCache` (secure storage + prefs) | `mobile/lib/session_cache.dart` |
| Header title switch | `_tabAppBar` -> `'Dashboard'` | `mobile/lib/home_page.dart` |

---

## Architecture

Today everything is scoped by the landlord:

```
Landlord
 ├─ Room ── Member ── RentPeriod ── Payment
 └─ Expense (no room)
```

After this feature a property sits between the landlord and the data:

```
Landlord
 └─ Property
     ├─ Room ── Member ── RentPeriod ── Payment
     └─ Expense
```

`Room.propertyId` is the **single source of truth**. Queries for members, periods and payments
already go through room ids, so they need no schema change and can never disagree with the room's
property. `Expense` gets `propertyId` directly because it has no room.

---

## Data model

### 1. New model: `src/models/Property.js`

```js
'use strict';

const mongoose = require('mongoose');

const MAX_PROPERTIES = 20;

const propertySchema = new mongoose.Schema(
  {
    // Owning landlord account. Every query is scoped to this.
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      required: true,
      index: true,
    },
    name: {
      type: String,
      required: [true, 'Property name is required'],
      trim: true,
      maxlength: 80,
    },
    // Lower-cased copy of name, same pattern as Room.roomNumberKey.
    nameKey: { type: String, trim: true, lowercase: true },
    address: { type: String, trim: true, maxlength: 300 },
    // True for the property the one-time migration created. Old app versions
    // that send no property id create rooms/expenses here.
    isDefault: { type: Boolean, default: false },
  },
  { timestamps: true }
);

// Property names are unique per landlord.
propertySchema.index({ ownerId: 1, nameKey: 1 }, { unique: true });

/** Keep nameKey in sync with name on every write. */
propertySchema.pre('validate', function syncNameKey() {
  if (this.name !== undefined) {
    this.nameKey = String(this.name).trim().toLowerCase();
  }
});

module.exports = mongoose.model('Property', propertySchema);
module.exports.MAX_PROPERTIES = MAX_PROPERTIES;
```

### 2. `Room` changes (`src/models/Room.js`)

```js
propertyId: {
  type: mongoose.Schema.Types.ObjectId,
  ref: 'Property',
  required: true,
  index: true,
},
```

Indexes change from:

```js
roomSchema.index({ ownerId: 1, roomNumberKey: 1 }, { unique: true });
roomSchema.index({ ownerId: 1, status: 1, roomNumberKey: 1 });
```

to:

```js
// Room numbers are unique per property (two properties may both have "101").
roomSchema.index({ ownerId: 1, propertyId: 1, roomNumberKey: 1 }, { unique: true });
// Serves the room list: status filter + roomNumber sort, scoped per property.
roomSchema.index({ ownerId: 1, propertyId: 1, status: 1, roomNumberKey: 1 });
```

### 3. `Expense` changes (`src/models/Expense.js`)

```js
propertyId: {
  type: mongoose.Schema.Types.ObjectId,
  ref: 'Property',
  required: true,
  index: true,
},
```

Indexes become:

```js
expenseSchema.index({ ownerId: 1, propertyId: 1, expenseDate: -1 });
expenseSchema.index({ ownerId: 1, propertyId: 1, expenseType: 1, expenseDate: -1 });
```

### 4. Member / RentPeriod / Payment - no schema change

They already carry `roomId`. Every read path starts from the property's rooms, so filtering rooms is
enough. Copying `propertyId` onto each document would need cascade updates whenever a room moves and
could go stale; deriving it cannot.

### Field rules

| Model | Field | Required | Rules |
| --- | --- | --- | --- |
| Property | `ownerId` | server-set | From the JWT; never accepted from the body. |
| Property | `name` | yes | Trimmed, 1-80 chars, unique per landlord (case-insensitive). |
| Property | `address` | no | Trimmed, max 300 chars. |
| Property | `isDefault` | server-set | Exactly one default per landlord. |
| Room | `propertyId` | yes (after migration) | Must belong to the caller. |
| Expense | `propertyId` | yes (after migration) | Must belong to the caller. |

---

## API design

### Property endpoints

New file: `src/routes/properties.js`, mounted in `server.js`:

```js
app.use('/api/properties', requireAuth, propertyRoutes);
```

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/properties` | Header dropdown list with counts. |
| `POST` | `/api/properties` | Add a property. |
| `PATCH` | `/api/properties/:id` | Rename / edit address. |
| `DELETE` | `/api/properties/:id` | Delete an empty property only. |

#### `GET /api/properties`

Response `200`:

```json
{
  "properties": [
    {
      "_id": "665f1a...",
      "name": "Main Property",
      "address": "12 MG Road",
      "isDefault": true,
      "roomCount": 12,
      "memberCount": 18
    },
    {
      "_id": "665f2b...",
      "name": "Green Villa",
      "address": "",
      "isDefault": false,
      "roomCount": 4,
      "memberCount": 6
    }
  ]
}
```

Sorted by `isDefault` desc, then `createdAt` asc. Counts are cheap aggregations over `Room` and
`Member` (`$group` by `propertyId`), not per-property queries. `ownerId` is never returned.

#### `POST /api/properties`

Body:

```json
{ "name": "Green Villa", "address": "5 Park Street" }
```

- `422` when the name is blank, too long, duplicated, or the landlord already has 20 properties.
- `201`:

```json
{
  "property": { "_id": "665f2b...", "name": "Green Villa", "address": "5 Park Street", "isDefault": false },
  "message": "Property \"Green Villa\" added."
}
```

#### `PATCH /api/properties/:id`

Body `{ name?, address? }`. Same validation. `404` when the property is not the caller's.

#### `DELETE /api/properties/:id`

- `409` when the property still has rooms or expenses:
  `"This property still has 12 room(s). Move or delete them first."`
- The default property cannot be deleted (`409`): old clients rely on it.
- `200` `{ ok: true, message: 'Property "Green Villa" deleted.' }`.

### Property scoping on existing endpoints

New middleware: `src/middleware/property.js`.

```js
'use strict';

const mongoose = require('mongoose');
const Property = require('../models/Property');

/**
 * Resolves ?propertyId= (or the X-Property-Id header) for the signed-in
 * landlord. Absent -> req.propertyId = null, meaning "all properties"
 * (backward compatible with old app versions). Invalid or foreign ids are
 * refused instead of silently returning another landlord's data.
 */
async function resolveProperty(req, res, next) {
  try {
    const raw = String(req.query.propertyId || req.headers['x-property-id'] || '').trim();
    req.propertyId = null;
    req.property = null;
    if (!raw) return next();
    if (!mongoose.isValidObjectId(raw)) {
      return res.status(422).json({ error: 'Invalid property id.' });
    }
    const property = await Property.findOne({ _id: raw, ownerId: req.user._id }).lean();
    if (!property) return res.status(404).json({ error: 'Property not found.' });
    req.propertyId = property._id;
    req.property = property;
    return next();
  } catch (err) {
    return next(err);
  }
}

module.exports = { resolveProperty };
```

Applied to the landlords, rooms, members, payments, overdue and expenses routers **after**
`requireAuth`.

Semantics:

- **Read without a property id** -> all properties (old app keeps seeing everything).
- **Write without a property id** (old app creates a room/expense) -> the landlord's
  `isDefault` property, resolved server-side.
- **Read/write with an id** -> only that property, after ownership validation.

### Affected endpoints

| Endpoint | Change |
| --- | --- |
| `GET /api/landlord/rooms` | Filter rooms by `req.propertyId`. |
| `GET /api/landlord/search` | Filter rooms by `req.propertyId`. |
| `GET /api/landlord/summary` | Filter rooms **and** expenses by `req.propertyId`. |
| `GET /api/landlord/room/:id` | No change (id is already owner-scoped). |
| `GET /api/landlord/member/:id` | No change (id is already owner-scoped). |
| `POST /api/rooms` | Accept `propertyId` in the body; fall back to header id, then default property. |
| `PATCH /api/rooms/:id` | Allow `propertyId` to move a room (validate uniqueness in the target). |
| `GET /api/members` | Filter members and the room dropdown by `req.propertyId`. |
| `GET /api/members/vacated` | Filter by `req.propertyId`. |
| `GET /api/payments` | Filter payments and the room/member dropdowns by `req.propertyId`. |
| `GET /api/overdue` | Filter overdue periods by the property's room ids. |
| `GET/POST /api/landlord/expenses` | Direct `propertyId` filter / assignment. |
| `GET /api/properties` | New. |
| `POST/PATCH/DELETE /api/properties` | New. |

Example:

```
GET /api/landlord/rooms?propertyId=665f2b...
X-Property-Id: 665f2b...
```

Both forms are equivalent; the header form lets every request from the app be scoped without
touching each URL.

---

## Service layer

### New: `src/services/propertyService.js`

```js
'use strict';

const mongoose = require('mongoose');
const Property = require('../models/Property');
const { MAX_PROPERTIES } = require('../models/Property');
const Room = require('../models/Room');
const Expense = require('../models/Expense');
const { requireOwnerId } = require('../utils/owner');
const { ValidationError, collect, optionalText, requireText } = require('../utils/validate');

const DEFAULT_PROPERTY_NAME = 'Main Property';

function publicProperty(doc, counts = {}) {
  return {
    _id: doc._id,
    name: doc.name,
    address: doc.address || '',
    isDefault: Boolean(doc.isDefault),
    roomCount: counts.roomCount || 0,
    memberCount: counts.memberCount || 0,
  };
}

async function listProperties(ownerId) { /* find + $group counts + map publicProperty */ }

async function createProperty({ name, address }, ownerId) {
  const owner = requireOwnerId(ownerId);
  const count = await Property.countDocuments({ ownerId: owner });
  if (count >= MAX_PROPERTIES) {
    throw new ValidationError([{ field: 'name', message: `You can have at most ${MAX_PROPERTIES} properties` }]);
  }
  const data = collect((ok) => ({
    name: requireText(name, 'Property name', { max: 80 }),
    address: ok(() => optionalText(address, 'Address', { max: 300 })),
  }));
  // duplicate nameKey -> 11000 -> same "already exists" 422 as rooms
  return Property.create({ ownerId: owner, ...data });
}

async function updateProperty(id, body, ownerId) { /* findOne({_id, ownerId}) + save */ }

async function deleteProperty(id, ownerId) {
  // 409 if rooms or expenses exist, 409 if isDefault
}

/**
 * The property a write belongs to when the client sent none:
 * the default one, or the first one, or a fresh "Main Property".
 * This keeps old app versions working after the upgrade.
 */
async function defaultProperty(ownerId) {
  const owner = requireOwnerId(ownerId);
  return await Property.findOne({ ownerId: owner, isDefault: true })
    || await Property.findOne({ ownerId: owner }).sort({ createdAt: 1 })
    || await Property.create({ ownerId: owner, name: DEFAULT_PROPERTY_NAME, isDefault: true });
}

/** Validate an explicit id, or fall back to the default property. */
async function resolvePropertyId(propertyId, ownerId) {
  if (!propertyId) return (await defaultProperty(ownerId))._id;
  if (!mongoose.isValidObjectId(propertyId)) {
    throw new ValidationError([{ field: 'propertyId', message: 'Invalid property' }]);
  }
  const property = await Property.findOne({ _id: propertyId, ownerId: requireOwnerId(ownerId) });
  if (!property) throw new ValidationError([{ field: 'propertyId', message: 'Property not found' }]);
  return property._id;
}

module.exports = { DEFAULT_PROPERTY_NAME, createProperty, defaultProperty, deleteProperty, listProperties, resolvePropertyId, updateProperty };
```

### `dashboardService` (`src/services/dashboardService.js`)

Add an optional `propertyId` to each entry point and apply it to the room/expense queries:

```js
async function listRooms({ status = 'All', paymentState = 'All', ownerId = null, propertyId = null } = {}) {
  const owner = requireOwnerId(ownerId);
  const propertyFilter = propertyId ? { propertyId } : {};
  ...
  const rooms = await Room.find({ ownerId: owner, ...propertyFilter }).sort({ roomNumber: 1 }).lean();
  // members/periods/payments are already filtered through roomIds
}
```

Same pattern in:

- `tillDateSummary({ owner, propertyId })`
  - `Room.find({ ownerId: owner, ...propertyFilter })`
  - `Expense.find({ ownerId: owner, ...propertyFilter, expenseDate: { $lte: now } })`
- `summary({ from, to, ownerId, propertyId })`
  - same two filters inside the existing `Promise.all`.
- `search({ ..., ownerId, propertyId })`
  - `Room.find({ ownerId: owner, ...propertyFilter })`; members are fetched by `roomIds`.

No other change: once the room list is property-scoped, every downstream query (members, periods,
payments, lapsed cycles) is scoped automatically.

### `roomService` (`src/services/roomService.js`)

```js
function findRoomByNumber(roomNumber, ownerId, propertyId) {
  return Room.findOne({
    ownerId: requireOwnerId(ownerId),
    propertyId,
    roomNumberKey: String(roomNumber).trim().toLowerCase(),
  });
}

async function createRoom(body, ownerId, propertyId = null) {
  const owner = requireOwnerId(ownerId);
  const property = await propertyService.resolvePropertyId(propertyId || body.propertyId, owner);
  ...
  return Room.create({ ...data, ownerId: owner, propertyId: property });
}
```

- The duplicate error message becomes `'This room number already exists in this property'`.
- `updateRoom` may change `propertyId` (move room). When it does:
  - validate the target property,
  - re-check `findRoomByNumber(room.roomNumber, owner, targetProperty)`,
  - keep `roomId` unchanged so members/periods/payments follow the room.
- `roomDetail` needs no property filter (the room id is already owner-scoped).

### `expenseService` (`src/services/expenseService.js`)

```js
async function addExpense({ expenseType, remark, amount, ownerId, propertyId }) {
  const property = await propertyService.resolvePropertyId(propertyId, ownerId);
  ...
  Expense.create({ ownerId: owner, propertyId: property, ... });
}

async function listExpenses(filters = {}, ownerId, propertyId = null) {
  const query = { ownerId: owner, ...(propertyId ? { propertyId } : {}) };
  ...
}
```

### Other services/routes

- `overdueService.overdueReport(ownerId, propertyId)`:
  - first `const roomIds = propertyId ? (await Room.find({ ownerId, propertyId }).select('_id').lean()).map(r => r._id) : null;`
  - add `...(roomIds ? { roomId: { $in: roomIds } } : {})` to the `RentPeriod.find`.
- `src/routes/payments.js`: room and member dropdown queries get `...(req.propertyId ? { propertyId: req.propertyId } : {})`
  (rooms directly, members through the property's rooms).
- `src/routes/members.js`: same for the rooms dropdown and `searchMembers`.
- `src/routes/landlord.js`: pass `req.propertyId` into `listRooms`, `search`, `summary`.
- `src/routes/rooms.js`: pass `req.propertyId` into `createRoom` / `updateRoom`.
- `src/routes/expenses.js`: pass `req.propertyId` on list and create.
- `landlordService.ensureLandlordFromEnv`: after creating/finding a landlord, ensure
  `defaultProperty(landlord._id)` exists (same for `scripts/seed.js`).
- Cron (`runPeriodMaintenance`) needs no change: it already runs per landlord and covers all rooms.

---

## One-time migration (Main Property)

The user asked for a **script** that automatically creates `Main Property` and moves all existing
data into it. It runs once, but is written to be idempotent so a re-run is harmless.

### `scripts/migrateProperties.js`

```js
'use strict';

/**
 * One-time migration: gives every landlord a "Main Property" and moves all
 * existing rooms and expenses into it.
 *
 * Usage:
 *   npm run migrate:properties
 *   npm run migrate:properties -- --dry-run
 *   npm run migrate:properties -- --property-name "My Hostel"
 *
 * Idempotent: documents that already have a property are skipped, so running
 * it twice moves nothing the second time. Members, rent periods and payments
 * are not touched: they follow their room.
 */
require('../src/config/timezone');
require('dotenv').config();

const mongoose = require('mongoose');
const connectDb = require('../src/config/db');
const Landlord = require('../src/models/Landlord');
const Property = require('../src/models/Property');
const Room = require('../src/models/Room');
const Expense = require('../src/models/Expense');

const DRY_RUN = process.argv.includes('--dry-run');
const nameIndex = process.argv.indexOf('--property-name');
const PROPERTY_NAME = (nameIndex !== -1 && process.argv[nameIndex + 1]
  ? String(process.argv[nameIndex + 1]).trim()
  : 'Main Property').slice(0, 80);

const totals = { landlords: 0, propertiesCreated: 0, roomsMoved: 0, expensesMoved: 0 };

async function migrateLandlord(landlord) {
  // { propertyId: null } matches both missing and explicitly null values.
  const roomFilter = { ownerId: landlord._id, propertyId: null };
  const expenseFilter = { ownerId: landlord._id, propertyId: null };

  const [pendingRooms, pendingExpenses] = await Promise.all([
    Room.countDocuments(roomFilter),
    Expense.countDocuments(expenseFilter),
  ]);

  let property = await Property.findOne({ ownerId: landlord._id, isDefault: true })
    || await Property.findOne({ ownerId: landlord._id }).sort({ createdAt: 1 });

  if (!property) {
    if (DRY_RUN) {
      console.log(`[dry-run] ${landlord.mobile}: would create "${PROPERTY_NAME}" ` +
        `and move ${pendingRooms} room(s), ${pendingExpenses} expense(s)`);
    } else {
      property = await Property.create({
        ownerId: landlord._id,
        name: PROPERTY_NAME,
        isDefault: true,
      });
      console.log(`[created] ${landlord.mobile}: property "${PROPERTY_NAME}"`);
    }
    totals.propertiesCreated += 1;
  } else {
    console.log(`[reuse]   ${landlord.mobile}: property "${property.name}"`);
  }

  totals.landlords += 1;
  if (DRY_RUN || !property || !property._id) {
    totals.roomsMoved += pendingRooms;
    totals.expensesMoved += pendingExpenses;
    return;
  }

  const rooms = await Room.updateMany(roomFilter, { $set: { propertyId: property._id } });
  const expenses = await Expense.updateMany(expenseFilter, { $set: { propertyId: property._id } });
  totals.roomsMoved += rooms.modifiedCount;
  totals.expensesMoved += expenses.modifiedCount;
  console.log(`[moved]   ${landlord.mobile}: ${rooms.modifiedCount} room(s), ${expenses.modifiedCount} expense(s)`);
}

async function main() {
  await connectDb();
  const landlords = await Landlord.find({}).sort({ createdAt: 1 }).lean();
  for (const landlord of landlords) {
    await migrateLandlord(landlord);
  }
  console.log(
    `${DRY_RUN ? '[dry-run] ' : ''}Done: ${totals.landlords} landlord(s), ` +
    `${totals.propertiesCreated} propert${totals.propertiesCreated === 1 ? 'y' : 'ies'} created, ` +
    `${totals.roomsMoved} room(s), ${totals.expensesMoved} expense(s) moved.`
  );
}

main()
  .then(() => mongoose.disconnect())
  .catch(async (err) => {
    console.error('Migration failed:', err.message);
    await mongoose.disconnect();
    process.exit(1);
  });
```

`package.json`:

```json
"migrate:properties": "node scripts/migrateProperties.js"
```

### Behaviour

1. For each landlord: reuse an existing default property, else their earliest property, else create
   `Main Property` with `isDefault: true`.
2. `Room.updateMany({ ownerId, propertyId: null }, { $set: { propertyId } })`.
3. `Expense.updateMany({ ownerId, propertyId: null }, { $set: { propertyId } })`.
4. Print per-landlord counts and a final total.

### Safety notes

- **Nothing is deleted** - only `$set` on documents that have no property.
- **Idempotent** - a second run finds 0 documents and reuses the same property.
- **Dry run first** - `--dry-run` prints exactly what would move.
- **No duplicates** - each landlord gets exactly one `Main Property`.
- **Members / periods / payments** need no migration: their room now belongs to a property.

### Deploy order

1. Deploy the backend with `propertyId` **optional** in `Room`/`Expense` schemas plus the new
   endpoints and middleware. Old app keeps working: reads see everything, writes go to the default
   property (which `defaultProperty()` creates on demand).
2. Run `npm run migrate:properties -- --dry-run` against production.
3. Run `npm run migrate:properties`.
4. Verify: `GET /api/properties` shows `Main Property` with the expected `roomCount`.
5. In a later release, flip `propertyId` to `required: true` in both schemas.
6. Ship the Flutter update with the header dropdown.

### Splitting old data later

After migration, the landlord creates new properties in the header and moves rooms out of
`Main Property` (room edit screen -> `PATCH /api/rooms/:id { propertyId }`). Because members, rent
periods and payments hang off `roomId`, all of their history moves with the room.

---

## Flutter app

### 1. API client (`mobile/lib/api.dart`)

```dart
class ApiClient {
  ApiClient(this.baseUrl);

  final String baseUrl;
  String? token;
  String? propertyId; // selected property; null = all (old behaviour)

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
    if (propertyId != null) 'X-Property-Id': propertyId!,
  };
}
```

New methods:

```dart
Future<List<Property>> fetchProperties();
Future<Property> createProperty({required String name, String? address});
Future<Property> updateProperty(String id, {String? name, String? address});
Future<void> deleteProperty(String id);
```

`Property` model: `id`, `name`, `address`, `isDefault`, `roomCount`, `memberCount`.

### 2. Persisted selection (`mobile/lib/session_cache.dart`)

```dart
static const _propertyKey = 'selected_property_id';

static Future<String?> loadSelectedPropertyId() async { ... }
static Future<void> saveSelectedPropertyId(String? id) async { ... }
```

The rooms cache must be **property-scoped** (or cleared on switch), otherwise switching property
would briefly show the previous property's rooms:

```dart
static String _roomsKeyFor(String? propertyId) =>
    propertyId == null ? 'rooms_cache_json' : 'rooms_cache_json_$propertyId';
```

`loadRooms(propertyId)` / `saveRooms(propertyId, rooms)` take the selected id.

### 3. Header dropdown (`mobile/lib/home_page.dart`)

Current code (around line 808):

```dart
title: Text(switch (tab) {
  1 => 'Overdue',
  2 => 'Account',
  _ => 'Dashboard',
}, ...),
```

Becomes, for tab 0, a dropdown widget:

```dart
title: tab == 0
    ? _PropertySelector(
        properties: _properties,
        selectedId: _selectedPropertyId,
        onSelected: _selectProperty,
        onAdd: _openAddPropertySheet,
      )
    : Text(tab == 1 ? 'Overdue' : 'Account', ...),
```

New state in `_HomePageState`:

```dart
List<Property> _properties = const [];
String? _selectedPropertyId;

Future<void> _loadProperties() async {
  final list = await widget.api.fetchProperties();
  final saved = await SessionCache.loadSelectedPropertyId();
  final id = list.any((p) => p.id == saved) ? saved : list.first.id;
  setState(() {
    _properties = list;
    _selectedPropertyId = id;
  });
  widget.api.propertyId = id;
  await SessionCache.saveSelectedPropertyId(id);
}

Future<void> _selectProperty(String id) async {
  if (id == _selectedPropertyId) return;
  setState(() {
    _selectedPropertyId = id;
    _rooms = null;
    _summary = null;
  });
  widget.api.propertyId = id;
  await SessionCache.saveSelectedPropertyId(id);
  await SessionCache.clearDataCache(); // or property-scoped cache
  await _refresh();
}
```

- `_loadProperties()` runs before the first rooms/summary fetch in `initState`.
- The dropdown lists every property with a check mark on the selected one, and an
  **Add Property** item at the bottom.
- `_openAddPropertySheet()` shows a small dialog with `name` (required) and `address` (optional),
  calls `api.createProperty`, reloads the list, selects the new property and refreshes.
- Switching property refreshes the rooms tab, overdue tab and summary (same pattern as the
  existing pull-to-refresh).

### 4. Other screens

No per-screen changes needed: `ApiClient.propertyId` is attached to every request, so the expense
page, payment history, member list and overdue page are scoped automatically. The pages that build
their own room/member dropdowns receive the already-filtered lists from the API.

---

## Backward compatibility

- Old app, no property id: reads show everything (as today), writes land in the default property.
- New app always sends `X-Property-Id`.
- A landlord with one property sees no difference except the header label.
- Extra JSON fields (`propertyId` never returned; `properties` list) are additive.

---

## Security / ownership

- Every property query includes `ownerId`; a property id from another landlord returns `404`.
- `ownerId` always comes from `req.user._id`, never from body/query.
- `resolveProperty` runs after `requireAuth` on every affected router.
- Room moves validate the target property belongs to the caller.
- Responses never include `ownerId`.

---

## Files changed

| File | Change |
| --- | --- |
| `src/models/Property.js` | **New** - schema, `MAX_PROPERTIES`, `nameKey` hook, unique index. |
| `src/models/Room.js` | Add `propertyId`; per-property unique room number index. |
| `src/models/Expense.js` | Add `propertyId`; property-scoped indexes. |
| `src/middleware/property.js` | **New** - `resolveProperty`. |
| `src/services/propertyService.js` | **New** - CRUD, default property, resolve. |
| `src/routes/properties.js` | **New** - `GET`, `POST`, `PATCH`, `DELETE`. |
| `src/services/dashboardService.js` | `propertyId` filter in `listRooms`, `summary`, `search`. |
| `src/services/roomService.js` | Property-aware create/update/move + uniqueness. |
| `src/services/expenseService.js` | Property-aware create/list. |
| `src/services/overdueService.js` | Property room filter. |
| `src/services/landlordService.js` | Ensure a default property for seeded landlords. |
| `src/routes/landlord.js` | `resolveProperty` + pass `req.propertyId`. |
| `src/routes/rooms.js` | `resolveProperty` + property-aware create/update. |
| `src/routes/members.js` | `resolveProperty` + filter room dropdown/search. |
| `src/routes/payments.js` | `resolveProperty` + filter room/member dropdowns. |
| `src/routes/overdue.js` | `resolveProperty` + pass to `overdueReport`. |
| `src/routes/expenses.js` | `resolveProperty` + property-aware list/create. |
| `server.js` | Mount `/api/properties`. |
| `src/config/db.js` | Register `Property` in `syncIndexes()`. |
| `scripts/migrateProperties.js` | **New** - one-time migration. |
| `scripts/seed.js` | Ensure a default property for demo data. |
| `package.json` | `migrate:properties` script. |
| `mobile/lib/api.dart` | `propertyId` header + property methods + `Property` model. |
| `mobile/lib/session_cache.dart` | Persist selected property; property-scoped rooms cache. |
| `mobile/lib/home_page.dart` | Header dropdown, add-property sheet, refresh on switch. |
| `test/property.test.js` | **New** - service/scoping tests. |
| `newfeature/propertyplan.md` | This plan. |

---

## Test plan

Tests use `node:test` with mocked Mongoose methods (no database), matching the existing suite.

`test/property.test.js`:

1. **Create** - valid name/address; `ownerId` from the caller; duplicate name throws `ValidationError`.
2. **Create - limit** - 20 existing properties throws `ValidationError`.
3. **Update** - foreign property id throws "Property not found".
4. **Delete** - blocked with rooms, blocked with expenses, blocked for the default property,
   allowed when empty.
5. **Default resolution** - `defaultProperty()` returns the `isDefault` one, else the first,
   else creates `Main Property`.
6. **Room uniqueness per property** - same room number is allowed in two properties and rejected
   twice in one.
7. **Scoping** - two properties with rooms: `listRooms({ propertyId })` only returns that
   property's rooms; `summary` totals only its rent/expenses.
8. **Backward compatibility** - no `propertyId`: rooms from both properties are returned.
9. **Ownership isolation** - landlord B cannot read/move into landlord A's property.
10. **Migration idempotency** - run the migration function twice; the second run moves 0 documents
    and does not create a second property.

Verification commands:

```bash
npm test
npm run lint
cd mobile && flutter analyze
```

---

## Edge cases

- Landlord with zero rooms: still gets `Main Property`, header is never empty.
- Landlord with zero properties (race before migration): `defaultProperty()` creates one on the fly.
- Property deleted while selected on a device: next `GET /api/properties` falls back to the first.
- Duplicate property names differing only by case: rejected (`nameKey`).
- Room moved to a property that already has the same room number: `422`.
- Expenses recorded before the migration: moved to `Main Property`.
- `propertyId` from another landlord: `404`, never empty data.
- Old app creates a room after migration: goes to the default property.
- Switching property on the device: cached rooms are property-scoped, never cross-shown.

---

## Implementation order

1. Add `src/models/Property.js`; extend `Room` and `Expense`.
2. Add `propertyService` + `src/middleware/property.js`.
3. Add `src/routes/properties.js`; mount in `server.js`; register `Property` in `syncIndexes()`.
4. Thread `propertyId` through `dashboardService`, `roomService`, `expenseService`, `overdueService`
   and the affected routes.
5. Ensure default property in `landlordService` and `seed.js`.
6. Add `scripts/migrateProperties.js` + `npm run migrate:properties`.
7. Add `test/property.test.js`; run `npm test` and `npm run lint`.
8. Deploy backend, run the migration (dry run first), verify `GET /api/properties`.
9. Flutter: `ApiClient.propertyId` + methods + `Property` model.
10. Flutter: `SessionCache` property persistence and property-scoped rooms cache.
11. Flutter: header dropdown + Add Property sheet + refresh on switch.
12. `flutter analyze`; manual QA with two properties.
13. Optional hardening release: make `propertyId` required.

Smoke tests:

```bash
curl http://localhost:3000/api/properties -H "Authorization: Bearer <token>"

curl -X POST http://localhost:3000/api/properties \
  -H "Authorization: Bearer <token>" -H "Content-Type: application/json" \
  -d '{"name":"Green Villa","address":"5 Park Street"}'

curl "http://localhost:3000/api/landlord/rooms?propertyId=<id>" -H "Authorization: Bearer <token>"
curl "http://localhost:3000/api/landlord/summary?propertyId=<id>" -H "Authorization: Bearer <token>"
curl "http://localhost:3000/api/landlord/expenses?propertyId=<id>" -H "Authorization: Bearer <token>"
```

---

## Checklist

### Planning
- [x] `newfeature/` folder exists
- [x] `newfeature/propertyplan.md` written
- [x] Existing room/expense/dashboard patterns reviewed
- [x] Migration script designed

### Backend
- [ ] `src/models/Property.js` added (`nameKey`, unique index, `MAX_PROPERTIES`)
- [ ] `Room.propertyId` added; unique room number per property
- [ ] `Expense.propertyId` added; indexes updated
- [ ] `src/middleware/property.js` added (`resolveProperty`)
- [ ] `src/services/propertyService.js` added (CRUD, `defaultProperty`, `resolvePropertyId`)
- [ ] `src/routes/properties.js` added (`GET`, `POST`, `PATCH`, `DELETE`)
- [ ] `/api/properties` mounted in `server.js` with `requireAuth`
- [ ] `Property` registered in `syncIndexes()`
- [ ] `dashboardService` filters by `propertyId` (rooms, summary, search)
- [ ] `roomService` property-aware create/update/move
- [ ] `expenseService` property-aware create/list
- [ ] `overdueService` property filter
- [ ] Payments/members dropdowns filtered by property
- [ ] Default property ensured in `landlordService` and `seed.js`

### Migration
- [ ] `scripts/migrateProperties.js` added
- [ ] `npm run migrate:properties` script added
- [ ] Dry run verified
- [ ] Production migration run and counts verified (`Main Property` roomCount)
- [ ] `propertyId` made required in a later release

### Flutter
- [ ] `ApiClient.propertyId` sent as `X-Property-Id` on every request
- [ ] `Property` model + fetch/create/update/delete API methods
- [ ] Selected property persisted in `SessionCache`
- [ ] Rooms cache property-scoped / cleared on switch
- [ ] Header shows property name dropdown instead of `Dashboard`
- [ ] Add Property sheet from the header
- [ ] All tabs refresh when the property changes
- [ ] `flutter analyze` clean
- [ ] Manual QA with two properties

### Tests / verification
- [ ] `test/property.test.js` added
- [ ] `npm test` passing
- [ ] `npm run lint` clean
- [ ] Manual curl smoke test for properties + scoped endpoints

### Later (out of scope)
- [ ] Property photos / map
- [ ] Combined "All properties" dashboard
- [ ] Merge or reassign a property
- [ ] Per-property rent settings / invoice numbering

---

## Definition of done

- A landlord can add, rename and switch properties from the home header.
- Every screen shows data for the selected property only.
- Room numbers are unique per property, not per landlord.
- Existing data lives in `Main Property` after the one-time script.
- Old app versions keep working (reads all, writes to the default property).
- No landlord can see another landlord's property or data.
- `npm test`, `npm run lint` and `flutter analyze` pass.
