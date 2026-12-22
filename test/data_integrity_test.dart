import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:salesapp/core/models/profile.dart';
import 'package:salesapp/core/models/user_role.dart';
import 'package:salesapp/core/providers/connectivity_provider.dart';
import 'package:salesapp/core/providers/supabase_provider.dart';
import 'package:salesapp/features/auth/providers/auth_provider.dart';
import 'package:salesapp/features/customer_app/data/providers/app_providers.dart'
    as portal;
import 'package:salesapp/features/customer_app/features/profile/screens/profile_screen.dart';
import 'package:salesapp/features/customer_app/features/services/screens/amc_avail_screen.dart';
import 'package:salesapp/features/customers/screens/create_customer_screen.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salesapp/core/services/offline_queue_service.dart';
import 'package:salesapp/features/customer_app/data/repositories/app_repositories.dart';
import 'package:salesapp/features/customer_app/data/repositories/amc_checkout.dart';
import 'package:salesapp/features/customer_app/data/models/amc_coverage.dart';
import 'package:salesapp/features/customers/providers/customers_provider.dart';
import 'package:salesapp/features/quotation_generator/models/boom_barrier_proposal_draft.dart';
import 'package:salesapp/features/quotation_generator/models/qg_proposal_draft.dart';
import 'package:salesapp/features/quotation_generator/services/qg_drafts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yet_another_json_isolate/yet_another_json_isolate.dart';

class _InlineCodec implements YAJsonIsolate {
  @override
  String? get debugName => null;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<dynamic> decode(String json) async => jsonDecode(json);
  @override
  Future<String> encode(Object? json) async => jsonEncode(json);
}

class _Online extends StateNotifier<bool> implements NetworkStatusNotifier {
  _Online() : super(true);

  @override
  Future<void> checkConnection() async {}
}

class _PortalAuth extends Fake implements AuthRepository {
  @override
  Stream<String?> get authStateChanges => Stream.value('reader');

  @override
  Future<Map<String, dynamic>> getUserProfile() async => {
        'name': 'CRM Name',
        'savedAddresses': ['One', 'Two']
      };
}

class _TestAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
      id: 'author', appMetadata: {}, userMetadata: {}, aud: '', createdAt: '');
}

class _TestClient extends Fake implements SupabaseClient {
  final SupabaseClient delegate;
  _TestClient(this.delegate);

  @override
  GoTrueClient get auth => _TestAuth();

  @override
  SupabaseQueryBuilder from(String table) => delegate.from(table);
}

