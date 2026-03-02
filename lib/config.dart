import 'package:flutter/foundation.dart';

class ApiConfig {
  /// ===============================================================
  /// 🟢 MODE : LOCAL vs PRODUCTION
  ///
  /// Change seulement cette valeur :
  ///   - true  → API locale (Django sur ton PC)
  ///   - false → API en ligne (Railway)
  ///
  /// IMPORTANT : fais toujours un `flutter clean` après modification.
  /// ===============================================================
  static const bool useLocal = false;

  /// 🌐 URL du backend en production (Railway)
  static const String _prodUrl =
      "https://web-production-705cd.up.railway.app";

  /// 💻 URL locale pour le dev (change automatiquement selon la plateforme)
  static String get _localUrl {
    if (kIsWeb) {
      // Flutter Web → localhost normal
      return "http://127.0.0.1:8000";
    } else {
      // Android Emulator utilise 10.0.2.2 pour pointer sur ton PC
      return "http://10.0.2.2:8000";
    }
    // NOTE: pour un téléphone physique, remplace par l’IP de ton PC :
    // ex: http://192.168.1.15:8000
  }

  /// 🔀 Choix automatique selon `useLocal`
  static String get baseUrl => useLocal ? _localUrl : _prodUrl;

  /// Endpoint API final → celui qu'on doit utiliser partout
  static String get apiUrl => "$baseUrl/api";
}
