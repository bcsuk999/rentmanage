import 'package:url_launcher/url_launcher.dart';

import 'phone.dart';

/// Opens the device dialer for a member's mobile number.
class PhoneDialer {
  PhoneDialer._();

  /// Strips [rawPhone] down to a 10-digit Indian mobile and opens the dialer as
  /// `tel:+91XXXXXXXXXX` so the call works from any country. Returns false when
  /// the number is unusable or no dialer can be launched.
  static Future<bool> dial(String? rawPhone) async {
    if (rawPhone == null) return false;
    final local = normalizeIndianMobile(rawPhone);
    if (local == null) return false;
    final uri = Uri(scheme: 'tel', path: '+91$local');
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
