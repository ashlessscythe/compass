import 'dart:convert';

import 'package:compass/database/app_database.dart';
import 'package:compass/features/sync/application/sync_providers.dart';
import 'package:compass/features/sync/domain/sync_change.dart';
import 'package:compass/features/sync/infrastructure/sync_api_client.dart';
import 'package:compass/shared/providers/database_provider.dart';
import 'package:compass/shared/providers/repository_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late AppDatabase database;
  late List<http.Request> requests;

  ProviderContainer containerFor(http.Response Function() respond) {
    requests = [];
    final client = MockClient((request) async {
      requests.add(request);
      return respond();
    });
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        syncApiClientProvider.overrideWithValue(
          SyncApiClient(baseUrl: 'https://example.test', httpClient: client),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> signInWithPendingChange(ProviderContainer container) async {
    final store = container.read(syncLocalStoreProvider);
    await store.saveSession(sessionToken: 'tok', userId: 'user-1');
    await store.advanceCursor(
      cursor: '2026-12-01T00:00:00.000Z',
      markInitialComplete: true,
    );
    await store.enqueue(
      entityType: SyncEntityType.location,
      entityId: 'loc-1',
      op: SyncOp.delete,
      updatedAt: DateTime.utc(2026, 12),
    );
  }

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
  });

  test('deletes the account on the server and resets local sync state',
      () async {
    final container = containerFor(
      () => http.Response(jsonEncode({'ok': true}), 200),
    );
    await signInWithPendingChange(container);

    final error =
        await container.read(syncAuthControllerProvider).deleteAccount();

    expect(error, isNull);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/api/sync/account');
    expect(requests.single.headers['Authorization'], 'Bearer tok');

    final store = container.read(syncLocalStoreProvider);
    final state = await store.readState();
    expect(state.sessionToken, isNull);
    expect(state.userId, isNull);
    expect(state.hasCompletedInitialSync, isFalse);
    expect(state.cursor, '1970-01-01T00:00:00.000Z');
    expect(await store.pendingChanges(), isEmpty);
  });

  test('keeps the session when the server fails to delete', () async {
    final container = containerFor(
      () => http.Response(jsonEncode({'ok': false, 'message': 'Nope'}), 500),
    );
    await signInWithPendingChange(container);

    final error =
        await container.read(syncAuthControllerProvider).deleteAccount();

    expect(error, 'Nope');
    final state = await container.read(syncLocalStoreProvider).readState();
    expect(state.sessionToken, 'tok');
  });

  test('an expired session asks the user to sign in again', () async {
    final container = containerFor(
      () => http.Response(jsonEncode({'ok': false}), 401),
    );
    await signInWithPendingChange(container);

    final error =
        await container.read(syncAuthControllerProvider).deleteAccount();

    expect(error, contains('Sign in again'));
    final state = await container.read(syncLocalStoreProvider).readState();
    expect(state.sessionToken, isNull);
  });
}
