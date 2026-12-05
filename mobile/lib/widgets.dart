import 'dart:async';

import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'motion.dart';
import 'status_colors.dart';

/// Shared PRD components: pills, progress, skeletons, state panels, toasts.

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.text,
    required this.color,
    required this.soft,
  });

  final String text;
  final Color color;
  final Color soft;

  factory StatusPill.member(String status) => StatusPill(
    text: displayStatus(status),
    color: memberStatusColor(status),
    soft: memberStatusSoft(status),
  );

  factory StatusPill.room(String status) => StatusPill(
    text: status,
    color: roomStatusColor(status),
    soft: roomStatusSoft(status),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }
}

class ThinProgress extends StatelessWidget {
  const ThinProgress({super.key, required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: 6,
        color: color,
        backgroundColor: AppColors.border,
      ),
    );
  }
}

/// Compact member rent row used on room cards and detail screens.
/// A single customer row in the Khata-style list: soft initial avatar, name with
/// a quiet meta line, and the balance pinned right with a small caption above it.
///
/// Deliberately has no background or border of its own — the caller supplies the
/// white surface and the hairline dividers, so a group of rows reads as one list
/// (rooms) or as a standalone ledger (room details) without changing the widget.
class MemberRow extends StatelessWidget {
  const MemberRow({
    super.key,
    required this.name,
    required this.status,
    required this.rent,
    required this.paid,
    required this.pending,
    this.avatarUrl,
    this.subtitle,
    this.dueDate,
    this.dateLabel = 'Due date',
    this.onTap,
  });

  final String name;
  final String status;
  final double rent;
  final double paid;
  final double pending;

  /// Signed URL of the member's photo; the initial avatar is the fallback.
  final String? avatarUrl;
  final String? subtitle;
  final DateTime? dueDate;
  final String dateLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = memberStatusColor(status);
    final empty = rent <= 0 && paid <= 0 && pending <= 0;
    final amountColor = empty
        ? AppColors.secondaryText
        : (pending > 0 ? color : AppColors.success);
    final caption = empty
        ? 'No period'
        : (pending <= 0 ? '' : displayStatus(status));
    // No "paid of rent" line: the amount on the right already says what is
    // owed, so the row keeps only the phone number (when given) and the date.
    final meta = [
      if (subtitle != null && subtitle!.isNotEmpty) subtitle!,
      if (empty) 'No rent period this month',
    ].join(' · ');

