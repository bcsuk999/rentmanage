import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Glass-style illustration assets shared across the app. Every file is a
/// 96x96 viewBox and scales cleanly to any of the sizes below.
class GlassAssets {
  GlassAssets._();

  static const successTick = 'assets/glass/glass_success_tick.svg';
  static const pendingTick = 'assets/glass/glass_pending_tick.svg';
  static const overdueAlert = 'assets/glass/glass_overdue_alert.svg';
  static const whatsappShare = 'assets/glass/glass_whatsapp_share.svg';
  static const receiptRupee = 'assets/glass/glass_receipt_rupee.svg';
  static const saveChanges = 'assets/glass/glass_save_changes.svg';
  static const roomKey = 'assets/glass/glass_room_key.svg';
}

/// Bottom-navigation marks: one plain line icon and one glass-filled active
/// icon per tab.
class NavAssets {
  NavAssets._();

  static const roomsInactive = 'assets/nav/nav_rooms_inactive.svg';
  static const roomsActive = 'assets/nav/nav_rooms_active.svg';
  static const overdueInactive = 'assets/nav/nav_overdue_inactive.svg';
  static const overdueActive = 'assets/nav/nav_overdue_active.svg';
  static const accountInactive = 'assets/nav/nav_account_inactive.svg';
  static const accountActive = 'assets/nav/nav_account_active.svg';
}

/// Empty-state spot illustrations, drawn at 140x140 by [GlassEmptySpot].
class EmptyAssets {
  EmptyAssets._();

  static const noRooms = 'assets/empty/empty_no_rooms.svg';
  static const noMembers = 'assets/empty/empty_no_members.svg';
  static const noOverdue = 'assets/empty/empty_no_overdue.svg';
  static const noPayments = 'assets/empty/empty_no_payments.svg';
  static const noSearch = 'assets/empty/empty_no_search.svg';
  static const connectionError = 'assets/empty/empty_connection_error.svg';
}

/// Summary-card marks for the dashboard money and count figures.
class SummaryAssets {
  SummaryAssets._();

  static const collected = 'assets/icons/icon_collected.svg';
  static const due = 'assets/icons/icon_due.svg';
  static const overdue = 'assets/icons/icon_overdue.svg';
  static const expense = 'assets/icons/icon_expense.svg';
  static const records = 'assets/icons/icon_records.svg';
  static const totalRooms = 'assets/icons/icon_total_rooms.svg';
  static const totalMembers = 'assets/icons/icon_total_members.svg';
  static const stillToCollect = 'assets/icons/icon_still_to_collect.svg';
}

/// Action marks for the dashboard toolbar and the shared export sheet.
class ActionAssets {
  ActionAssets._();

  static const homeSearch = 'assets/icons/icon_home_search.svg';
  static const homeDownload = 'assets/icons/icon_home_download.svg';
  static const recordsFilter = 'assets/icons/icon_records_filter.svg';
  static const pdfDownload = 'assets/icons/icon_pdf_download.svg';
  static const excelDownload = 'assets/icons/icon_excel_download.svg';
  static const edit = 'assets/icons/icon_member_edit.svg';
  static const memberLeave = 'assets/icons/icon_member_leave.svg';
  static const delete = 'assets/icons/icon_payment_delete.svg';
  static const call = 'assets/icons/icon_call.svg';
}

/// Leaf-tile icons used on the account menu.
class AccountAssets {
  AccountAssets._();

  static const paymentHistory = 'assets/icons/account_records_leaf.svg';
  static const expenses = 'assets/icons/account_expense_leaf.svg';
  static const vacatedMembers = 'assets/icons/account_vacated_leaf.svg';
  static const changePassword = 'assets/icons/account_password_leaf.svg';
  static const appUpdates = 'assets/icons/account_updates_leaf.svg';

  /// Lavender arc artwork behind the landlord profile card.
  static const profileCardBg = 'assets/icons/landlord_profile_card_bg.svg';
}

