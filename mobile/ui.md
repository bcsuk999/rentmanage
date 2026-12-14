# Rent Manager — Mobile App UI Reference

> **What this is:** A complete UI inventory of the Rent Manager mobile app (the APK), generated from the Flutter source in `mobile/lib/`. Hand this file to any AI assistant together with a request like *"suggest UI improvements and new features."*
>
> **Scope:** Every screen, sheet, dialog, shared component, color, motion token and interaction pattern in the mobile app. Backend/API details are out of scope (only mentioned where the UI depends on them).

---

## 1. Product snapshot

| | |
|---|---|
| **Product** | Rent Manager — room-first rent management for a property owner |
| **Core loop** | ROOM → MEMBERS → RENT PERIOD → PAYMENTS → PAYMENT HISTORY |
| **Platform** | Flutter mobile app (Android APK primary; iOS/web/desktop builds exist) |
| **Version** | 1.6.20+24 |
| **Tech** | Flutter, Material 3, light theme only, custom motion system, SVG/glass asset iconography |
| **Audience** | A single landlord / property owner managing rooms, tenants and rent collection in India (₹, +91 phone numbers, Aadhaar KYC) |
| **Accounts** | Single signed-in landlord account (the app treats every signed-in user as a landlord with full access) |

---

## 2. Navigation map

```
Splash (2s minimum)
└── Login / Register
    └── Home shell (bottom nav)
        ├── [0] Rooms / Dashboard tab
        │   ├── Add Room (bottom drawer route → Success screen)
        │   │   └── Success → View room | Add member
        │   ├── Room Details
        │   │   ├── Edit Room → Success screen
        │   │   ├── Add Member → Success screen → View member
        │   │   ├── Member row → Member Details
        │   │   ├── Member row WhatsApp Remind (Overdue/Partial) → Reminder preview/share sheet
        │   │   └── Record Rent Payment drawer → Success screen
        │   │       └── Success → Share receipt | Record another | View history
        │   ├── Search results (Room hit / Member hit → Room / Member Details)
        │   └── Export sheet (PDF / Excel)
        ├── [1] Overdue tab
        │   ├── Overdue card → Record Payment drawer
        │   ├── Overdue card → Remind (WhatsApp) → Reminder preview/share sheet
        │   └── Export sheet
        └── [2] Account tab
            ├── Payment History (Payment Records page)
            │   ├── Filter bottom sheet
            │   ├── Export sheet
            │   └── Record row → Share receipt image
            ├── Vacated Members → Member Details
            ├── Change Password
            ├── App Updates
            └── Log out

Member Details (reached from many places)
├── Edit Member (member form)
├── Export member details as PDF (export sheet)
├── Vacate member page
├── Waive debt page (vacated members only)
├── Remind via WhatsApp (active overdue/partial members) → Reminder preview/share sheet
├── Record Rent Payment drawer
├── Embedded Payment Records list (with receipt share)
├── Upload Aadhaar documents page
├── Aadhaar document viewer → full-screen image
└── Profile photo preview (full-screen, pinch-to-zoom)

Add/Edit Member form
├── Contacts picker ("Choose from contacts")
└── Image source sheet (camera / gallery)
```

Page transitions are a full-width side-by-side slide (incoming page from the right, outgoing page pushed left). Drawers (Add Room, Record Payment) rise from the bottom over a dimmed page.

---

## 3. Design system

### 3.1 Colors (`app_theme.dart`)

| Token | Hex | Used for |
|---|---|---|
| Background | `#F5F7FB` | Scaffold background |
| Card | `#FFFFFF` | Cards, app bars, sheets, input fill |
| Primary | `#635BDB` | Brand violet: buttons, active nav, links, ribbons |
| Primary pressed | `#5148C8` | Pressed primary |
| Main text | `#172033` | Headlines, values |
| Secondary text | `#64748B` | Labels, captions, meta lines |
| Border | `#E5E9F2` | Card/input/dividers |
| Skeleton | `#E6EAF1` | Loading placeholders |
| Success | `#15803D` / soft `#DCFCE7` | Paid, collected, active |
| Danger | `#DC2626` / soft `#FEE2E2` | Overdue, due, destructive actions |
| Warning | `#D97706` / soft `#FEF3C7` | Partial, maintenance, waiver |
| Neutral chip | `#EEF2F7` | Member list panels, neutral pills |
| Sky | `#0284C7` / soft `#E0F2FE` | Member avatar initials |

