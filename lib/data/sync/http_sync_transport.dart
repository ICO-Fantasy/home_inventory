import 'dart:convert';
import 'dart:io';

import 'sync_change.dart';
import 'sync_transport.dart';

class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport({
    required this.pullEndpoint,
    required this.pushEndpoint,
    this.headers = const {},
    this.requestTimeout = const Duration(seconds: 15),
    HttpClient? client,
  }) : _client = client ?? HttpClient();

  final Uri pullEndpoint;
  final Uri pushEndpoint;
  final Map<String, String> headers;
  final Duration requestTimeout;
  final HttpClient _client;

  @override
  Future<SyncBatch> pull({
    required String homeId,
    required int afterSequence,
    int limit = 100,
  }) async {
    final request = await _client.postUrl(pullEndpoint);
    _setHeaders(request);
    request.write(jsonEncode({'homeId': homeId, 'afterSequence': afterSequence, 'limit': limit}));
    final response = await request.close().timeout(requestTimeout);
    final body = await utf8.decoder.bind(response).join();
    _ensureSuccess(response.statusCode, body);
    return SyncBatch.decode(body);
  }

  @override
  Future<void> push(SyncBatch batch) async {
    final request = await _client.postUrl(pushEndpoint);
    _setHeaders(request);
    request.write(batch.encode());
    final response = await request.close().timeout(requestTimeout);
    final body = await utf8.decoder.bind(response).join();
    _ensureSuccess(response.statusCode, body);
  }

  void _setHeaders(HttpClientRequest request) {
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
  }

  static void _ensureSuccess(int statusCode, String body) {
    if (statusCode < 200 || statusCode >= 300) {
      throw HttpException('sync request failed: $statusCode ${body.trim()}');
    }
  }

  void close() => _client.close(force: true);
}