/// Expense type marks: one frosted glass tile per type the API accepts
/// (Electricity, Water, Damages, Other).
class ExpenseAssets {
  ExpenseAssets._();

  static const electricity = 'assets/icons/icon_electricity_bill.svg';
  static const water = 'assets/icons/icon_water_bill.svg';
  static const damages = 'assets/icons/icon_damages.svg';
  static const other = 'assets/icons/icon_other_expense.svg';

  /// Asset for an expense type label, falling back to the "Other" mark.
  static String forType(String type) {
    switch (type) {
      case 'Electricity':
        return electricity;
      case 'Water':
        return water;
      case 'Damages':
        return damages;
      default:
        return other;
    }
  }
}

/// Glass avatar bases: sky for members, violet for the landlord.
class AvatarAssets {
  AvatarAssets._();

  static const member = 'assets/icons/avatar_glass_base_sky.svg';
  static const landlord = 'assets/icons/avatar_glass_base_violet.svg';
}

/// Large state illustrations for the app update page.
class StateAssets {
  StateAssets._();

  static const updateAvailable = 'assets/states/state_app_update_available.svg';
  static const appLatest = 'assets/states/state_app_latest.svg';
}

/// Payment method marks: one frosted glass tile per method label the API
/// accepts (Cash, UPI, Bank Transfer, Other).
class PaymentModeAssets {
  PaymentModeAssets._();

  static const cash = 'assets/icons/payment_mode_cash.svg';
  static const upi = 'assets/icons/payment_mode_upi.svg';
  static const bank = 'assets/icons/payment_mode_bank.svg';
  static const other = 'assets/icons/payment_mode_other.svg';

  /// Asset for a payment method label, falling back to the "Other" wallet.
  static String forMethod(String method) {
    switch (method) {
      case 'Cash':
        return cash;
      case 'UPI':
        return upi;
      case 'Bank Transfer':
        return bank;
      default:
        return other;
    }
  }
}

/// Room status marks: one frosted glass tile per status (Empty, Occupied,
/// Maintenance), matching the labels in `roomStatuses`.
class RoomStatusAssets {
  RoomStatusAssets._();

  static const empty = 'assets/icons/room_status_empty.svg';
  static const occupied = 'assets/icons/room_status_occupied.svg';
  static const maintenance = 'assets/icons/room_status_maintenance.svg';

  /// Asset for a room status label, matched case-insensitively.
  static String forStatus(String status) {
    switch (status.toLowerCase()) {
      case 'occupied':
        return occupied;
      case 'maintenance':
        return maintenance;
      default:
        return empty;
    }
  }
}

/// Expense type marks: one frosted glass tile per expense category label
/// (Electricity, Water, Damages, Other).
class ExpenseTypeAssets {
  ExpenseTypeAssets._();

  static const electricity = 'assets/icons/icon_electricity_bill.svg';
  static const water = 'assets/icons/icon_water_bill.svg';
  static const damages = 'assets/icons/icon_damages.svg';
  static const other = 'assets/icons/icon_other_expense.svg';

  /// Asset for an expense type label, falling back to the "Other" document.
  static String forType(String type) {
    switch (type) {
      case 'Electricity':
        return electricity;
      case 'Water':
        return water;
      case 'Damages':
        return damages;
      default:
        return other;
    }
  }
}

/// Renders one glass SVG at an exact square size. Set [semanticLabel] only when
/// the image carries meaning on its own; icon rows keep it decorative.
class GlassAsset extends StatelessWidget {
  const GlassAsset(
    this.asset, {
    super.key,
    required this.size,
    this.semanticLabel,
  });

  final String asset;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      excludeFromSemantics: semanticLabel == null,
      semanticsLabel: semanticLabel,
    );
  }
}

/// 140x140 empty-state spot illustration, exactly as the asset was drawn.
class GlassEmptySpot extends StatelessWidget {
  const GlassEmptySpot(this.asset, {super.key});

  final String asset;

  static const double size = 140;

  @override
  Widget build(BuildContext context) => GlassAsset(asset, size: size);
}
