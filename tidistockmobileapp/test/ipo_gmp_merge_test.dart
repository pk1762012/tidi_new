import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/utils/ipo_gmp_merge.dart';

void main() {
  test(
    'adds unmatched current GMP such as NSE without inventing official data',
    () {
      final merged = buildUnmatchedGmpIpos(
        [
          {'name': 'Hero Motors Limited'},
        ],
        [
          {
            'companyName': 'Hero Motors',
            'status': 'Upcoming',
            'gmpValue': '₹24',
          },
          {
            'companyName': 'NSE',
            'status': 'Upcoming',
            'gmpValue': '₹218',
            'ipoPrice': '₹1785',
            'sourceUpdatedAt': '14 Sept, 08:30',
          },
          {'companyName': 'Old IPO', 'status': 'Closed', 'gmpValue': '₹5'},
        ],
      );

      expect(merged, hasLength(1));
      expect(merged.single['name'], 'NSE');
      expect(merged.single['priceRange'], '1785');
      expect(merged.single['isGmpOnly'], isTrue);
    },
  );

  test(
    'normalizes legal suffixes but avoids unsafe short substring matches',
    () {
      expect(
        ipoCompanyNamesMatch('Manika Plastech Limited', 'Manika Plastech'),
        isTrue,
      );
      expect(ipoCompanyNamesMatch('NSE', 'NS Engineering'), isFalse);
    },
  );
}