    return PressScale(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: AppColors.skySoft,
                foregroundImage: avatarUrl == null || avatarUrl!.isEmpty
                    ? null
                    : NetworkImage(avatarUrl!),
                onForegroundImageError: avatarUrl == null || avatarUrl!.isEmpty
                    ? null
                    : (_, _) {},
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.sky,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.mainText,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.secondaryText,
                          fontSize: 10.5,
                          height: 1.15,
                        ),
                      ),
                    if (dueDate != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$dateLabel : ${fmtDateMedium(dueDate!)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.secondaryText,
                          fontSize: 9.5,
                          height: 1.15,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (caption.isNotEmpty) ...[
                    Text(
                      caption,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 9.5,
                        height: 1.1,
                        letterSpacing: 0.1,
                      ),
                    ),
                    const SizedBox(height: 1),
                  ],
                  Text(
                    empty ? '—' : (pending <= 0 ? 'Paid' : inr(pending)),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: amountColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
              if (onTap != null) ...[
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: AppColors.secondaryText,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SummaryMetric extends StatelessWidget {
  const SummaryMetric({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
    this.compact = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  /// Small corner icon with lighter, tighter text (home page tiles).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: PopInValue(
            value: value,
            style:
                (compact
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.titleSmall)
                    ?.copyWith(
                      fontWeight: compact ? FontWeight.w500 : FontWeight.w800,
                      fontSize: compact ? 14 : null,
                      color: AppColors.mainText,
                    ),
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.secondaryText,
            fontSize: 10,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );

    if (!compact) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                // Value + label centred on both axes inside the card.
                child: text,
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: PopInValue(
                value: value,
                style: (theme.textTheme.bodyMedium)?.copyWith(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                  color: AppColors.mainText,
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 10, color: color),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.secondaryText,
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One figure inside [SplitSummaryCard]: the value on top, then the icon to
/// the left of the label at the same size as the label text.
class SplitSummaryFigure {
  const SplitSummaryFigure({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;
}

/// Single card showing two or three figures separated by `|` dividers. Used
/// on the dashboard, room details and overdue page so money reads the same.
class SplitSummaryCard extends StatelessWidget {
  const SplitSummaryCard({
    super.key,
    required this.left,
    required this.right,
    this.third,
  });

  final SplitSummaryFigure left;
  final SplitSummaryFigure right;

  /// Optional third figure, used by the dashboard's three-up summaries.
  final SplitSummaryFigure? third;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final figures = <SplitSummaryFigure>[left, right, ?third];
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            for (var i = 0; i < figures.length; i++) ...[
              if (i > 0)
                Container(width: 1, height: 34, color: AppColors.border),
              Expanded(child: _figure(theme, figures[i])),
            ],
          ],
        ),
      ),
    );
  }

  Widget _figure(ThemeData theme, SplitSummaryFigure f) {
    const labelSize = 10.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            f.value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: f.color,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(f.icon, size: labelSize, color: AppColors.secondaryText),
            const SizedBox(width: 4),
            Text(
              f.label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
                fontSize: labelSize,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class SkeletonBlock extends StatefulWidget {
  const SkeletonBlock({
    super.key,
    required this.height,
    this.width = double.infinity,
    this.radius = 12,
  });

  final double height;
  final double width;
  final double radius;

  @override
  State<SkeletonBlock> createState() => _SkeletonBlockState();
}

class _SkeletonBlockState extends State<SkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(
        height: widget.height,
        width: widget.width,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final x = -1.5 + _c.value * 3;
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: const [
                    AppColors.skeleton,
                    Color(0xFFF1F4FA),
                    AppColors.skeleton,
                  ],
                  stops: const [0.15, 0.5, 0.85],
                  begin: Alignment(x, 0),
                  end: Alignment(x + 1, 0),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Rooms-shaped loading placeholders (no layout shift vs real content).
class SkeletonRooms extends StatelessWidget {
  const SkeletonRooms({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        SkeletonBlock(height: 48),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: SkeletonBlock(height: 96)),
            SizedBox(width: 12),
            Expanded(child: SkeletonBlock(height: 96)),
          ],
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: SkeletonBlock(height: 96)),
            SizedBox(width: 12),
            Expanded(child: SkeletonBlock(height: 96)),
          ],
        ),
        SizedBox(height: 12),
        SkeletonBlock(height: 150),
        SizedBox(height: 12),
        SkeletonBlock(height: 150),
      ],
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.meeting_room_outlined,
                size: 36,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.secondaryText,
              ),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              PressScale(
                enabled: onAction != null,
                child: FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({
    super.key,
    required this.message,
    required this.onRetry,
    this.onUseCached,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onUseCached;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                color: AppColors.dangerSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.wifi_off_outlined,
                size: 36,
                color: AppColors.danger,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Connection Error',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 16),
            PressScale(
              child: FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ),
            if (onUseCached != null) ...[
              const SizedBox(height: 8),
              PressScale(
                child: OutlinedButton(
                  onPressed: onUseCached,
                  child: const Text('Use Cached Data'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// App-wide toast. It paints above the navigator (see [TopToastHost] in
/// main.dart), so a message raised on any page — including sign-in — drops in
/// from the top of the screen instead of appearing under the page chrome.
class _Toast {
  const _Toast({
    required this.message,
    required this.error,
    required this.seq,
    this.successBackground = false,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final bool error;
  final int seq;
  final bool successBackground;
  final String? actionLabel;
  final VoidCallback? onAction;
}

final ValueNotifier<_Toast?> _toast = ValueNotifier<_Toast?>(null);
final ValueNotifier<bool> _offlineStatus = ValueNotifier(false);
final ValueNotifier<int> globalConnectionRestored = ValueNotifier(0);
int _toastSeq = 0;

void showGlobalOfflineStatus() {
  _offlineStatus.value = true;
}

void clearGlobalOfflineStatus() {
  _offlineStatus.value = false;
}

void notifyGlobalConnectionRestored() {
  globalConnectionRestored.value++;
}

void _showToast(
  BuildContext? context,
  String message, {
  required bool error,
  bool successBackground = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _toast.value = _Toast(
    message: message,
    error: error,
    seq: ++_toastSeq,
    successBackground: successBackground,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Green success toast, only after server-confirmed writes.
void toastOk(BuildContext? context, String message) {
  _showToast(context, message, error: false);
}

/// Red toast for failed requests and blocked actions.
void toastError(
  BuildContext? context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _showToast(
    context,
    message,
    error: true,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Global toast helper that can be called without a BuildContext.
void showGlobalToast(
  String message, {
  bool error = false,
  bool successBackground = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _showToast(
    null,
    message,
    error: error,
    successBackground: successBackground,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Sits above the app's navigator and renders the current toast as a black
/// banner that slides and fades in from the top, then fades out again.
class TopToastHost extends StatefulWidget {
  const TopToastHost({super.key, required this.child});

  final Widget child;

  @override
  State<TopToastHost> createState() => _TopToastHostState();
}

class _TopToastHostState extends State<TopToastHost> {
  Timer? _hideTimer;
  _Toast? _visible;

  @override
  void initState() {
    super.initState();
    _toast.addListener(_onToast);
    _offlineStatus.addListener(_onOfflineStatusChanged);
  }

  void _onOfflineStatusChanged() {
    if (_offlineStatus.value) {
      _hideTimer?.cancel();
      _visible = null;
    }
    if (mounted) setState(() {});
  }

  void _onToast() {
    final next = _toast.value;
    if (next == null) return;
    _hideTimer?.cancel();
    setState(() => _visible = next);
    _hideTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _visible = null);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toast.removeListener(_onToast);
    _offlineStatus.removeListener(_onOfflineStatusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toast = _offlineStatus.value ? null : _visible;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: MotionDuration.fast,
              switchInCurve: MotionCurve.smoothOut,
              switchOutCurve: MotionCurve.easeOut,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.45),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _offlineStatus.value
                  ? const _OfflineBanner(key: ValueKey('offline-banner'))
                  : toast == null
                  ? const SizedBox.shrink()
                  : _ToastBanner(key: ValueKey(toast.seq), toast: toast),
            ),
          ),
        ),
      ],
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Color(0xFF9A3412),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: kToolbarHeight),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.wifi_off_outlined, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'No internet connection. Connecting...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToastBanner extends StatelessWidget {
  const _ToastBanner({super.key, required this.toast});

  final _Toast toast;

  @override
  Widget build(BuildContext context) {
    // Material gives the banner text a proper ancestor (no debug yellow
    // underline) and paints the full-width black band flush with the top edge.
    return Material(
      color: toast.successBackground
          ? const Color(0xFF15803D)
          : const Color(0xF2000000),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kToolbarHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  toast.error
                      ? Icons.error_outline
                      : Icons.check_circle_outline,
                  color: toast.error
                      ? const Color(0xFFF87171)
                      : toast.successBackground
                      ? Colors.white
                      : const Color(0xFF4ADE80),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    toast.message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
                if (toast.actionLabel != null) const SizedBox(width: 8),
                if (toast.actionLabel != null)
                  TextButton(
                    onPressed: toast.onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      toast.actionLabel!,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
