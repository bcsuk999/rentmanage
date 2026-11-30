import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/phone.dart';

void main() {
  group('normalizeIndianMobile', () {
    test('accepts a plain 10-digit number', () {
      expect(normalizeIndianMobile('9876543210'), '9876543210');
    });

    test('strips +91 and common separators', () {
      expect(normalizeIndianMobile('+91 98765-43210'), '9876543210');
      expect(normalizeIndianMobile('+91 (98765) 43210'), '9876543210');
      expect(normalizeIndianMobile('919876543210'), '9876543210');
    });

    test('strips 0091 and a leading STD zero', () {
      expect(normalizeIndianMobile('0091 98765 43210'), '9876543210');
      expect(normalizeIndianMobile('09876543210'), '9876543210');
    });

    test('rejects numbers that are not 10-digit Indian mobiles', () {
      expect(normalizeIndianMobile(''), isNull);
      expect(normalizeIndianMobile('12345'), isNull);
      expect(normalizeIndianMobile('+1 212 555 0100'), isNull);
      expect(normalizeIndianMobile('+91 98765432101'), isNull);
    });
  });
}
