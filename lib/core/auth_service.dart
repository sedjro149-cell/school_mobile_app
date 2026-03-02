// lib/core/auth_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart'; // <-- nécessaire pour debugPrint
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import 'api_client.dart';

class AuthService {
  // Gardons la même route que ton code original
  final String _loginPath = '/token/';
  final String _refreshPath = '/token/refresh/';

  /// ---------- Login ----------
  /// Retourne le body JSON renvoyé par le serveur (Map)
  Future<Map<String, dynamic>> login({required String username, required String password}) async {
    debugPrint('>>> AuthService.login -> ${ApiConfig.apiUrl} (path=$_loginPath) username=$username');

    final resp = await api.post(_loginPath, {'username': username, 'password': password});
    debugPrint('>>> AuthService.login RESPONSE ${resp.statusCode} ${resp.body}');

    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;

      // normalize tokens (trim, toString)
      final access = data['access']?.toString().trim();
      final refresh = data['refresh']?.toString().trim();

      if (access != null && access.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('access', access);
        if (refresh != null && refresh.isNotEmpty) {
          await prefs.setString('refresh', refresh);
        }
        // debug info: show token claim summary (not full token)
        try {
          final claims = _parseJwtClaims(access);
          debugPrint('>>> AuthService.login saved access token claims: $claims');
          if (claims.containsKey('exp')) {
            final exp = _claimsExpToDateTime(claims['exp']);
            debugPrint('>>> AuthService.login access token expiry: $exp (UTC)');
          }
        } catch (e) {
          debugPrint('>>> AuthService.login: failed to parse saved access token claims: $e');
        }
      }

      return data;
    } else {
      String msg = 'Erreur ${resp.statusCode}';
      try {
        final body = jsonDecode(resp.body);
        if (body is Map && body.containsKey('detail')) msg = body['detail'].toString();
        else if (body is Map) msg = body.values.join(' ');
        else msg = resp.body.toString();
      } catch (_) {}
      debugPrint('>>> AuthService.login throwing Exception: $msg');
      throw Exception(msg);
    }
  }

  /// ---------- Logout ----------
  Future<void> logout() async {
    debugPrint('>>> AuthService.logout');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access');
    await prefs.remove('refresh');
  }

  /// ---------- Get access token (trimmed) ----------
  Future<String?> getAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('access');
    if (raw == null) return null;
    final token = raw.replaceAll('"', '').trim();
    // quick sanity check
    if (token.split('.').length != 3) {
      debugPrint('>>> AuthService.getAccessToken: token does not look like JWT (parts=${token.split('.').length})');
    } else {
      debugPrint('>>> AuthService.getAccessToken: token length=${token.length}');
    }
    return token;
  }

  /// ---------- Ensure access token is valid ----------
  /// Returns a valid access token (possibly refreshed). If refresh fails, returns null.
  Future<String?> ensureValidAccessToken() async {
    final token = await getAccessToken();
    if (token == null) {
      debugPrint('>>> ensureValidAccessToken: no access token found');
      return null;
    }

    // parse claims and check exp
    final claims = _parseJwtClaims(token);
    if (claims.containsKey('exp')) {
      final expDt = _claimsExpToDateTime(claims['exp']);
      final nowUtc = DateTime.now().toUtc();
      debugPrint('>>> ensureValidAccessToken: token expiry = $expDt (now = $nowUtc)');

      // small margin (30s) to avoid edge cases
      if (expDt.isAfter(nowUtc.add(const Duration(seconds: 30)))) {
        // still valid
        return token;
      } else {
        debugPrint('>>> ensureValidAccessToken: access token expired (or about to). Attempting refresh...');
        final refreshed = await refreshAccessToken();
        return refreshed;
      }
    } else {
      // No exp claim -> attempt refresh conservatively
      debugPrint('>>> ensureValidAccessToken: no exp claim found, attempting refresh');
      final refreshed = await refreshAccessToken();
      return refreshed;
    }
  }

  /// ---------- Refresh access token using refresh token ----------
  /// Returns the new access token string if success, otherwise null (and logs out).
  Future<String?> refreshAccessToken() async {
    debugPrint('>>> AuthService.refreshAccessToken -> calling $_refreshPath');
    final prefs = await SharedPreferences.getInstance();
    final rawRefresh = prefs.getString('refresh')?.replaceAll('"', '').trim();
    if (rawRefresh == null || rawRefresh.isEmpty) {
      debugPrint('>>> refreshAccessToken: no refresh token available');
      await logout();
      return null;
    }

    try {
      final resp = await api.post(_refreshPath, {'refresh': rawRefresh});
      debugPrint('>>> refreshAccessToken RESPONSE ${resp.statusCode} ${resp.body}');

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final newAccess = data['access']?.toString().trim();
        if (newAccess != null && newAccess.isNotEmpty) {
          await prefs.setString('access', newAccess);
          debugPrint('>>> refreshAccessToken: access token refreshed and saved');
          return newAccess;
        } else {
          debugPrint('>>> refreshAccessToken: no access in response body');
        }
      } else {
        // refresh failed -> remove tokens and force logout
        debugPrint('>>> refreshAccessToken failed with status ${resp.statusCode}');
      }
    } catch (e) {
      debugPrint('>>> refreshAccessToken exception: $e');
    }

    // If we reach here, refresh failed -> clear tokens and return null
    await logout();
    return null;
  }

  // ---------------- Helpers ----------------

  /// Decode JWT payload into Map<String, dynamic>.
  /// Returns empty map on parse failure (but does not throw).
  Map<String, dynamic> _parseJwtClaims(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) throw Exception('Invalid JWT format (parts=${parts.length})');
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final Map<String, dynamic> claims = json.decode(decoded) as Map<String, dynamic>;
      return claims;
    } catch (e) {
      debugPrint('>>> _parseJwtClaims failed: $e');
      return <String, dynamic>{};
    }
  }

  /// Convert common `exp` claim value to DateTime (UTC).
  DateTime _claimsExpToDateTime(dynamic exp) {
    try {
      final intExp = exp is int ? exp : int.parse(exp.toString());
      return DateTime.fromMillisecondsSinceEpoch(intExp * 1000, isUtc: true);
    } catch (e) {
      debugPrint('>>> _claimsExpToDateTime parse error: $e');
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
  }
}
