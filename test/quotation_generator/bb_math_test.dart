// test/quotation_generator/bb_math_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/features/quotation_generator/models/boom_barrier_line_item.dart';
import 'package:salesapp/features/quotation_generator/services/boom_barrier_math.dart';

void main() {
  group('Milestone B3: Boom Barrier Math & Formatting Tests', () {
    test('Calculates financial totals matching reference quotation vector exactly', () {
      final items = [
        const BoomBarrierLineItem(
          srNo: 1,
          description: 'Sefdor Boom Barriers Basic Model- IZ-2001',
          qty: 1,
          rate: 45000,
          price: 45000,
        ),
        const BoomBarrierLineItem(
          srNo: 2,
          description: 'Arm Rest Stand:-',
          qty: 1,
          rate: 1500,
          price: 1500,
        ),
        const BoomBarrierLineItem(
          srNo: 3,
          description: 'Photo Cell Pair:-',
          qty: 1,
          rate: 1500,
          price: 1500,
        ),
        const BoomBarrierLineItem(
          srNo: 4,
          description: 'Transportation:-',
          qty: 1,
          rate: 5000,
          price: 5000,
        ),
        const BoomBarrierLineItem(
          srNo: 5,
          description: 'Installation:-',
          qty: 1,
          rate: 7000,
          price: 7000,
        ),
        const BoomBarrierLineItem(
          srNo: 6,
          description: 'Wiring:-',
          qty: 1,
          rate: 0,
          price: 0,
          isExtra: true,
        ),
        const BoomBarrierLineItem(
          srNo: 7,
          description: 'Civil Works:-',
          qty: 1,
          rate: 0,
          price: 0,
          isExtra: true,
        ),
      ];

      final result = BoomBarrierMath.calculate(items: items, gstPercent: 18.0);

      expect(result.subtotal, 60000.0);
      expect(result.gstPercent, 18.0);
      expect(result.gstAmount, 10800.0);
      expect(result.grandTotal, 70800.0);

      expect(result.formattedSubtotal, '60,000');
      expect(result.formattedGst, '₹ 10,800');
      expect(result.formattedGrandTotal, '₹ 70,800');
      expect(result.amountInWords, 'Rupees Seventy Thousand Eight Hundred Only');
    });

    test('Subtotal grouping keeps paise and omits the currency symbol', () {
      expect(BoomBarrierMath.formatRawOrIndian(1250500.5), '12,50,500.50');
      expect(BoomBarrierMath.formatRawOrIndian(0), '0');
    });

    test('Indian currency words conversion across diverse scales', () {
      expect(
        BoomBarrierMath.numberToIndianWords(0),
        'Rupees Zero Only',
      );
      expect(
        BoomBarrierMath.numberToIndianWords(45000),
        'Rupees Forty Five Thousand Only',
      );
      expect(
        BoomBarrierMath.numberToIndianWords(70800),
        'Rupees Seventy Thousand Eight Hundred Only',
      );
      expect(
        BoomBarrierMath.numberToIndianWords(100000),
        'Rupees One Lakh Only',
      );
      expect(
        BoomBarrierMath.numberToIndianWords(254500),
        'Rupees Two Lakh Fifty Four Thousand Five Hundred Only',
      );
      expect(
        BoomBarrierMath.numberToIndianWords(12500000),
        'Rupees One Crore Twenty Five Lakh Only',
      );
    });

    test('formatIndianCurrencyWithSymbol formats with proper grouping', () {
      expect(BoomBarrierMath.formatIndianCurrencyWithSymbol(70800), '₹ 70,800');
      expect(BoomBarrierMath.formatIndianCurrencyWithSymbol(1000), '₹ 1,000');
      expect(BoomBarrierMath.formatIndianCurrencyWithSymbol(1000000), '₹ 10,00,000');
    });
  });
}
