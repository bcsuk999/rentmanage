# Feature Specification: WhatsApp Rent Reminders & Digital Payment Receipts

**App:** Rent Manager (Flutter Mobile App)  
**Target Version:** 1.7.0  
**Scope:** UI Integration, Message Templates, Receipt Generation, and Deep-Linking (`mobile/lib/`)  
**Locale:** India (`₹` currency formatting, `+91` mobile numbers)

---

## 1. Overview & Goals

Landlords currently track overdue rent and record payments inside the app, then manually type messages in WhatsApp to remind tenants or confirm cash/UPI payments. This feature adds two high-frequency workflows directly into existing screens while matching the app's Material 3 design system (`#635BDB` primary violet, `#F5F7FB` background, `PressScale` interaction feedback, and `TopToastHost` alerts):

1. **1-Tap WhatsApp Rent Reminder:** Send a pre-filled, polite rent reminder to any tenant with a **Due** or **Overdue** balance from the **Overdue** tab, **Room Details**, or **Member Details**.
2. **Instant Payment Receipt Sharing:** Share a formatted text receipt or branded image/PDF receipt via WhatsApp immediately after recording a payment on the **Payment Success** screen or from **Payment History**.

---

## 2. User Flows & UI Placements

### 2.1 WhatsApp Rent Reminder Flow
* **Entry Point A — Overdue Tab (`overdue_page.dart`):**
  * Add a compact secondary action button (`Icons.chat_outlined` or WhatsApp icon with `"Remind"` label) on each overdue tenant card next to the existing tap-to-record-payment action.
  * Wrap the button in `PressScale` for consistent tactile feedback.
* **Entry Point B — Room Details & Member Details (`room_details_page.dart`, `member_details_page.dart`):**
  * Show a `"Send Rent Reminder"` action button when a tenant's status pill is **Overdue** or **Partial** (amber/red).
  * Hide or disable the reminder button when the tenant's status is **Paid** (green) or **Upcoming** (grey).
* **Execution:**
  * Format the tenant's saved 10-digit mobile number with the `+91` country code.
  * Launch WhatsApp with a pre-filled message containing the tenant's name, room name/number, rent period, pending amount (`₹`), and due date.
  * If WhatsApp is not installed, fall back to the system share sheet (`share_plus`) or display an error toast via `TopToastHost`.

### 2.2 Payment Receipt Share Flow
* **Entry Point A — Record Rent Payment Success Screen (`success_page.dart`):**
  * Add `"Share Receipt on WhatsApp"` as the primary or secondary CTA inside `SuccessActions` right alongside `"View history"` and `"Record another"`.
* **Entry Point B — Payment History & Embedded Member Payment Records:**
  * Add a `"Share Receipt"` action icon on each recorded transaction row so past receipts can be re-sent anytime.
* **Format Selection (`showSelectionSheet`):**
  * When tapping `"Share Receipt"`, open the existing bottom-sheet picker (`SelectionCard`) with two options:
    1. **Quick WhatsApp Text Receipt** — Opens WhatsApp directly to the tenant's `+91` number with a structured text summary.
    2. **Branded Receipt Card (Image / PDF)** — Renders a clean off-screen receipt widget (`RepaintBoundary`) or PDF and shares the file directly to WhatsApp.

---

## 3. Design System Alignment

All new UI elements follow the existing tokens in `app_theme.dart` and `motion.dart`:

| Token / Component | Specification | Usage in This Feature |
| :--- | :--- | :--- |
| **Primary Brand** | `#635BDB` (Soft tint `#EEF2FF`) | Receipt header accent, `"Share Receipt"` button |
| **Success Tint** | `#15803D` / Soft `#DCFCE7` | `"PAID"` badge on digital receipt card |
| **Warning / Danger** | `#D97706` / `#DC2626` | `"Remind"` button tint on Overdue / Partial rows |
| **Card Surface** | `#FFFFFF`, 16px radius, `1px solid #E5E9F2` | Off-screen branded receipt card container |
| **Typography** | `w800` amounts (`₹1,23,456`), `w700` labels | Prominent rupee totals and receipt ID |
| **Feedback** | `PressScale` + `TopToastHost` | Button press animation & missing phone alerts |

---

## 4. Message & Receipt Templates

### 4.1 WhatsApp Rent Reminder Template
```text
Hello *{tenantName}*,

This is a friendly reminder regarding your rent for *Room {roomName}* ({rentPeriod}).

• *Pending Amount:* ₹{pendingAmount}
• *Due Date:* {dueDate}

Please share a confirmation once paid. Thank you!
- {landlordName} (Rent Manager)
```

### 4.2 Quick Text Receipt Template
```text
*RENT PAYMENT RECEIPT* ✅
Receipt No: #{receiptId}

• *Tenant:* {tenantName}
• *Room:* {roomName}
• *Rent Period:* {rentPeriod}
• *Amount Paid:* ₹{amountPaid}
• *Payment Mode:* {paymentMode}
• *Date:* {paymentDate}
• *Remaining Balance:* ₹{remainingBalance}

Thank you for your timely payment!
- {landlordName}
```

