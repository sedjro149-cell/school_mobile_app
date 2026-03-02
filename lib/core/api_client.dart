// lib/core/api_client.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import 'package:flutter/foundation.dart';

class ApiClient {
  final String baseUrl;
  ApiClient({required this.baseUrl});

  Future<Map<String, String>> _defaultHeaders({bool withAuth = false}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (withAuth) {
      final prefs = await SharedPreferences.getInstance();
      String? token = prefs.getString('access');
      if (token != null) token = token.replaceAll('"', '').trim();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      } else {
        debugPrint('>>> ApiClient: withAuth=true but no access token found');
      }
    }

    return headers;
  }

  Uri _uri(String path) {
    final trimmed = path.trim();

    // If path is a full URL, return it
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Uri.parse(trimmed);
    }

    // Normalize base and path, avoid double '/api' when ApiConfig.apiUrl already contains '/api'
    String base = baseUrl;
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    String p = trimmed.startsWith('/') ? trimmed : '/$trimmed';

    // Remove duplicate '/api' if both base and path include it
    // e.g. base = 'https://.../api' and p = '/api/token/' -> drop one '/api'
    if (base.endsWith('/api') && p.startsWith('/api')) {
      p = p.substring('/api'.length);
      if (p.isEmpty) p = '/';
    }

    // Final normalize: collapse double slashes except after protocol
    final merged = '$base$p';
    final uriStr = merged.replaceAll(RegExp(r'(?<!:)//+'), '/'); // keep 'https://' intact
    return Uri.parse(uriStr);
  }

  Future<http.Response> post(String path, Object? body, {bool withAuth = false}) async {
    final uri = _uri(path);
    final headers = await _defaultHeaders(withAuth: withAuth);

    debugPrint('>>> ApiClient POST: $uri');
    debugPrint('>>> ApiClient HEADERS: $headers');
    debugPrint('>>> ApiClient BODY: ${body != null ? (body is String ? body : jsonEncode(body)) : "null"}');

    try {
      final resp = await http.post(uri, headers: headers, body: body == null ? null : jsonEncode(body));
      debugPrint('<<< ApiClient POST RESP: ${resp.statusCode} ${resp.body}');
      return resp;
    } catch (e) {
      debugPrint('!!! ApiClient POST exception: $e');
      rethrow;
    }
  }

  Future<http.Response> get(String path, {bool withAuth = false}) async {
    final uri = _uri(path);
    final headers = await _defaultHeaders(withAuth: withAuth);

    debugPrint('>>> ApiClient GET: $uri');
    debugPrint('>>> ApiClient HEADERS: $headers');

    try {
      final resp = await http.get(uri, headers: headers);
      debugPrint('<<< ApiClient GET RESP: ${resp.statusCode} ${resp.body}');
      return resp;
    } catch (e) {
      debugPrint('!!! ApiClient GET exception: $e');
      rethrow;
    }
  }
}

// Export a single shared client configured with ApiConfig.apiUrl
final api = ApiClient(baseUrl: ApiConfig.apiUrl);
