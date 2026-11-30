/// Phone-number normalization for contacts picked from the device address book.
///
/// The API stores exactly 10 digits (see `src/utils/validate.js`), while a
/// saved phone contact can include a country code, separators or an STD prefix.
/// Returns `null` when [value] is not a usable Indian mobile number.
String? normalizeIndianMobile(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 10) return digits;
  if (digits.length == 11 && digits.startsWith('0')) {
    return digits.substring(1);
  }
  if (digits.length == 12 && digits.startsWith('91')) {
    return digits.substring(2);
  }
  if (digits.length == 14 && digits.startsWith('0091')) {
    return digits.substring(4);
  }
  return null;
}
