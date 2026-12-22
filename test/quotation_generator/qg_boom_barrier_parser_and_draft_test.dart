// test/quotation_generator/qg_boom_barrier_parser_and_draft_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/features/quotation_generator/models/boom_barrier_line_item.dart';
import 'package:salesapp/features/quotation_generator/models/boom_barrier_proposal_draft.dart';
import 'package:salesapp/features/quotation_generator/models/deal_quotation_item.dart';
import 'package:salesapp/features/quotation_generator/models/qg_product_profile.dart';
import 'package:salesapp/features/quotation_generator/services/qg_boom_barrier_item_parser.dart';

DealQuotationItem _createDeal({
  required String id,
  required String productName,
  required List<Map<String, dynamic>> items,
  double subtotal = 60000,
  double grandTotal = 70800,
}) {
  return DealQuotationItem(
    id: id,
    quotationNumber: 'SD/SS/25-26/442',
    status: 'confirmed',
    revision: 1,
    orderDate: DateTime(2026, 9, 23),
    createdAt: DateTime(2026, 9, 23),
    updatedAt: DateTime(2026, 9, 23),
    customerName: 'Ms. Nrv Enterprises',
    customerPhone: '8652825848',
    customerAddress: 'Diva Thane Maharashtra',
    salesmanName: 'Sagar Farate (Rahul)',
    salesmanPhone: '7588874019',
    subtotal: subtotal,
    supplementarySubtotal: 0,
    cgstAmount: 5400,
    sgstAmount: 5400,
    igstAmount: 0,
    grandTotal: grandTotal,
    cgstRate: 9,
    sgstRate: 9,
    igstRate: 0,
    lineItems: items,
    supplementaryTerms: const [],
    paymentTerms: const [
      {'percentage': 80, 'term': 'Advance'},
      {'percentage': 20, 'term': 'Against Delivery & Installation'},
    ],
    productName: productName,
  );
}

