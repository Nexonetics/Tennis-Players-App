/// Service wrapping the College Basketball backend API (`/college-basketball`)
/// and the bundled offline snapshot (`assets/data/college_basketball.json`).
library;

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:http/http.dart' as http;
import '../models/college_basketball.dart';
import '../models/kalshi.dart';
import 'logging_http_client.dart';

const String _defaultCbbApiUrl =
    'https://nc63xjpnqlcdhyektcwmj2lwgy0agsbh.lambda-url.us-east-1.on.aws';
const String _bundledAssetPath = 'assets/data/college_basketball.json';
const Duration _fetchTimeout = Duration(seconds: 10);
const Duration _kalshiTimeout = Duration(seconds: 30);
const Duration _refreshTimeout = Duration(seconds: 60);

class AdminAuthException implements Exception {
  final String message;
  const AdminAuthException([this.message = 'Wrong admin password']);

  @override
  String toString() => message;
}

class CollegeBasketballException implements Exception {
  final String message;
  const CollegeBasketballException(this.message);

  @override
  String toString() => message;
}

CollegeBasketballData? _parsePayloadFromString(String raw) {
  final decoded = jsonDecode(raw);
  if (!CollegeBasketballData.isValidPayload(decoded)) return null;
  return CollegeBasketballData.fromJson(
    Map<String, dynamic>.from(decoded as Map),
  );
}

class CollegeBasketballService {
  final String baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final AssetBundle _bundle;

  CollegeBasketballService({
    String? baseUrl,
    http.Client? client,
    AssetBundle? bundle,
  })  : baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'CBB_API_URL',
                  defaultValue: _defaultCbbApiUrl,
                ))
            .replaceAll(RegExp(r'/+$'), ''),
        _client = client ?? LoggingHttpClient.instance,
        _ownsClient = false,
        _bundle = bundle ?? rootBundle;

  Future<CollegeBasketballData?> fetchFromBackend() {
    return fetchOddsForSport(OddsSport.collegeBasketball);
  }

  Future<CollegeBasketballData?> fetchOddsForSport(OddsSport sport) async {
    final path = sport.isCollege ? '/college-basketball' : '/odds/${sport.slug}';
    try {
      final response =
          await _client.get(Uri.parse('$baseUrl$path')).timeout(_fetchTimeout);
      if (response.statusCode != 200) return null;
      return await compute(_parsePayloadFromString, response.body);
    } catch (_) {
      // Backend unreachable or slow: bundled snapshot fallback still works.
      return null;
    }
  }

  Future<CollegeBasketballData?> loadFromAsset() async {
    try {
      final jsonStr = await _bundle.loadString(_bundledAssetPath);
      return await compute(_parsePayloadFromString, jsonStr);
    } catch (_) {
      return null;
    }
  }

  Future<CollegeBasketballData> refreshOdds(
    String adminKey, {
    OddsSport sport = OddsSport.collegeBasketball,
  }) async {
    final path = sport.isCollege
        ? '/college-basketball/refresh'
        : '/odds/${sport.slug}/refresh';
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {'X-Admin-Key': adminKey},
          )
          .timeout(_refreshTimeout);
    } catch (e) {
      throw CollegeBasketballException('Could not fetch odds: $e');
    }

    if (response.statusCode == 401) {
      throw const AdminAuthException('Wrong admin password');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = null;
    }

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        !CollegeBasketballData.isValidPayload(decoded)) {
      final detail = _extractErrorDetail(decoded, response.statusCode);
      throw CollegeBasketballException('Could not fetch odds: $detail');
    }

    return CollegeBasketballData.fromJson(
      Map<String, dynamic>.from(decoded as Map),
    );
  }

  static String _extractErrorDetail(Object? body, int status) {
    if (body is Map && body.containsKey('detail')) {
      return body['detail'].toString();
    }
    return 'HTTP $status';
  }

  /// Live Kalshi prices for the games on a sport's odds board.
  Future<KalshiPrices?> fetchKalshiPrices(OddsSport sport) async {
    if (sport.isKalshiTennis) return null;
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/odds/${sport.slug}/kalshi'))
          .timeout(_kalshiTimeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map['leagues'] is! Map) return null;
      return KalshiPrices.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  /// One game's Kalshi price history and player props; null when not listed.
  Future<KalshiGameDetail?> fetchKalshiGameDetail(
    OddsSport sport,
    String gameId,
  ) async {
    if (sport.isKalshiTennis) return null;
    try {
      final encodedId = Uri.encodeComponent(gameId);
      final response = await _client
          .get(Uri.parse('$baseUrl/odds/${sport.slug}/kalshi/$encodedId'))
          .timeout(_kalshiTimeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      return KalshiGameDetail.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Every Kalshi tennis match (all tours) and tournament-winner markets.
  Future<KalshiTennisBoard?> fetchKalshiTennis() async {
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/kalshi/tennis'))
          .timeout(_kalshiTimeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['tours'] is! List) return null;
      return KalshiTennisBoard.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
