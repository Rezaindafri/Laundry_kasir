import 'package:flutter_test/flutter_test.dart';
import 'package:laundry_management_system/core/utils/customer_phone.dart';

void main() {
  group('CustomerPhone.normalize', () {
    test('normalizes local, international, and formatted numbers equally', () {
      expect(CustomerPhone.normalize('0812 3456 7890'), '6281234567890');
      expect(CustomerPhone.normalize('+62 (812) 3456-7890'), '6281234567890');
      expect(CustomerPhone.normalize('6281234567890'), '6281234567890');
    });

    test('returns null for blank or invalid values', () {
      expect(CustomerPhone.normalize(null), isNull);
      expect(CustomerPhone.normalize('   '), isNull);
      expect(CustomerPhone.normalize('0812-ABC'), isNull);
    });
  });
}