### 4.3 Branded Receipt Card Layout (`ReceiptCardWidget`)
A fixed-width (`360px`) white card captured via `RepaintBoundary` as a PNG image:
1. **Top Band:** `#635BDB` header with `"RENT RECEIPT"`, receipt number (`#RCP-2026-0042`), and date.
2. **Hero Amount:** Centered `₹{amountPaid}` in `28px w800 #172033` paired with a green `StatusPill` (`PAID` or `PARTIAL`).
3. **Details Grid (`DottedDivider` separated):** Tenant Name, Room Number, Rent Period, Payment Mode (UPI / Cash / Bank), and Balance Due (`₹0`).
4. **Footer:** `"Generated via Rent Manager"` in `12px #64748B`.

---

## 5. Technical Architecture (`mobile/lib/`)

### 5.1 New Files to Create
```text
mobile/lib/
├── services/
│   └── whatsapp_service.dart       # Phone sanitization, deep-link launch, file share
├── utils/
│   └── receipt_formatter.dart      # Indian rupee formatting & message string builders
└── widgets/
    └── receipt_card_widget.dart    # Off-screen branded receipt card for PNG capture
```

### 5.2 Existing Files to Update
* `mobile/lib/screens/overdue_page.dart`: Add `"Remind"` button to overdue member cards.
* `mobile/lib/screens/member_details_page.dart`: Add `"Send Reminder"` action in the active period summary card.
* `mobile/lib/screens/success_page.dart` (or Record Payment flow): Wire `"Share Receipt on WhatsApp"` button in `SuccessActions`.
* `mobile/lib/screens/payment_history_page.dart`: Add receipt share icon button on payment tiles.

### 5.3 Core Implementation (`whatsapp_service.dart`)
```dart
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';

class WhatsAppService {
  /// Normalizes a 10-digit Indian phone number to 91XXXXXXXXXX
  static String? formatIndianPhone(String? rawPhone) {
    if (rawPhone == null) return null;
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) return '91$digits';
    if (digits.length == 12 && digits.startsWith('91')) return digits;
    return null;
  }

  /// Opens WhatsApp chat directly with pre-filled text
  static Future<bool> sendTextMessage({
    required String? rawPhone,
    required String message,
  }) async {
    final phone = formatIndianPhone(rawPhone);
    if (phone == null) return false;

    final encodedText = Uri.encodeComponent(message);
    final whatsappUri = Uri.parse('whatsapp://send?phone=$phone&text=$encodedText');

    if (await canLaunchUrl(whatsappUri)) {
      return await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
    }

    // Fallback to universal link
    final webUri = Uri.https('wa.me', '/$phone', {'text': message});
    if (await canLaunchUrl(webUri)) {
      return await launchUrl(webUri, mode: LaunchMode.externalApplication);
    }
    return false;
  }

  /// Shares generated PNG/PDF receipt file via native share sheet
  static Future<void> shareReceiptFile({
    required File receiptFile,
    required String caption,
  }) async {
    await Share.shareXFiles(
      [XFile(receiptFile.path)],
      text: caption,
    );
  }
}
```

---

## 6. Platform Configuration & Dependencies

### 6.1 `pubspec.yaml` Packages
* `url_launcher: ^6.3.0` — For launching `whatsapp://send` intents.
* `share_plus: ^10.0.0` — For sharing rendered PNG/PDF receipt files.
* `path_provider: ^2.1.4` — For saving temporary receipt PNGs before sharing.

### 6.2 Android (`AndroidManifest.xml`)
Add `<queries>` inside `<manifest>` so `canLaunchUrl` works on Android 11+ (API 30+):
```xml
<queries>
    <package android:name="com.whatsapp" />
    <package android:name="com.whatsapp.w4b" />
    <intent>
        <action android:name="android.intent.action.VIEW" />
        <data android:scheme="whatsapp" />
    </intent>
</queries>
```

### 6.3 iOS (`Info.plist`)
Add `whatsapp` to `LSApplicationQueriesSchemes`:
```xml
<key>LSApplicationQueriesSchemes</key>
<array>
    <string>whatsapp</string>
</array>
```

---

## 7. Edge Cases & Error Handling

1. **Missing or Invalid Phone Number:** If a tenant profile has no phone number saved, show a `TopToastHost` warning (`"Add a 10-digit mobile number to send WhatsApp messages"`) with a quick action to open **Edit Member**.
2. **WhatsApp Business vs. Standard WhatsApp:** Using the `whatsapp://send` scheme prompts Android's app chooser if both WhatsApp and WhatsApp Business are installed on the landlord's phone.
3. **Partial Payments:** When `remainingBalance > 0`, clearly display both **Amount Paid** and **Remaining Balance** on the receipt and switch the receipt pill from green `PAID` to amber `PARTIAL`.
4. **Offline Mode:** Text reminders and local PNG receipt generation work 100% offline using cached tenant and payment data; WhatsApp queues the outgoing message until connectivity returns.

---

## 8. Implementation Checklist

- [ ] Add `url_launcher`, `share_plus`, and `path_provider` to `pubspec.yaml`.
- [ ] Update `AndroidManifest.xml` and `Info.plist` query schemes.
- [ ] Create `receipt_formatter.dart` with Indian comma grouping (`₹1,23,456`) and message builders.
- [ ] Create `whatsapp_service.dart` with `+91` sanitization and fallback handling.
- [ ] Build `ReceiptCardWidget` matching `#635BDB` and `#F5F7FB` design tokens.
- [ ] Add `"Remind"` button to `Overdue` cards and `Member Details`.
- [ ] Add `"Share Receipt on WhatsApp"` button to `SuccessScreen` and `Payment History`.
- [ ] Test on physical Android device with both WhatsApp Messenger and WhatsApp Business.