Offline banner uses a burnt-orange band `#9A3412`. Toasts are near-black `#F2000000`, success toasts green `#15803D`.

Status colors: member `Paid` green, `Partial` amber, `Overdue`/`Due (pending)` red, `Upcoming/No period` grey. Room `Occupied` green, `Maintenance` amber, `Empty` grey. Color is always paired with a text label, never color alone.

### 3.2 Typography

- System sans-serif (Roboto on Android, San Francisco on iOS); Material 3 default text theme with heavy weights for hierarchy: `w800` for titles and amounts, `w700` for row titles, `w600` for pills and captions.
- App bar titles: 18–20px, `w800` (e.g. "Dashboard", "Member Details").
- Numbers/money are always bold and prominent; money is formatted as Indian rupees with grouping (`₹1,23,456`).

### 3.3 Shape, spacing, elevation

- **Radii:** cards 16, inputs/buttons 12, bottom action buttons 8, sheets 20–24, success panel 32, login sheet top 36, splash logo card 28.
- **Spacing:** page padding 16; card inner padding 12–16; list gaps 8–12.
- **Elevation:** flat cards with a 1px border; app bars and bottom bars carry an 8px shadow; no heavy drop shadows.
- **Icons:** Mostly Material outlined icons, plus a custom SVG/glass asset set for key visuals (summary marks, empty states, nav icons, avatars, action icons, WhatsApp/receipt/reminder marks).
- **Layout:** all content columns are capped at **480px wide and centered** (phone-like layout even on tablets/desktop).

### 3.4 Motion system (`motion.dart`)

| Token | Value | Used for |
|---|---|---|
| `stagger` | 40 ms | per-item list stagger |
| `quick` | 150 ms | text swaps, icons |
| `fast` | 250 ms | tab band, icon swaps |
| `medium` | 350 ms | panel close |
| `slow` | 400 ms | panel open, skeleton reveal |
| `verySlow` | 500 ms | list/card reveal |
| `page` / `pageReverse` | 320 / 280 ms | route push / pop |

Curves: smoothOut `Cubic(0.22,1,0.36,1)` is the house curve; bounce and digit-pop curves for badges and numbers. All motion respects the OS "reduce motion" setting, which falls back to the finished state.

### 3.5 Interaction feedback

- No ripples, hover washes, focus tints or pressed colors anywhere (`NoSplash`).
- The only pointer feedback is **`PressScale`**: the child scales to 90% while pressed and springs back on release.
- Lists animate in with a staggered **`Reveal`** (fade + rise, optionally blur).
- Numbers animate with **`PopInValue`** (scale-in on change); changing labels use **`SwapText`**.

---

## 4. Shared UI components (`widgets.dart`, `selection_sheet.dart`, `motion.dart`, `success_page.dart`)

