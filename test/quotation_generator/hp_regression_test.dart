// test/quotation_generator/hp_regression_test.dart

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/features/quotation_generator/services/pdf_quotation_builder.dart';
import 'package:salesapp/features/quotation_generator/models/price_row.dart';
import 'hp_golden_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Heat Pump Proposal Golden Regression Test (>= 99.9% Similarity)', () {
    // v2 includes line GST, the generator footer and inline specifications.
    // The original hp_baseline remains archived. Never write either set here.
    final baselineDir = Directory('test/quotation_generator/goldens/hp_v2');
    final scratchDir = Directory('scratch/hp_regression');

    setUpAll(() {
      expect(
        baselineDir.existsSync(),
        isTrue,
        reason: 'Baseline directory must exist before running regression test',
      );
      if (!scratchDir.existsSync()) {
        scratchDir.createSync(recursive: true);
      }
    });

    for (final entry in HpGoldenFixtures.allFixtures.entries) {
      final key = entry.key;
      final quotation = entry.value;

      test('Regression check for Heat Pump fixture: $key', () async {
        final baselinePdf = File('${baselineDir.path}/$key.pdf');
        expect(
          baselinePdf.existsSync(),
          isTrue,
          reason: 'Baseline PDF must exist for fixture: $key',
        );

        // 1. Re-render PDF using the current code
        final pdfBytes = await PdfQuotationBuilder.buildQuotationPdf(
          quotation,
          HpGoldenFixtures.settings,
        );
        expect(pdfBytes, isNotNull);

        final testPdf = File('${scratchDir.path}/$key.pdf');
        testPdf.writeAsBytesSync(pdfBytes);

        // Independently check the commercial details so updating a reference
        // cannot silently bless a duplicate charge or the wrong model.
        final expected = {
          'pages': key == 'hp_with_tank_38kw' ? 7 : 6,
          'reference': quotation.quoteRefNo,
          'subtotal': quotation.subtotal,
          'gst': quotation.gstAmount,
          'total': quotation.grandTotal,
          'extras': [
            for (final row in quotation.priceRows)
              if (row.status == PriceRowStatus.extra) row.description,
          ],
          'model': key == 'tank_only'
              ? null
              : quotation.allInOneModel?.modelName ??
                  quotation.poolModel?.modelName ??
                  quotation.model.modelName,
        };

        // 2. Also require identical page text and >= 99.9% visual similarity.
        final result = Process.runSync('python', [
          'tools/quotation_generator/compare_hp_regression.py',
          baselinePdf.path,
          testPdf.path,
          '99.9',
          jsonEncode(expected),
        ], environment: {'PYTHONUTF8': '1'});

        print(result.stdout);
        if (result.stderr.toString().isNotEmpty) {
          print('STDERR: ${result.stderr}');
        }

        expect(
          result.exitCode,
          equals(0),
          reason: 'Regression detected for fixture: $key\nOutput: ${result.stdout}\nError: ${result.stderr}',
        );
      });
    }
  });
}
