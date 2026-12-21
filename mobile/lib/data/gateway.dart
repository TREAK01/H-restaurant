import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

typedef Data = Map<String, dynamic>;

class FamilyFailure implements Exception {
  final String code;
  final int status;
  const FamilyFailure(this.code, [this.status = 0]);
  @override
  String toString() => code;
}

String operationKey() {
  final rng = Random.secure();
  final bytes = List.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return [
    for (var i = 0; i < 16; i++)
      '${[4, 6, 8, 10].contains(i) ? '-' : ''}${bytes[i].toRadixString(16).padLeft(2, '0')}',
  ].join();
}

/// Only trusts the public CA obtained from the household administrator.
class Gateway {
  Gateway(this.pairing, {this.token}) {
    origin = Uri.parse(pairing['url'] as String);
    if (origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        !['', '/'].contains(origin.path)) {
      throw const FamilyFailure('INVALID_SERVER');
    }
    final der = base64Decode(pairing['ca']);
    final context = SecurityContext(withTrustedRoots: false);
    final text = base64.encode(der);
    final lines = [
      for (int i = 0; i < text.length; i += 64)
        text.substring(i, min(i + 64, text.length)),
    ];
    final pem = [
      '-----BEGIN CERTIFICATE-----',
      ...lines,
      '-----END CERTIFICATE-----',
      '',
    ].join('\n');
    context.setTrustedCertificatesBytes(
      Platform.isIOS ? der : utf8.encode(pem),
    );
    client = HttpClient(context: context)
      ..connectionTimeout = const Duration(seconds: 6)
      ..findProxy = (_) => 'DIRECT';
  }
  final Data pairing;
  String? token;
  late final Uri origin;
  late final HttpClient client;
  String? epoch;
  bool _trusted = false;
  Future<void> verify() async {
    final result = await call('connection');
    if (result['family_id'] != pairing['family_id'] ||
        !result['api_versions'].contains('v1')) {
      throw const FamilyFailure('WRONG_FAMILY');
    }
    _trusted = true;
  }

  Future<void> join(
    String code,
    String name, {
    bool replace = false,
    String? key,
  }) async {
    final result = await call(
      replace ? 'replacements' : 'registrations',
      body: {
        'code': code,
        'device_label': Platform.operatingSystem,
        if (!replace) 'nickname': name,
      },
      key: key,
    );
    token = result['session_token'];
  }

  Future<dynamic> call(
    String path, {
    Data? body,
    String? method,
    String? key,
    Uint8List? bytes,
  }) async {
    if (!_trusted && path != 'connection') {
      throw const FamilyFailure('VERIFY_FIRST');
    }
    final uri = origin.replace(path: '/api/v1/$path');
    final req = await client
        .openUrl(
          method ?? (body == null && bytes == null ? 'GET' : 'POST'),
          uri,
        )
        .timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    if (token != null && path != 'connection') {
      req.headers.set('Authorization', 'Bearer $token');
    }
    if (bytes != null || body != null) {
      req.headers.set('Idempotency-Key', key ?? operationKey());
      if (bytes != null) {
        req.headers.contentType = ContentType.binary;
        req.headers.set('X-Content-SHA256', sha256.convert(bytes).toString());
        req.add(bytes);
      } else {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    final text = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 204) return null;
    if (res.statusCode >= 300 && res.statusCode < 400) {
      throw const FamilyFailure('REDIRECT');
    }
    final obj = jsonDecode(text) as Data;
    if (res.statusCode >= 400) {
      throw FamilyFailure(obj['code'] ?? 'SERVER_ERROR', res.statusCode);
    }
    final current = obj['meta']['restore_epoch'];
    if (epoch != null && epoch != current) {
      throw const FamilyFailure('RESTORED', 401);
    }
    epoch = current;
    return obj['data'];
  }

  Future<Uint8List> preview(String id) async {
    if (!_trusted || token == null) {
      throw const FamilyFailure('VERIFY_FIRST');
    }
    final req = await client.getUrl(
      origin.replace(
        path: '/api/v1/files/$id/content',
        queryParameters: {'variant': 'preview'},
      ),
    );
    req.followRedirects = false;
    req.headers.set('Authorization', 'Bearer $token');
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw FamilyFailure('PHOTO_UNAVAILABLE', res.statusCode);
    }
    final bytes = BytesBuilder();
    await for (final chunk in res.timeout(const Duration(seconds: 15))) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<WebSocket> subscribe() {
    if (!_trusted || token == null) throw const FamilyFailure('VERIFY_FIRST');
    return WebSocket.connect(
      origin.replace(scheme: 'wss', path: '/api/v1/changes').toString(),
      headers: {'Authorization': 'Bearer $token'},
      customClient: client,
    ).timeout(const Duration(seconds: 10));
  }

  void close() => client.close(force: true);
}