SupabaseClient _client(MockClientHandler handler) {
  final client = SupabaseClient(
    'https://example.test',
    'local-test',
    isolate: _InlineCodec(),
    httpClient: MockClient((request) async {
      final result = await handler(request);
      return http.Response.bytes(result.bodyBytes, result.statusCode,
          request: request, headers: result.headers);
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  addTearDown(client.dispose);
  return client;
}

http.Response _json(Object value, {int status = 200, int? count}) =>
    http.Response(jsonEncode(value), status, headers: {
      'content-type': 'application/json',
      if (count != null) 'content-range': '0-0/$count',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final directory = await Directory.systemTemp.createTemp('salesapp-test-');
    Hive.init(directory.path);
    await Hive.openBox('offline_write_queue');
  });
  tearDownAll(Hive.close);

  testWidgets(
      'AMC screen fits small phones and unlinked products cannot take payment',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final client = _TestClient(_client((request) async {
      expect(request.method, 'GET');
      return _json([]);
    }));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        supabaseClientProvider.overrideWithValue(client),
        portal.authRepositoryProvider.overrideWithValue(_PortalAuth()),
        portal.productsProvider.overrideWith((ref) async => []),
      ],
      child: const MaterialApp(home: AmcAvailScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Request AMC from staff'), findsOneWidget);
    expect(find.textContaining('Pay & Avail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('AMC coverage follows the installation, dates and server status', () {
    final purchases = [
      for (final p in ['a', 'b', 'c', 'd', 'e', 'f'])
        {'id': p, 'customer_id': 'customer', 'product_id': p == 'b' ? 'a' : p}
    ];
    final contracts = [
      {'customer_id': 'customer', 'product_id': 'a', 'status': 'active'},
      {
        'customer_id': 'customer',
        'product_id': 'a',
        'pipeline_id': 'b',
        'status': 'pending_setup'
      },
      {
        'customer_id': 'customer',
        'product_id': 'c',
        'status': 'active',
        'end_date': '2025-02-25'
      },
      {
        'customer_id': 'customer',
        'product_id': 'd',
        'status': 'expiring_soon',
        'end_date': '2025-02-26'
      },
      {'customer_id': 'customer', 'product_id': 'd', 'status': 'pending_setup'},
      {
        'customer_id': 'customer',
        'product_id': 'e',
        'status': 'active',
        'start_date': '2025-02-27'
      },
      {
        'customer_id': 'other',
        'pipeline_id': 'f',
        'product_id': 'f',
        'status': 'active'
      },
    ];
    final coverage = AmcCoverage.byPipeline(purchases, contracts,
        now: DateTime(2025, 2, 26, 18));
    expect(coverage.map((k, v) => MapEntry(k, v.status)), {
      'b': 'pending',
      'c': 'expired',
      'd': 'active',
      'e': 'pending',
    });
  });

  test(
      'An unconfirmed AMC insert retains the payment and never automatically retries',
      () async {
    SharedPreferences.setMockInitialValues({});
    final posts = <Map<String, dynamic>>[];
    final client = _TestClient(_client((request) async {
      if (request.method == 'GET') return _json([]);
      posts.add(jsonDecode(request.body) as Map<String, dynamic>);
      throw TimeoutException('ambiguous response');
    }));
    final checkout = AmcCheckout(client, owner: 'author', pipelineId: 'sale');
    Future<String?> submit(String id) => checkout.record(
          payment: id,
          customerId: 'customer',
          catalogProductId: 'catalog',
          amount: 1200,
          plan: 'standard',
          startDate: '2025-01-01',
          endDate: '2026-01-01',
          visits: 2,
          terms: 'test',
        );
    await submit('DEMO_PAYMENT_1');
    await submit('pay_sim_1');
    expect(posts, isEmpty);
    expect(await checkout.pendingPayment(), isNull);
    expect(await submit('pay_example'), isNull);
    expect(await submit('pay_example'), isNull);
    expect(posts.single['pipeline_id'], 'sale');
    expect(posts.single['product_id'], 'catalog');
    expect(posts.single['status'], 'pending_setup');
    expect(posts.single['terms_text'], contains('pay_example'));
    expect(await checkout.pendingPayment(), 'pay_example');
    expect(
        await AmcCheckout(client, owner: 'other', pipelineId: 'sale')
            .pendingPayment(),
        isNull);
  });

  test('Only the server issues the AMC number and confirms activation',
      () async {
    SharedPreferences.setMockInitialValues({});
    var active = false;
    final client = _TestClient(_client((request) async {
      if (request.method == 'GET') {
        return _json([
          {
            'terms_text': 'Plan. Transaction: pay_123. Extra.',
            'status': active ? 'active' : 'pending_setup'
          }
        ]);
      }
      return _json({'amc_number': 'AMC/1'}, status: 201);
    }));
    final checkout = AmcCheckout(client, owner: 'author', pipelineId: 'sale');
    final number = await checkout.record(
        payment: 'pay_123',
        customerId: 'customer',
        catalogProductId: 'catalog',
        amount: 3200,
        plan: 'Plan',
        startDate: '2025-01-01',
        endDate: '2026-01-01',
        visits: 2,
        terms: 'Extra.');
    expect(number, 'AMC/1');
    expect(await checkout.pendingPayment(), 'pay_123');
    active = true;
    expect(await checkout.pendingPayment(), isNull);
  });

  testWidgets(
      'A similar customer requires one confirmation and only one insert',
      (tester) async {
    var inserts = 0;
    final client = _TestClient(_client((request) async {
      if (request.method == 'GET') return _json([]);
      expect(request.method, 'POST');
      inserts++;
      return _json({'id': 'new', 'customer_name': 'Acme'}, status: 201);
    }));
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const CreateCustomerScreen()),
      GoRoute(
          path: '/customers/:id',
          builder: (_, state) => const Text('Customer opened')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        supabaseClientProvider.overrideWithValue(client),
        isOnlineProvider.overrideWith((ref) => _Online()),
        currentProfileProvider.overrideWithValue(Profile(
          id: 'author',
          fullName: 'Sales',
          email: 'sales@example.test',
          roles: const [UserRole.admin],
          isActive: true,
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
        )),
        customerSearchProvider('Acme').overrideWith((ref) async => [
              {'id': 'another', 'customer_name': 'Acme Ltd'}
            ]),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Acme');
    await tester.enterText(fields.at(2), '9876543210');
    await tester.enterText(fields.at(4), 'New address');
    await tester.tap(find.text('Save'));
    // Save stays busy while the duplicate confirmation is on top.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(inserts, 0);
    await tester.tap(find.text('Create New Anyway'));
    await tester.pumpAndSettle();
    expect(inserts, 1);
    expect(find.text('Customer opened'), findsOneWidget);
  });

  testWidgets(
      'Profile display name and default address are scoped to the account',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(ProviderScope(
      overrides: [
        portal.authRepositoryProvider.overrideWithValue(_PortalAuth()),
        portal.productsProvider.overrideWith((ref) async => []),
        currentProfileProvider.overrideWithValue(null),
      ],
      child: const MaterialApp(home: ProfileScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit display name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Local Name');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Local Name'), findsOneWidget);
    final changeDefault = find.byTooltip('Use as default address');
    await tester.ensureVisible(changeDefault);
    await tester.pumpAndSettle();
    await tester.tap(changeDefault);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('customer_addresses_reader'), ['Two', 'One']);
    expect(prefs.getString('customer_display_name_reader'), 'Local Name');
    expect(prefs.getString('customer_display_name_other'), isNull);
  });

  test(
      'Offline replay is single-flight and keeps unknown and other-user entries',
      () async {
    final writes = <String>[];
    final statuses = <SyncStatus>[];
    final client = _TestClient(_client((request) async {
      if (request.method == 'GET') return _json([]);
      final data = jsonDecode(request.body);
      writes.add(data['id']);
      return _json({'id': data['id']}, status: 201);
    }));
    final service = OfflineQueueService(client, onStatus: statuses.add);
    final box = Hive.box('offline_write_queue');
    await box.add({
      'action': 'create_customer',
      'data': {'id': 'other', 'created_by': 'other'}
    });
    await service.queueWrite('create_customer',
        {'id': 'first', 'created_by': 'author', 'phone': '+91 98765-43210'});
    await expectLater(
        service.queueWrite('create_customer',
            {'id': 'second', 'created_by': 'author', 'phone': '9876543210'}),
        throwsStateError);
    await service.queueWrite('future_action', {'id': 'next'});
    await service.queueWrite('create_customer',
        {'id': 'after', 'created_by': 'author', 'phone': '1234567890'});
    final first = service.processQueue();
    expect(identical(first, service.processQueue()), isTrue);
    expect(await first, isFalse);
    expect(writes, ['first', 'after']);
    expect(statuses.last, SyncStatus.error);
    expect(
        service.queue.map((entry) => entry['data']['id']), ['other', 'next']);
  });

  test(
      'Viewing customer pages never creates records or reuses another account cache',
      () async {
    SharedPreferences.setMockInitialValues({
      'customer_session_uid': 'account-a',
      'customer_session_phone': '+91 98765 43210',
    });
    final methods = <String>[];
    final repository =
        SupabaseCustomerRepository(client: _client((request) async {
      methods.add(request.method);
      return _json([]);
    }));
    await repository.getProducts();
    await repository.getServiceRequests();
    await repository.getInvoices();
    await repository.getAdvertisementProducts();
    expect(methods, isNotEmpty);
    expect(methods, everyElement('GET'));
    expect(SupabaseCustomerRepository.cachedProductsFor('account-a'), isEmpty);
    expect(SupabaseCustomerRepository.cachedProductsFor('account-b'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(
        prefs.containsKey('customer_cached_products_json_account-a'), isTrue);
  });

  test(
      'Failed cloud reads keep a newer local draft without replacing product specs',
      () async {
    final methods = <String>[];
    final client = _client((request) async {
      methods.add(request.method);
      return _json({'message': 'unavailable'}, status: 400);
    });
    final draft = QgProposalDraft.fromJson(
        {'quotationId': 'offline', 'remarks': 'newer'});
    expect(await QgDraftsService.saveDraft(draft, client: client), isFalse);
    expect(methods, ['GET']);
    final older = _client((request) async => _json([
          {
            'product_specs': {
              'qg_proposal_draft': {
                'quotationId': 'offline',
                'remarks': 'old',
                'draftUpdatedAt': '2020-01-01'
              }
            }
          }
        ]));
    final restored = await QgDraftsService.loadDraft('offline', client: older);
    expect(restored?.remarks, 'newer');
  });

  test(
      'Draft writes preserve unrelated specifications and use the version read',
      () async {
    final client = _client((request) async {
      if (request.method == 'GET') {
        return _json({
          'updated_at': '2025-01-01T00:00:00Z',
          'product_specs': {
            'custom': 'keep',
            'tank_spec': {'other': 42}
          }
        });
      }
      expect(request.method, 'PATCH');
      expect(
          request.url.queryParameters['updated_at'], 'eq.2025-01-01T00:00:00Z');
      final specs = jsonDecode(request.body)['product_specs'];
      expect(specs['custom'], 'keep');
      expect(specs['tank_spec']['other'], 42);
      expect(specs['tank_spec']['capacity'], 600);
      expect(specs['qg_proposal_draft']['quotationId'], 'online');
      return _json({'id': 'online'});
    });
    final draft = QgProposalDraft.fromJson(
        {'quotationId': 'online', 'hasTank': true, 'tankCapacityLitres': 600});
    expect(await QgDraftsService.saveDraft(draft, client: client), isTrue);
  });

  test('Older draft fields and included charges survive a JSON round trip', () {
    final source = BoomBarrierProposalDraft.fromJson({
      'supplementaryItems': [
        {'quantity': '2', 'unit_price': '1500.50', 'description': 'Cable'},
        {'qty': 1, 'rate': 5000, 'type': 'Included'},
        {'qty': 2, 'rate': 1000, 'amount': 2360},
      ],
    });
    final draft = BoomBarrierProposalDraft.fromJson(
        jsonDecode(jsonEncode(source.toJson())));
    draft.recalculateTotals();
    expect(draft.supplementarySubtotal, 5001);
    expect(draft.gstAmount, 900);
    expect(draft.grandTotal, 5901);
    expect(draft.supplementaryItems.first['description'], 'Cable');
  });

  test('Delayed customer results cannot undo a newer product filter', () async {
    final first = Completer<http.Response>();
    final started = Completer<void>();
    final client = _client((request) async {
      if (!started.isCompleted) {
        started.complete();
        return first.future;
      }
      expect(request.url.queryParameters['sales_pipelines.products.name'],
          'eq.Heat Pump');
      expect(request.url.queryParameters['order'],
          startsWith('customer_name.asc'));
      return _json([
        {'id': 'new', 'customer_name': 'New'}
      ], count: 1);
    });
    final notifier = CustomersNotifier(client, 'author', true);
    addTearDown(notifier.dispose);
    await started.future.timeout(const Duration(seconds: 3));
    await notifier.setFilterAndSort(
        filter: '', sort: 'alphabetical', product: 'Heat Pump');
    first.complete(_json([
      {'id': 'old'}
    ], count: 1));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(notifier.state.value!.single.id, 'new');
    expect(notifier.totalCount, 1);
  });
}