| Component | Description |
|---|---|
| `StatusPill` | Rounded pill with status text on a soft tinted background (member or room variant). |
| `ActionPill` | Frosted action pill: glass mark + label over a soft tinted surface with a hairline border (Remind / Pay actions; stretches for a page's single bottom-bar action). |
| `BarActionPill` | Full-width bottom-bar action pill: centred label/spinner over a soft tint (violet primary, red for destructive). |
| `ThinProgress` | 6px rounded linear progress bar for rent paid ratio. |
| `MemberRow` | One tenant row: avatar (photo or glass-initial fallback), name, meta line, optional due-date line, right-aligned status caption + amount (`Paid` green / pending ₹ red / `—`), optional **Remind** WhatsApp action (when wired), chevron when tappable, hairline divider between rows. |
| `GlassAsset` / `GlassInitialAvatar` / `GlassEmptySpot` | SVG/glass illustration primitives used for nav marks, summary icons, avatars, action icons, and empty/error states. |
| `SummaryMetric` | Small card with icon, value and label (or compact corner-icon variant). |
| `SplitSummaryCard` | One card holding 2–3 figures separated by vertical dividers (e.g. Collected · Due · Overdue). |
| `SkeletonBlock` / `SkeletonRooms` | Shimmering loading placeholders matching real layout to avoid layout shift. |
| `EmptyPanel` | Centered icon/illustration, title, body and optional action button for empty lists. |
| `ErrorPanel` | "Connection Error" panel with retry and optional "Use Cached Data". |
| `TopToastHost` | App-wide toast/offline banner host above the navigator. |
| `SelectionCard` / `showSelectionSheet` | Bottom-sheet picker: drag title, dotted dividers, rows with optional icon, subtitle, inline value and selected check. |
| `FilterBottomSheet` | Payment-mode chips + from/to date boxes, Reset, Apply (with loading phase). |
| `SuccessView` / `SuccessScreen` / `SuccessActions` | Shared confirmation layout: Lottie check animation, title, message, next-step line, details card, bottom action bar of frosted pills (violet primary, neutral secondary, text link). |
| `Export sheet` (`showExportSheet`) | Shared export flow: format picker (PDF/Excel) → preparing spinner → success/error, used by dashboard, overdue, payment records, and member-details PDF export. |
| `Reminder preview/share sheet` (`showRentReminderSheet`) | Branded rent-reminder card preview; shares a PNG image with pre-filled reminder text via the system share sheet (WhatsApp target). |
| `Receipt preview/share sheet` (`sharePaymentReceipt` / `showReceiptPreviewSheet`) | Branded receipt image preview for a saved payment; share action sends the PNG with receipt caption. |
| `Reveal` | Staggered fade-rise list entrance. |
| `ShakeOnError` | Horizontal shake replay on form error. |
| `PressScale` | Press-down scale feedback. |
| `DottedDivider` | Dashed rule used inside picker sheets. |
| Full-screen viewers | Black background, `InteractiveViewer` (pinch-zoom 0.8×–5×), "Pinch to zoom" hint. |

---

## 5. Screens

### 5.1 Splash

- Background `#F5F7FB` with three slow-drifting translucent violet blobs.
- Center: white rounded logo card (logo.png, 148px, with shadow) that pops in with an elastic scale, then the app name **"Rent Manager"** and tagline *"Manage your rooms, collect rent, stay organized."*
- Splash is guaranteed to stay 2 s, then fades out once the real screen has painted underneath. An update-check dialog can follow once.

### 5.2 Login / Register (`login_page.dart`)

- App bar: "Rent Manager" centered.
- Intro: 120px app logo, tagline, then a full-bleed white sheet with a 36px rounded top that fills the rest of the screen.
- Sheet title swaps between **"Sign in"** and **"Create account"**.
- Fields:
  - Name (optional) — register mode only.
  - Mobile number, `+91` prefix, digits only, 10 max.
  - Password with show/hide eye, helper text in register mode ("8+ characters with upper, lower case and a number").
  - "Remember me" checkbox (sign-in only).
- Primary filled button: **Sign in / Register** (spinner while busy).
- Text toggle: *"New landlord? Create an account"* / *"Already have an account? Sign in"*.
- Validation toasts: "Enter your 10 digit mobile number.", "Enter your password."

### 5.3 Home shell (`home_page.dart`)

- Three tabs with a sliding horizontal "band": **Rooms (Dashboard)**, **Overdue**, **Account**. Each tab keeps its own header and state alive; pages slide side-by-side on switch.
- Custom bottom nav: white bar with top border; per-tab cross-fading SVG glass icons (inactive/active assets), selected label turns violet/semibold, press-scale feedback on taps.
- Floating **Add room** pill FAB on the Rooms tab: icon + label at the top of the list, collapses to icon-only as the list scrolls.

### 5.4 Rooms / Dashboard tab

- **Header actions**: app logo in a leaf-shaped tile, centered "Dashboard" title, overdue-alert icon action (jumps to Overdue tab).
- **Summary cards** (2 rows of `SplitSummaryCard` with SVG summary marks):
  - Collected (green) · Due (amber) · Overdue (red)
  - Expenses (grey) · Total rooms · Total members
- **Search row**: search TextField ("Search rooms or members...") + magnifier action button + export button. Search runs on submit (keyboard search key or button), not on every keystroke.
- **Room cards** (`_RoomCard`):
  - Top-left gradient violet ribbon "Room {number}", right side `{members}/{capacity}` and room status pill.
  - Inner grey panel listing `MemberRow`s (avatar, name, due date, amount; "Total due" shown as the row amount) separated by indented dividers; empty rooms show a glass "no members" illustration and an **"Add member"** outlined button.
- **Search results** replace the room list while a term is active:
  - Room hit card: room icon, room name, occupancy, status pill, notes (if any), member names inline (vacated marked), "Matched on {field}".
  - Member hit card: avatar, name, room + mobile, status pill (or "Vacated"), due/progress/balance details, overdue detail block when present, "Matched on {field}". Tapping opens Member Details when room context exists.
  - Empty state: illustration + "No Matching Results" and **Clear Search** action.
- **States**: shimmer skeleton on first load, `ErrorPanel` with Retry + Use Cached Data, pull-to-refresh, empty panel ("Add Your First Room"), search no-match state.
- Toasts on search: `N results for "term"` or `No matches for "term".`

### 5.5 Add Room (drawer route + success)

- Rises from the bottom over the dimmed dashboard, header "Add Room".
- Fields: Room name, Capacity (default 2), Status dropdown (`Empty`, `Occupied`, `Maintenance`).
- Inline red error box shakes on invalid input; bottom bar with full-width **Add Room** frosted pill (spinner while busy).
- On success: shared Success screen "Room added successfully", room details card, next-step line, actions **View room** (outlined) and **Add member** (filled).

### 5.6 Room Details (`room_detail_page.dart`)

- App bar: "Room {number}" with a second line `{Status} · {members}/{capacity}` (status dot), back, **Edit room** icon.
- Body: summary card **Collected | Due** (with room/key visual treatment), then "Members (n)" heading with **Add** action (disabled "Full" when at capacity), then a card of member rows (tap → member details) or "No active members."
- Member rows in this screen can show a **Remind** WhatsApp action for payable Overdue/Partial members (opens reminder preview/share sheet).
- Bottom bar: full-width **Record payment** pill (same frosted violet pill as the overdue card's Pay action, with the glass rupee mark) opening the payment drawer.
- Pull-to-refresh, skeleton, error panel.

### 5.7 Edit Room (`room_form_page.dart`)

- App bar "Edit Room {number}".
- Fields: Room name, Capacity, Status dropdown, Notes (optional, 2 lines).
- Bottom bar **Save changes** → Success screen "Room updated successfully" with details and **View room**.

### 5.8 Member Details (`member_detail_page.dart`)

- App bar: "Member Details" (or "Vacated Member"), **Edit member** icon and **Vacate** icon (active members only).
- **Profile card**: tappable avatar (opens full-screen photo) with a small edit badge (upload/change photo), name, `+91 mobile`, status dot + "Active"/"Vacated".
- **Member documents card**: status icon (check green / clock amber), "Member documents", **View** (if Aadhaar complete) or **Upload** (opens upload page).
- **Member facts card**: two-column grid of labeled field tiles:
  - Name, Mobile, Parent name, Parent mobile, Aadhaar no, Joined on, Vacate on (vacated), Rent amount (₹/month), Current/Last rent period.
  - Active: Due amt (amber), Overdue amt (red), Total due amt (red).
  - Vacated: Total due, Total collected, Waived amount, Still need to collect.
- **Remind action (active members)**: WhatsApp **Remind** button appears when the member has payable overdue/partial dues; opens a reminder preview sheet and shares a branded reminder image + prefilled text.
- **Export action**: PDF export action for member details (uses shared export sheet; includes member details and payment records table when available).
- **Payment records**: divider + centered heading, then the embedded `PaymentHistoryList` (compact payment cards; records support receipt sharing).
- Bottom bar: **Record Rent Payment** (disabled when nothing is owed); for vacated members also outlined **Waive** button.
- Pull-to-refresh with "Member updated." toast.

### 5.9 Add / Edit Member (`member_form_page.dart`)

- App bar: "Add member · Room {n}" / "Edit member · Room {n}".
- Fields:
  - Member name (required, ≤120 chars, word capitalization).
  - Mobile with tiny India flag + `+91` prefix, digits only, 10 max, and a **contacts** icon (add mode only) that opens the contacts picker.
  - Parent's name (optional).
  - Parent's mobile (optional, 10 digits).
  - Monthly rent (₹, decimals allowed, ≥1).
  - **Aadhaar card section** (add mode): "Aadhaar card" header with **Upload images** action, two image tiles (front/back) with camera/gallery picking and per-tile clear (×) button, Aadhaar number field (12 digits, required), and a centered member-photo tile (optional).
  - Rent start date tile with calendar icon and date picker.
  - Aadhaar number field (edit mode).
- Inline validation messages under fields; error toasts; bottom bar **Add member / Save changes** frosted pill with busy label ("Saving member…", "Uploading images…").
- Success screen: "Member added/updated successfully", details (name, mobile, monthly rent, rent start, Aadhaar status), actions **View room** (add mode) and **View member**.

### 5.10 Record Payment drawer (`payment_drawer.dart`)

- Global bottom-up drawer usable from any screen; opens over the current page.
- Header: back arrow, centered member name (or "Record Payment"), right side **Total due** (red if owed, green if zero, spinner while loading).
- Form:
  - **Room \*** picker (only when opened without room context) → bottom sheet list of rooms.
  - **Member \*** picker → selection sheet rows with name and balance (red/green).
  - **Payment Amount \*** ₹ field.
  - **Payment Allocation preview** (appears as amount is typed): green card (red if overpaying) with the amount, "Oldest dues are cleared first.", one row per rent cycle (Overdue / Current / Advance period; "cleared" or "₹ left"), and a "Remaining rent" total.
  - **Method** picker (Cash / UPI / Bank Transfer / Other).
  - Notes (optional, 2 lines).
- Bottom bar: **Record Payment** (validates amount > 0 and ≤ outstanding).
- Success screen: "Payment recorded successfully", details (member, amount, method, date), actions **Share receipt** (branded receipt image), **Record another** (clears amount, keeps member), and **View history** (opens Payment Records / member history context).

### 5.11 Payment Records (`payment_history_page.dart`)

- App bar "Payment Records" + export icon.
- Filter bar (when enabled): search field ("Search any payment"), search button, filter button (tinted/bordered violet when filters active), and a scope line (e.g. "Room 12 · Mahesh" / filter summary).
- List of expandable payment cards, newest first, with staggered reveal and "Load more" paging; pull-to-refresh.
- **Full card** (global page): violet ribbon with member name, "Paid : ₹X" on the right, date/time line, expand chevron. Expanded: Room, Phone, Rent period, Method, Note, green Allocation box (per-cycle split), and **Share receipt** action.
- **Compact card** (embedded in Member Details): time + "Paid: ₹X" + expand; expanded shows Method, Note, Allocation and **Share receipt** action.
- Receipt sharing opens a branded receipt preview and shares a PNG image with receipt caption via the system share sheet.
- States: skeleton, error panel, empty panel ("No payments yet" / "No records match these filters").

### 5.12 Filter bottom sheet (`filter_bottom_sheet.dart`)

- Drag handle, "Filters" title with **Reset**.
- **Payment Mode** choice chips: All, Cash, UPI, Bank Transfer, Other.
- **Date Range**: two date boxes (From Date / To Date) with calendar icons.
- Invalid range shows "From date must be before to date." and disables Apply.
- Footer **Apply Filters**; while applying, the sheet swaps to a loading state ("Applying filters... Fetching records that match your selection.") and blocks dismissal.

### 5.13 Overdue tab (`overdue_page.dart`)

- Summary card: **Total overdue** (red) | **Overdue members** (red) with overdue visual mark.
- Days-overdue bucket chips: All, 1–7 days, 8–30 days, 30+ days.
- **Overdue cards**: red ribbon with member name, "Overdue : ₹X", "Room {n} · {d} days overdue", expand chevron.
  - Expanded: Room, Phone, Days overdue, one block per overdue period (calendar icon, date range, red pending amount, **Record** button), "Rent ₹X · Paid ₹Y".
  - **Remind** WhatsApp action on each overdue member card opens a branded reminder preview/share sheet (image + prefilled message). Phone-number validation shows a toast when the member number is missing/invalid.
- Export icon in the header app bar; pull-to-refresh; empty state "No overdue rent. Nothing is past its due date. All clear!"

### 5.14 Account tab

- **Profile card**: glass landlord avatar (initial), name, `+91 mobile` (when present), **Landlord** pill.
- Menu tiles (SVG leaf/glass icon tiles + chevron): **Payment History**, **Vacated Members**, **Change Password**, **App Updates**.
- Centered outlined red **Log out** button.

### 5.15 Vacated Members (`vacated_members_page.dart`)

- Summary grid: **Still to collect** (₹, red) and **Vacated members** (count).
- Card list of vacated tenants (same `MemberRow` language): status Overdue/Paid, billed/collected/still-to-collect, "Vacate on" date, room + phone meta. Tap → Member Details.
- Pull-to-refresh, skeleton, error panel, "No vacated members."

### 5.16 Vacate member (`vacate_member_page.dart`)

- App bar "Vacate member".
- Member info card (name, room · mobile) explaining history stays in Vacated Members.
- Vacating date tile (date picker limited to rent start → today).
- Note (optional, max 500).
- Amber warning if outstanding: "Outstanding ₹X will remain collectable from Vacated Members."
- Bottom bar: red **Vacate member** frosted pill (spinner while busy).

### 5.17 Waive debt (`waive_member_page.dart`)

- App bar "Waive debt".
- Member card with name, room · mobile, **Outstanding** amount in red, explanatory copy ("Waiving clears debt without recording cash…").
- Waive amount field (pre-filled with outstanding), Note (max 500).
- Bottom bar: amber **Waive debt** button.

### 5.18 Change Password (`change_password_page.dart`)

- App bar "Change Password".
- Fields: Current password, New password (helper: "8+ characters with upper, lower case and a number"), Confirm new password.
- Bottom bar **Update Password** → success toast + pop. Mismatch error shown inline.

### 5.19 App Updates (`app_update_page.dart`) + launch dialog

- **Launch dialog** (once per launch when a new build exists): rocket icon in a violet circle, "Update available", subtitle, `v{current} → v{latest}` chip, up to 4 "WHAT'S NEW" bullet lines, **Later** / **Update now**.
- **App Updates page**: version card with status icon, title ("Update available" / "You are up to date" / "Checking for updates…" / error), Current and Latest version badges, "WHAT'S NEW" notes box, download progress bar with speed and MB, "Last checked · time".
- Bottom bar button adapts: **Check for Updates** → **Download & Install vX** (with % while downloading) → **Check Again**.

### 5.20 Member documents

- **Upload page** (`member_document_upload_page.dart`): "Upload Aadhaar card/documents", explanation line, one slot card per missing side (status chip Not uploaded / Ready / Uploading / Uploaded, large image area "Tap to add a photo", Choose/Replace photo), Aadhaar number field (12 digits). Bottom bar: outlined **Upload** + filled **Save**.
- **Viewer** (`member_document_view_page.dart`): cards "Aadhaar front" / "Aadhaar back" with **Download** buttons, image or "Not uploaded" placeholder; tap image → black full-screen view.
- **Gallery** (`member_document_gallery_page.dart`): black full-screen PageView between document images, titles per page, pinch-to-zoom.
- **Preview** (`member_document_preview_page.dart`): black full-screen single image with pinch-to-zoom and "Pinch to zoom" hint.

### 5.21 Contacts picker (`contacts_picker_page.dart`)

- App bar "Choose from contacts"; search field ("Search name or number").
- List of valid 10-digit Indian numbers: initial avatar, contact name, phone, chevron; one row per number.
- Permission denied state: contacts icon, explanation, **Open settings** + "Try again".
- Error and empty states with retry.

### 5.22 Export sheet (`export_service.dart`)

- Bottom sheet "Download report" with two format tiles: **PDF document** (red icon, "Ready to print or send") and **Excel workbook** (green icon, "Editable .xlsx spreadsheet").
- One sheet owns the whole flow: choosing → loading ("Preparing your file", big ring spinner) → success (Lottie check, "PDF downloaded", "Done") → error (red icon, message, **Try again** / **Close**).
- Exports exist for: rooms/dashboard, overdue report, payment records.

### 5.23 Selection sheet (`selection_sheet.dart`)

- Generic modal picker used by payment method/member and filter-style choices: drag area, centered bold title, dotted dividers, dense rows with optional leading icon, subtitle, inline trailing value ("label: value"), and a violet check on the selected row.
- Minimum height 260 so it always reads as a proper sheet.

### 5.24 Image source sheet

- "Add {Member photo / Aadhaar front / Aadhaar back}" with two options: **Take a photo** (camera) and **Choose from gallery**. Picked images are compressed locally before upload.

---

## 6. Cross-cutting behaviors

| Behavior | UI manifestation |
|---|---|
| **Offline** | Full-width burnt-orange banner "No internet connection. Connecting..." with wifi-off icon; it hides normal toasts; the app retries every second for up to 20 s and shows a green "Internet connected." toast when back. |
| **Toasts** | Top black banner, icon (red error / green check), message, optional action button; auto-hides after 2.6 s. Success toasts are green. |
| **Session expiry** | Any 401 pops all routes/dialogs back to Login and shows "Session expired. Please sign in again." (or the server's reason). |
| **Caching** | Cached rooms and payment records paint instantly then refresh silently (15-minute TTL); "Use Cached Data" is offered on connection errors. |
| **Loading** | Shimmer skeletons that match final layout; spinners only inside buttons and sheets. |
| **Pull-to-refresh** | Rooms, Room Details, Member Details, Overdue, Vacated Members, Payment Records. |
| **Reduced motion** | All animations fall back to their finished state when the OS reduces motion. |

---

## 7. Key microcopy

- Tagline: *"Manage your rooms, collect rent, stay organized."*
- Empty rooms: *"No rooms yet"* / *"Start by adding your first room to manage rent and members."*
- Empty overdue: *"No overdue rent"* / *"Nothing is past its due date. All clear!"*
- Errors: *"Unable to load the latest data. Check your internet connection and try again."*, *"Could not reach the server."*
- Payment: *"Oldest dues are cleared first."*, *"Payment recorded successfully"*.
- Vacate: *"Outstanding ₹X will remain collectable from Vacated Members."*

---

## 8. Source file map

| File | UI area |
|---|---|
| `main.dart` | App shell, splash, update dialog, root auth switch |
| `app_theme.dart` | Colors, light theme |
| `motion.dart` | Motion tokens, page transitions, Reveal, PressScale, Shake, PopIn, SwapText, DrawerRoute |
| `widgets.dart` | StatusPill, MemberRow, summaries, skeletons, empty/error panels, toasts, offline banner |
| `login_page.dart` | Login / register |
| `home_page.dart` | Tabs, dashboard, room cards, search results, account tab, Add Room |
| `room_detail_page.dart` / `room_form_page.dart` | Room details / edit room |
| `member_detail_page.dart` / `member_form_page.dart` | Member details / add-edit member |
| `payment_drawer.dart` | Record payment drawer |
| `payment_history_page.dart` | Payment records list + embedded ledger |
| `filter_bottom_sheet.dart` / `selection_sheet.dart` | Filter and picker sheets |
| `overdue_page.dart` | Overdue tab |
| `vacated_members_page.dart` / `vacate_member_page.dart` / `waive_member_page.dart` | Vacated list, vacate, waive |
| `change_password_page.dart` | Change password |
| `app_update_page.dart` / `update_service.dart` | In-app updater |
| `member_document_*` / `member_image_*` | Aadhaar + photo upload, viewers |
| `contacts_picker_page.dart` | Device contacts picker |
| `export_service.dart` / `export_models.dart` | Export sheet, PDF/Excel generation |
| `success_page.dart` | Shared success/confirmation screens |
| `status_colors.dart` | Status colors, ₹ and date formatting |
| `session_cache.dart` | Session/rooms cache used by the UI |

---

## 9. Notes for an AI reviewer (what to critique or extend)

Observations about the current UI that are fair game for suggestions:

- **No dark mode** (light-only by design) and no alternative accent themes.
- **No charts or trends** anywhere — money is shown as flat totals only.
- **No notifications/reminders** for rent due dates (the bell only navigates to Overdue).
- **No bulk actions** (e.g. record payments for a whole room at once, bulk export).
- **No tenant-facing view** or shareable receipt/rent slip for members.
- **Search is submit-only**, no live suggestions or recent searches.
- **Overdue has no "remind" action** (e.g. WhatsApp/SMS a payment reminder) — only Record.
- **Dashboard has no quick actions** beyond Add room (no "record payment" from home).
- **Limited personalization**: no avatar editing for the landlord, no settings page (language, currency, notifications).
- **No saved filter presets** on Payment Records, no date shortcuts (This month / Last month).
- **Document UI is Aadhaar-only**; no other KYC documents, no document expiry/verification states surfaced beyond a status icon.
- **Single-property assumption**; multi-property or multi-landlord support would change the shell (property switcher).

---

*End of ui.md.*
