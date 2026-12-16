import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;

/// Centralized HTTP client wrapper that logs all API request URLs, headers,
/// payloads, status codes, durations, and responses in debug builds.
///
/// In release builds (`kDebugMode == false`), requests pass straight through
/// with zero logging overhead or data exposure.
class LoggingHttpClient extends http.BaseClient {
  LoggingHttpClient._([http.Client? inner]) : _inner = inner ?? http.Client();

  static final LoggingHttpClient instance = LoggingHttpClient._();

  static const int _maxBodyLogLength = 4000;
  static const Set<String> _sensitiveHeaders = {
    'authorization',
    'proxy-authorization',
    'x-api-key',
    'cookie',
    'set-cookie',
  };
  static const Set<String> _redactedJsonKeys = {
    'password',
    'secret',
    'api_key',
    'apikey',
    'access_token',
    'refresh_token',
    'id_token',
  };
  static const Set<String> _maskedJsonKeys = {
    'token',
    'fcm_token',
  };

  final http.Client _inner;
  int _requestCounter = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!kDebugMode) {
      return _inner.send(request);
    }

    final reqId = ++_requestCounter;
    final stopwatch = Stopwatch()..start();

    _logRequest(reqId, request);

    try {
      final response = await _inner.send(request);
      final bytes = await response.stream.toBytes();
      stopwatch.stop();

      _logResponse(
        reqId,
        request,
        response,
        bytes,
        stopwatch.elapsedMilliseconds,
      );

      return http.StreamedResponse(
        Stream<List<int>>.value(bytes),
        response.statusCode,
        contentLength: bytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    } catch (e) {
      stopwatch.stop();
      developer.log(
        '<-- [#$reqId] ERROR ${request.method} ${request.url} '
        '(${stopwatch.elapsedMilliseconds}ms): $e',
        name: 'API',
      );
      rethrow;
    }
  }

  void _logRequest(int reqId, http.BaseRequest request) {
    final buffer = StringBuffer()
      ..writeln('--> [#$reqId] ${request.method} ${request.url}');

    if (request.headers.isNotEmpty) {
      buffer.writeln('Headers: ${jsonEncode(_sanitizeHeaders(request.headers))}');
    }

    if (request is http.Request && request.body.isNotEmpty) {
      buffer.writeln('Payload: ${_formatAndSanitizeBody(request.body)}');
    } else if (request is http.MultipartRequest) {
      buffer.writeln(
        'Multipart Fields: ${request.fields}, Files: ${request.files.length}',
      );
    }

    developer.log(buffer.toString().trimRight(), name: 'API');
  }

  void _logResponse(
    int reqId,
    http.BaseRequest request,
    http.StreamedResponse response,
    List<int> bytes,
    int elapsedMs,
  ) {
    final reason = response.reasonPhrase ?? '';
    final buffer = StringBuffer()
      ..writeln(
        '<-- [#$reqId] ${response.statusCode} $reason '
        '${request.method} ${request.url} (${elapsedMs}ms, ${bytes.length}B)',
      );

    if (bytes.isNotEmpty) {
      final contentType = response.headers['content-type'] ?? '';
      if (_isTextLike(contentType)) {
        final rawBody = utf8.decode(bytes, allowMalformed: true);
        buffer.writeln('Response: ${_formatAndSanitizeBody(rawBody)}');
      } else {
        buffer.writeln('Response: <binary ${bytes.length} bytes ($contentType)>');
      }
    }

    developer.log(buffer.toString().trimRight(), name: 'API');
  }

  bool _isTextLike(String contentType) {
    if (contentType.isEmpty) return true;
    final lower = contentType.toLowerCase();
    return lower.contains('json') ||
        lower.contains('text') ||
        lower.contains('xml') ||
        lower.contains('javascript') ||
        lower.contains('form-urlencoded');
  }

  Map<String, String> _sanitizeHeaders(Map<String, String> headers) {
    return headers.map((key, value) {
      if (_sensitiveHeaders.contains(key.toLowerCase())) {
        return MapEntry(key, '***REDACTED***');
      }
      return MapEntry(key, value);
    });
  }

  String _formatAndSanitizeBody(String rawBody) {
    String formatted = rawBody;
    try {
      final decoded = jsonDecode(rawBody);
      final sanitized = _sanitizeJson(decoded);
      formatted = const JsonEncoder.withIndent('  ').convert(sanitized);
    } catch (_) {
      // Not JSON; keep raw body as-is.
    }

    if (formatted.length > _maxBodyLogLength) {
      final remaining = formatted.length - _maxBodyLogLength;
      return '${formatted.substring(0, _maxBodyLogLength)}\n'
          '... [truncated $remaining chars]';
    }
    return formatted;
  }

  dynamic _sanitizeJson(dynamic node) {
    if (node is Map) {
      return node.map((key, value) {
        final lowerKey = key.toString().toLowerCase();
        if (_redactedJsonKeys.contains(lowerKey)) {
          return MapEntry(key, '***REDACTED***');
        }
        if (_maskedJsonKeys.contains(lowerKey) && value is String) {
          return MapEntry(key, _maskToken(value));
        }
        return MapEntry(key, _sanitizeJson(value));
      });
    }
    if (node is List) {
      return node.map(_sanitizeJson).toList();
    }
    return node;
  }

  String _maskToken(String token) {
    if (token.length <= 12) return '***REDACTED***';
    return '${token.substring(0, 4)}...${token.substring(token.length - 4)}';
  }
}