void main() {
  group('Milestone B3: Item Parser Tests', () {
    test('Parses complete reference quotation lines and detects IZ-2001', () {
      final deal = _createDeal(
        id: 'deal-1',
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'Sefdor Boom Barriers Basic Model- IZ-2001',
            'qty': 1,
            'unit_price': 45000,
            'amount': 45000,
          },
          {
            'description': 'Arm Rest Stand:-',
            'qty': 1,
            'unit_price': 1500,
            'amount': 1500,
          },
          {
            'description': 'Photo Cell Pair:-',
            'qty': 1,
            'unit_price': 1500,
            'amount': 1500,
          },
          {
            'description': 'Transportation:-',
            'qty': 1,
            'unit_price': 5000,
            'amount': 5000,
          },
          {
            'description': 'Installation:-',
            'qty': 1,
            'unit_price': 7000,
            'amount': 7000,
          },
          {
            'description': 'Wiring:-',
            'qty': 1,
            'unit_price': 0,
            'amount': 0,
          },
          {
            'description': 'Civil Works:-',
            'qty': 1,
            'unit_price': 0,
            'amount': 0,
          },
        ],
      );

      final parseResult = QgBoomBarrierItemParser.parse(deal);

      expect(parseResult.detectedModelNo, 'IZ-2001');
      expect(parseResult.hasLpr, isFalse);
      expect(parseResult.lineItems.length, 7);

      // Verify base item inclusions
      final barrierItem = parseResult.lineItems.first;
      expect(barrierItem.modelNo, 'IZ-2001');
      expect(barrierItem.inclusions.length, 4);
      expect(barrierItem.inclusions, contains('1)Manual Push Button'));
      expect(barrierItem.inclusions, contains('All above:- Included'));

      // Preserve accessories exactly when they are present on the deal.
      expect(parseResult.lineItems.any((i) => i.description.contains('Arm Rest Stand')), isTrue);
      expect(parseResult.lineItems.any((i) => i.description.contains('Photo Cell Pair')), isTrue);
      expect(parseResult.lineItems.any((i) => i.description.contains('Transportation')), isTrue);
      expect(parseResult.lineItems.any((i) => i.description.contains('Installation')), isTrue);
      expect(parseResult.lineItems.any((i) => i.description.contains('Wiring') && i.isExtra), isTrue);
      expect(parseResult.lineItems.any((i) => i.description.contains('Civil Works') && i.isExtra), isTrue);
      // Verify Extra rows
      expect(parseResult.lineItems[5].isExtra, isTrue);
      expect(parseResult.lineItems[6].isExtra, isTrue);
    });

    test('Single-line deal never adds unquoted accessories or charges', () {
      final deal = _createDeal(
        id: 'deal-2',
        subtotal: 52000,
        grandTotal: 61360,
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'Sefdor Boom Barrier IZ-2026',
            'qty': 1,
            'unit_price': 52000,
            'amount': 52000,
          },
        ],
      );

      final parseResult = QgBoomBarrierItemParser.parse(deal);

      expect(parseResult.detectedModelNo, 'IZ-2026');
      final item = parseResult.lineItems.single;
      expect(item.modelNo, 'IZ-2026');
      expect(item.description, 'Sefdor Boom Barrier IZ-2026');
      expect(item.qty, 1);
      expect(item.rate, 52000);
      expect(item.price, 52000);
      expect(item.isExtra, isFalse);
      final draft = BoomBarrierProposalDraft.fromDealQuotation(deal);
      expect(draft.items, hasLength(1));
      expect(draft.subtotal, 52000);
      expect(draft.gstAmount, 9360);
      expect(draft.grandTotal, 61360);
    });

    test('Detects LPR / NPRS accessory when mentioned in deal items', () {
      final deal = _createDeal(
        id: 'deal-3',
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'IZ-2004 Barrier',
            'qty': 1,
            'unit_price': 48000,
            'amount': 48000,
          },
          {
            'description': 'Number Plate Recognition System (NPRS)',
            'qty': 1,
            'unit_price': 75000,
            'amount': 75000,
          },
        ],
      );

      final parseResult = QgBoomBarrierItemParser.parse(deal);

      expect(parseResult.detectedModelNo, 'IZ-2004');
      expect(parseResult.hasLpr, isTrue);
    });
  });

  group('Milestone B3: Draft Model & Serialization Tests', () {
    test('Constructs initial draft from deal quotation correctly', () {
      final deal = _createDeal(
        id: 'deal-1',
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'Sefdor Boom Barriers Basic Model- IZ-2001',
            'qty': 1,
            'unit_price': 45000,
            'amount': 45000,
          },
        ],
      );

      final profile = QgProductProfile.defaultBoomBarrier();
      final draft = BoomBarrierProposalDraft.fromDealQuotation(deal, profile);

      expect(draft.quotationId, 'deal-1');
      expect(draft.customerName, 'Ms. Nrv Enterprises');
      expect(draft.customerPhone, '8652825848');
      expect(draft.primaryModelNo, 'IZ-2001');
      expect(draft.barrierSpecs.length, 10);
      // Keep the editable spec defaults, but hide them for a barrier without LPR.
      expect(draft.includeLprSpecs, isFalse);
      expect(BoomBarrierProposalDraft.fromJson(draft.toJson()).includeLprSpecs, isFalse);
      expect(draft.lprSpecs.length, 9);
      expect(draft.notes.length, 7);
      expect(draft.terms.length, 7);
      expect(draft.paymentSentence, '80% Advance, 20% Against Delivery & Installation');
      expect(draft.bankAccountName, 'INSIYA TRADING CORPORATION');
      expect(draft.atActualCharges.length, 1);
      expect(draft.atActualCharges.first.total, 'At Actual');
    });

    test('Round-trip JSON serialization preserves all draft state', () {
      final deal = _createDeal(
        id: 'deal-json',
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'Sefdor Boom Barriers Basic Model- IZ-2001',
            'qty': 1,
            'unit_price': 45000,
            'amount': 45000,
          },
          {
            'description': 'Arm Rest Stand:-',
            'qty': 1,
            'unit_price': 1500,
            'amount': 1500,
          },
        ],
      );

      final draft = BoomBarrierProposalDraft.fromDealQuotation(deal);
      final json = draft.toJson();
      final restored = BoomBarrierProposalDraft.fromJson(json);

      expect(restored.quotationId, draft.quotationId);
      expect(restored.quotationNumber, draft.quotationNumber);
      expect(restored.customerName, draft.customerName);
      expect(restored.subtotal, draft.subtotal);
      expect(restored.gstAmount, draft.gstAmount);
      expect(restored.grandTotal, draft.grandTotal);
      expect(restored.items.length, draft.items.length);
      expect(restored.atActualCharges.length, draft.atActualCharges.length);
      expect(restored.barrierSpecs.length, draft.barrierSpecs.length);
      expect(restored.lprSpecs.length, draft.lprSpecs.length);
      expect(restored.notes, draft.notes);
      expect(restored.terms, draft.terms);
    });

    test('recalculateTotals dynamically updates amounts after line item edits', () {
      final deal = _createDeal(
        id: 'deal-recalc',
        productName: 'Boom Barrier',
        items: [
          {
            'description': 'Sefdor Boom Barriers Basic Model- IZ-2001',
            'qty': 1,
            'unit_price': 45000,
            'amount': 45000,
          },
        ],
      );

      final draft = BoomBarrierProposalDraft.fromDealQuotation(deal);
      final originalGrandTotal = draft.grandTotal;

      // Add another paid accessory
      draft.items.add(
        const BoomBarrierLineItem(
          srNo: 10,
          description: 'Extra Loop Detector',
          qty: 2,
          rate: 2500,
          price: 5000,
        ),
      );

      draft.recalculateTotals();

      expect(draft.grandTotal, greaterThan(originalGrandTotal));
      expect(draft.grandTotal, draft.subtotal + (draft.subtotal * 0.18).roundToDouble());
    });

    test('User Req 1: Empty words and placeholder :- lines are filtered out', () {
      final deal = _createDeal(
        id: 'deal-empty-words',
        productName: 'Boom Barrier',
        items: [
          {'description': 'Sefdor Boom Barriers Basic Model- IZ-2001', 'qty': 1, 'unit_price': 45000, 'amount': 45000},
          {'description': ':-', 'qty': 1, 'unit_price': 0, 'amount': 0},
          {'description': '-', 'qty': 1, 'unit_price': 0, 'amount': 0},
          {'description': '', 'qty': 1, 'unit_price': 0, 'amount': 0},
          {'description': '  ', 'qty': 1, 'unit_price': 0, 'amount': 0},
          {'description': 'Arm Rest Stand:-', 'qty': 1, 'unit_price': 1500, 'amount': 1500},
        ],
      );

      final parseResult = QgBoomBarrierItemParser.parse(deal);
      // Ensure no item has ':-' or '-' or empty description
      for (final item in parseResult.lineItems) {
        expect(item.description.trim(), isNot(equals(':-')));
        expect(item.description.trim(), isNot(equals('-')));
        expect(item.description.trim(), isNotEmpty);
      }
    });

    test('User Req 2: Fetches model from deal and sets model-specific specs, conditional LPR', () {
      // Test A: IZ-2026 deal WITHOUT LPR
      final deal2026 = _createDeal(
        id: 'deal-2026',
        productName: 'Boom Barrier IZ-2026',
        items: [
          {'description': 'Boom Barrier Model IZ-2026 Commercial', 'qty': 1, 'unit_price': 55000, 'amount': 55000},
        ],
      );
      final draft2026 = BoomBarrierProposalDraft.fromDealQuotation(deal2026);
      expect(draft2026.primaryModelNo, 'IZ-2026');
      expect(draft2026.includeLprSpecs, isFalse);
      // Verify IZ-2026 specific specifications
      final motorPowerSpec2026 = draft2026.barrierSpecs.firstWhere((s) => s['label'] == 'Motor Power');
      expect(motorPowerSpec2026['value'], contains('Brushless DC'));

      // Test B: IZ-2004 deal WITH LPR / NPRS
      final deal2004WithLpr = _createDeal(
        id: 'deal-2004-lpr',
        productName: 'Boom Barrier with NPRS Camera',
        items: [
          {'description': 'Boom Barrier Model IZ-2004 Heavy Duty', 'qty': 1, 'unit_price': 65000, 'amount': 65000},
          {'description': 'NPRS Camera System with LPR software', 'qty': 1, 'unit_price': 40000, 'amount': 40000},
        ],
      );
      final draft2004 = BoomBarrierProposalDraft.fromDealQuotation(deal2004WithLpr);
      expect(draft2004.primaryModelNo, 'IZ-2004');
      expect(draft2004.includeLprSpecs, isTrue);
      // Verify IZ-2004 specific specifications
      final motorPowerSpec2004 = draft2004.barrierSpecs.firstWhere((s) => s['label'] == 'Motor Power');
      expect(motorPowerSpec2004['value'], contains('120W AC'));
      // Verify LPR specs are populated
      expect(draft2004.lprSpecs, isNotEmpty);
      final accSpec = draft2004.lprSpecs.firstWhere((s) => s['label'] == 'Identification accuracy');
      expect(accSpec['value'], contains('99.5%'));
    });

    test('User Req 3: Preserves image overrides (cover, stamp, gallery) across JSON serialization', () {
      final deal = _createDeal(
        id: 'deal-images',
        productName: 'Boom Barrier',
        items: [
          {'description': 'Sefdor Boom Barriers Basic Model- IZ-2001', 'qty': 1, 'unit_price': 45000, 'amount': 45000},
        ],
      );

      final draft = BoomBarrierProposalDraft.fromDealQuotation(deal);
      draft.coverImagePath = 'https://supabase.co/storage/v1/object/public/quotations/custom_cover.png';
      draft.stampPath = 'https://supabase.co/storage/v1/object/public/branding/custom_stamp.png';
      draft.galleryIz2001Path = 'https://supabase.co/storage/v1/object/public/products/custom_iz2001.png';
      draft.galleryIz2026Path = 'https://supabase.co/storage/v1/object/public/products/custom_iz2026.png';
      draft.galleryIz2004Path = 'https://supabase.co/storage/v1/object/public/products/custom_iz2004.png';
      draft.galleryNprsPath = 'https://supabase.co/storage/v1/object/public/products/custom_nprs.png';

      final json = draft.toJson();
      final restored = BoomBarrierProposalDraft.fromJson(json);

      expect(restored.coverImagePath, draft.coverImagePath);
      expect(restored.stampPath, draft.stampPath);
      expect(restored.galleryIz2001Path, draft.galleryIz2001Path);
      expect(restored.galleryIz2026Path, draft.galleryIz2026Path);
      expect(restored.galleryIz2004Path, draft.galleryIz2004Path);
      expect(restored.galleryNprsPath, draft.galleryNprsPath);
    });
  });
}
