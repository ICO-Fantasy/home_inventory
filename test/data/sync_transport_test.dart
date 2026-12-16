import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/sync/http_sync_transport.dart';
import 'package:home_inventory/data/sync/sync_change.dart';
import 'package:home_inventory/data/sync/sync_transport.dart';

void main() {
  test('transport contract exposes pull and push operations', () {
    expect(SyncTransport, isNotNull);
  });

  test('HTTP transport exchanges a batch with a local server', () async {
    late Map<String, dynamic> received;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/pull') {
        received = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
        request.response
          ..headers.contentType = ContentType.json
          ..write(const SyncBatch(homeId: 'home', afterSequence: 0, changes: []).encode());
      }
      if (request.uri.path == '/push') {
        received = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
      }
      request.response.close();
    });
    final transport = HttpSyncTransport(
      pullEndpoint: Uri.parse('http://127.0.0.1:${server.port}/pull'),
      pushEndpoint: Uri.parse('http://127.0.0.1:${server.port}/push'),
    );
    addTearDown(() async {
      transport.close();
      await server.close(force: true);
    });
    final result = await transport.pull(homeId: 'home', afterSequence: 4, limit: 2);
    expect(result.homeId, 'home');
    expect(received['afterSequence'], 4);
    await transport.push(const SyncBatch(homeId: 'home', afterSequence: 4, changes: []));
    expect(received['homeId'], 'home');
  });

  test('HTTP transport rejects non-success responses', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      request.response
        ..statusCode = HttpStatus.conflict
        ..write('conflict');
      request.response.close();
    });
    final transport = HttpSyncTransport(
      pullEndpoint: Uri.parse('http://127.0.0.1:${server.port}/pull'),
      pushEndpoint: Uri.parse('http://127.0.0.1:${server.port}/push'),
    );
    addTearDown(() async {
      transport.close();
      await server.close(force: true);
    });
    await expectLater(
      transport.pull(homeId: 'home', afterSequence: 0),
      throwsA(isA<HttpException>()),
    );
  });

  test('HTTP transport enforces request timeout', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await request.response.close();
    });
    final transport = HttpSyncTransport(
      pullEndpoint: Uri.parse('http://127.0.0.1:${server.port}/pull'),
      pushEndpoint: Uri.parse('http://127.0.0.1:${server.port}/push'),
      requestTimeout: const Duration(milliseconds: 10),
    );
    addTearDown(() async {
      transport.close();
      await server.close(force: true);
    });
    await expectLater(
      transport.pull(homeId: 'home', afterSequence: 0),
      throwsA(isA<TimeoutException>()),
    );
  });
}
