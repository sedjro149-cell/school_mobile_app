import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart'; // Assure-toi que ce chemin est correct

class NotificationsPage extends StatefulWidget {
  final String? apiUrl;
  const NotificationsPage({Key? key, this.apiUrl}) : super(key: key);

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> with SingleTickerProviderStateMixin {
  final String defaultApi = "${ApiConfig.apiUrl}";
  late final String apiBase;

  // --- COULEURS DU THEME LOCAL ---
  final Color _primaryColor = const Color(0xFF4F46E5); // Indigo vibrant
  final Color _accentColor = const Color(0xFF818CF8); // Indigo clair
  final Color _backgroundColor = const Color(0xFFF3F4F6); // Gris très doux pour le fond
  final Color _cardColor = Colors.white;
  final Color _textColor = const Color(0xFF1F2937);

  bool isLoading = true;
  String? error;
  Map<String, dynamic>? meProfile;
  String role = 'unknown';

  // Notifications data
  List<Map<String, dynamic>> notifications = [];
  Set<String> selectedNotifIds = {};

  // Templates / Preferences / Devices
  List<Map<String, dynamic>> templates = [];
  List<Map<String, dynamic>> preferences = [];
  List<Map<String, dynamic>> devices = [];

  // UI state
  late TabController _tabController;
  bool refreshing = false;

  @override
  void initState() {
    super.initState();
    apiBase = (widget.apiUrl?.trim().isNotEmpty ?? false) ? widget.apiUrl!.trim() : defaultApi;
    _tabController = TabController(length: 4, vsync: this);
    _initializeAndLoad();
  }

  // ... [LA LOGIQUE AUTH/API RESTE IDENTIQUE] ...
  Future<Map<String, String>> _authHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access');
    final headers = <String, String>{'Accept': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  Future<bool> _tryRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    final refresh = prefs.getString('refresh');
    if (refresh == null) return false;
    final List<String> tryPaths = [
      "$apiBase/token/refresh/",
      "$apiBase/auth/token/refresh/",
    ];
    for (final p in tryPaths) {
      try {
        final r = await http.post(Uri.parse(p),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'refresh': refresh}));
        if (r.statusCode == 200) {
          final Map<String, dynamic> body = jsonDecode(r.body) as Map<String, dynamic>;
          final newAccess = body['access'] ?? body['access_token'] ?? body['token'];
          if (newAccess != null) {
            await prefs.setString('access', newAccess.toString());
            if (body.containsKey('refresh')) await prefs.setString('refresh', body['refresh'].toString());
            return true;
          }
        }
      } catch (_) {}
    }
    return false;
  }

  Future<http.Response> _getWithAuth(String url) async {
    final h = await _authHeaders();
    final r = await http.get(Uri.parse(url), headers: h);
    if (r.statusCode == 401 || r.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return r;
      final h2 = await _authHeaders();
      return await http.get(Uri.parse(url), headers: h2);
    }
    return r;
  }

  Future<http.Response> _postWithAuth(String url, {Map<String, dynamic>? body}) async {
    final h = await _authHeaders();
    final headers = {'Content-Type': 'application/json', 'Accept': 'application/json', ...h};
    final r = await http.post(Uri.parse(url), headers: headers, body: body != null ? jsonEncode(body) : null);
    if (r.statusCode == 401 || r.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return r;
      final h2 = await _authHeaders();
      final headers2 = {'Content-Type': 'application/json', 'Accept': 'application/json', ...h2};
      return await http.post(Uri.parse(url), headers: headers2, body: body != null ? jsonEncode(body) : null);
    }
    return r;
  }

  Future<http.Response> _patchWithAuth(String url, {Map<String, dynamic>? body}) async {
    final h = await _authHeaders();
    final headers = {'Content-Type': 'application/json', 'Accept': 'application/json', ...h};
    final r = await http.patch(Uri.parse(url), headers: headers, body: body != null ? jsonEncode(body) : null);
    if (r.statusCode == 401 || r.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return r;
      final h2 = await _authHeaders();
      final headers2 = {'Content-Type': 'application/json', 'Accept': 'application/json', ...h2};
      return await http.patch(Uri.parse(url), headers: headers2, body: body != null ? jsonEncode(body) : null);
    }
    return r;
  }

  Future<http.Response> _deleteWithAuth(String url) async {
    final h = await _authHeaders();
    final r = await http.delete(Uri.parse(url), headers: h);
    if (r.statusCode == 401 || r.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return r;
      final h2 = await _authHeaders();
      return await http.delete(Uri.parse(url), headers: h2);
    }
    return r;
  }

  Future<void> _initializeAndLoad() async {
    setState(() {
      isLoading = true;
      error = null;
    });
    try {
      final meResp = await _getWithAuth("$apiBase/core/me/");
      if (meResp.statusCode == 200) {
        final Map<String, dynamic> meJson = jsonDecode(meResp.body) as Map<String, dynamic>;
        meProfile = meJson;
        if (meJson['is_superuser'] == true || meJson['is_staff'] == true) {
          role = 'admin';
        } else if (meJson.containsKey('students')) {
          role = 'parent';
        } else if (meJson.containsKey('school_class')) {
          role = 'student';
        } else if (meJson.containsKey('classes') || meJson.containsKey('subject')) {
          role = 'teacher';
        } else {
          role = 'unknown';
        }
      } else if (meResp.statusCode == 401 || meResp.statusCode == 403) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('access'); await prefs.remove('refresh');
        if (!mounted) return;
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
        return;
      } else {
        meProfile = null;
        role = 'unknown';
      }

      await Future.wait([
        _fetchNotifications(),
        _fetchTemplates(),
        _fetchPreferences(),
        _fetchDevices(),
      ]);
    } catch (e) {
      setState(() {
        error = "Erreur initialisation: $e";
      });
    } finally {
      if (mounted) setState(() { isLoading = false; });
    }
  }

  Future<void> _fetchNotifications() async {
    setState(() { refreshing = true; error = null; });
    try {
      final resp = await _getWithAuth("$apiBase/notifications/");
      if (resp.statusCode == 200) {
        final List<dynamic> body = jsonDecode(resp.body) as List<dynamic>;
        final parsed = <Map<String, dynamic>>[];
        for (final e in body) {
          if (e is Map) parsed.add(Map<String, dynamic>.from(e));
        }
        if (mounted) setState(() { notifications = parsed; selectedNotifIds.clear(); });
      } else if (resp.statusCode == 401 || resp.statusCode == 403) {
         // handle auth
      } else {
        if (mounted) setState(() { error = "Erreur API notifications: ${resp.statusCode}"; });
      }
    } catch (e) {
      if (mounted) setState(() { error = "Erreur réseau: $e"; });
    } finally {
      if (mounted) setState(() { refreshing = false; });
    }
  }

  Future<void> _ackSelected() async {
    if (selectedNotifIds.isEmpty) return;
    final ids = selectedNotifIds.toList();
    try {
      final resp = await _postWithAuth("$apiBase/notifications/ack/", body: {"ids": ids});
      if (resp.statusCode == 200) {
        await _fetchNotifications();
        _showSnack("Sélection marquée comme lue", isError: false);
      } else {
        _showSnack("Erreur ack: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  Future<void> _markAsRead(String id) async {
    try {
      final resp = await _postWithAuth("$apiBase/notifications/$id/mark_as_read/");
      if (resp.statusCode == 200) {
        await _fetchNotifications();
      } else {
        _showSnack("Erreur mark as read: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  Future<void> _resendNotification(String id) async {
    try {
      final resp = await _postWithAuth("$apiBase/notifications/$id/resend/");
      if (resp.statusCode == 200) {
        _showSnack("Notification renvoyée.", isError: false);
      } else {
        _showSnack("Erreur resend: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  Future<void> _fetchTemplates() async {
    try {
      final resp = await _getWithAuth("$apiBase/notifications/templates/");
      if (resp.statusCode == 200) {
        final List<dynamic> body = jsonDecode(resp.body) as List<dynamic>;
        final parsed = <Map<String, dynamic>>[];
        for (final e in body) if (e is Map) parsed.add(Map<String, dynamic>.from(e));
        if (mounted) setState(() { templates = parsed; });
      }
    } catch (_) {}
  }

  Future<void> _fetchPreferences() async {
    try {
      final resp = await _getWithAuth("$apiBase/notifications/preferences/");
      if (resp.statusCode == 200) {
        final List<dynamic> body = jsonDecode(resp.body) as List<dynamic>;
        final parsed = <Map<String, dynamic>>[];
        for (final e in body) if (e is Map) parsed.add(Map<String, dynamic>.from(e));
        if (mounted) setState(() { preferences = parsed; });
      }
    } catch (_) {}
  }

  Future<void> _updatePreference(Map<String, dynamic> pref, Map<String, dynamic> changes) async {
    try {
      final id = pref['id'];
      if (id == null) return;
      final resp = await _patchWithAuth("$apiBase/notifications/preferences/$id/", body: changes);
      if (resp.statusCode == 200) {
        await _fetchPreferences();
        _showSnack("Préférence mise à jour", isError: false);
      } else {
        _showSnack("Erreur maj: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  Future<void> _fetchDevices() async {
    try {
      final resp = await _getWithAuth("$apiBase/notifications/devices/");
      if (resp.statusCode == 200) {
        final List<dynamic> body = jsonDecode(resp.body) as List<dynamic>;
        final parsed = <Map<String, dynamic>>[];
        for (final e in body) if (e is Map) parsed.add(Map<String, dynamic>.from(e));
        if (mounted) setState(() { devices = parsed; });
      }
    } catch (_) {}
  }

  Future<void> _createDevice(String provider, String token) async {
    try {
      final resp = await _postWithAuth("$apiBase/notifications/devices/", body: {"provider": provider, "token": token});
      if (resp.statusCode == 201 || resp.statusCode == 200) {
        await _fetchDevices();
        _showSnack("Appareil ajouté", isError: false);
      } else {
        _showSnack("Erreur ajout: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  Future<void> _deleteDevice(int id) async {
    try {
      final resp = await _deleteWithAuth("$apiBase/notifications/devices/$id/");
      if (resp.statusCode == 204 || resp.statusCode == 200) {
        await _fetchDevices();
        _showSnack("Appareil supprimé", isError: false);
      } else {
        _showSnack("Erreur suppression: ${resp.statusCode}", isError: true);
      }
    } catch (e) {
      _showSnack("Erreur réseau: $e", isError: true);
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (selectedNotifIds.contains(id)) selectedNotifIds.remove(id); else selectedNotifIds.add(id);
    });
  }

  String _fmtDate(String? iso) {
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      // Format simple et propre
      return "${dt.day}/${dt.month} à ${dt.hour}:${dt.minute.toString().padLeft(2,'0')}";
    } catch (_) { return iso; }
  }

  void _showSnack(String t, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t, style: GoogleFonts.poppins(color: Colors.white)),
      backgroundColor: isError ? Colors.redAccent : _primaryColor,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  // --- WIDGETS UI REDESIGNÉS ---

  Widget _buildEmptyState(IconData icon, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 80, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text(message, style: GoogleFonts.poppins(color: Colors.grey.shade500, fontSize: 16)),
        ],
      ),
    );
  }

  Widget _buildNotificationsTab() {
    if (isLoading) return Center(child: CircularProgressIndicator(color: _primaryColor));
    
    return Column(children: [
      // Barre d'actions supérieure
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 2))],
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            if (selectedNotifIds.isNotEmpty)
              ElevatedButton.icon(
                onPressed: _ackSelected,
                icon: const Icon(Icons.done_all, size: 18),
                label: Text('Marquer (${selectedNotifIds.length})'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primaryColor,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
              ),
            if (selectedNotifIds.isNotEmpty) const SizedBox(width: 8),
            
            OutlinedButton.icon(
              onPressed: _fetchNotifications, 
              icon: const Icon(Icons.refresh, size: 18), 
              label: const Text('Actualiser'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _primaryColor,
                side: BorderSide(color: _primaryColor.withOpacity(0.5)),
                shape: const StadiumBorder(),
              ),
            ),
            
            if (role == 'admin') ...[
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () async {
                   if (selectedNotifIds.isNotEmpty) {
                    await _resendNotification(selectedNotifIds.first);
                  } else if (notifications.isNotEmpty) {
                    await _resendNotification(notifications.first['id'].toString());
                  } else {
                    _showSnack("Aucune notif à renvoyer", isError: true);
                  }
                }, 
                icon: const Icon(Icons.send, size: 18), 
                label: const Text('Renvoyer (Test)'),
                style: TextButton.styleFrom(foregroundColor: Colors.orangeAccent),
              ),
            ]
          ]),
        ),
      ),

      Expanded(
        child: RefreshIndicator(
          color: _primaryColor,
          onRefresh: _fetchNotifications,
          child: notifications.isEmpty
              ? _buildEmptyState(Icons.notifications_off_outlined, 'Aucune notification')
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: notifications.length,
                  itemBuilder: (context, idx) {
                    final n = notifications[idx];
                    final id = n['id']?.toString() ?? '';
                    final title = (n['title'] ?? '').toString();
                    final body = (n['body'] ?? '').toString();
                    final created = n['created_at']?.toString();
                    final read = n['read'] == true;
                    final isSelected = selectedNotifIds.contains(id);

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: _cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: isSelected ? Border.all(color: _primaryColor, width: 2) : null,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          )
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _toggleSelection(id),
                            onLongPress: () => _markAsRead(id),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Indicateur visuel (Lu/Non lu)
                                  Container(
                                    margin: const EdgeInsets.only(top: 4, right: 12),
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: read ? Colors.grey.shade300 : Colors.redAccent,
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                title.isNotEmpty ? title : 'Notification',
                                                style: GoogleFonts.poppins(
                                                  fontWeight: read ? FontWeight.w600 : FontWeight.bold,
                                                  fontSize: 15,
                                                  color: read ? _textColor.withOpacity(0.8) : Colors.black,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              _fmtDate(created),
                                              style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          body,
                                          style: GoogleFonts.poppins(
                                            fontSize: 13,
                                            color: _textColor.withOpacity(0.7),
                                            height: 1.4,
                                          ),
                                        ),
                                        // Chips pour les canaux (optionnel pour ne pas surcharger)
                                        /* const SizedBox(height: 8),
                                        Wrap(spacing: 4, children: channels.map((c) => 
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(4)),
                                            child: Text(c, style: GoogleFonts.poppins(fontSize: 10, color: Colors.grey.shade600))
                                          )
                                        ).toList()), 
                                        */
                                      ],
                                    ),
                                  ),
                                  // Menu option
                                  PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    icon: Icon(Icons.more_vert, size: 20, color: Colors.grey.shade400),
                                    onSelected: (v) async {
                                      if (v == 'mark') await _markAsRead(id);
                                      if (v == 'resend') await _resendNotification(id);
                                    },
                                    itemBuilder: (ctx) => [
                                      const PopupMenuItem(value: 'mark', child: Text('Marquer comme lu')),
                                      if (role == 'admin') const PopupMenuItem(value: 'resend', child: Text('Renvoyer')),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    ]);
  }

  Widget _buildTemplatesTab() {
    if (isLoading) return Center(child: CircularProgressIndicator(color: _primaryColor));
    if (templates.isEmpty) return _buildEmptyState(Icons.dashboard_customize_outlined, 'Aucun template disponible');
    
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: templates.length,
      itemBuilder: (context, idx) {
        final t = templates[idx];
        final key = t['key']?.toString() ?? '';
        final topic = t['topic']?.toString() ?? '';
        final titleT = t['title_template']?.toString() ?? '';
        final bodyT = t['body_template']?.toString() ?? '';
        final channels = (t['default_channels'] is List) ? List.from(t['default_channels']) : [];

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            shape: const Border(), // remove default border
            leading: CircleAvatar(
              backgroundColor: _accentColor.withOpacity(0.2),
              child: Icon(Icons.article, color: _primaryColor),
            ),
            title: Text(key, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 15)),
            subtitle: Text("Sujet: $topic", style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey)),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(color: Colors.grey.shade100),
                    Text("Titre par défaut :", style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: _primaryColor)),
                    Text(titleT, style: GoogleFonts.poppins(fontSize: 13)),
                    const SizedBox(height: 8),
                    Text("Corps par défaut :", style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: _primaryColor)),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(8)),
                      child: Text(bodyT, style: GoogleFonts.poppins(fontSize: 13, color: Colors.black87)),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                       Icon(Icons.share, size: 14, color: Colors.grey),
                       const SizedBox(width: 4),
                       Text("Canaux: ${channels.join(', ')}", style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey)),
                    ]),
                  ],
                ),
              )
            ],
          ),
        );
      },
    );
  }

  Widget _buildPreferencesTab() {
    if (isLoading) return Center(child: CircularProgressIndicator(color: _primaryColor));
    if (preferences.isEmpty) return _buildEmptyState(Icons.tune, 'Aucune préférence trouvée');

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: preferences.length,
      itemBuilder: (context, idx) {
        final p = preferences[idx];
        final topic = p['topic']?.toString() ?? '';
        final enabled = p['enabled'] == true;
        final channels = (p['channels'] is List) ? List.from(p['channels']) : [];

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 6, offset: const Offset(0, 2))],
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(topic, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 16, color: _textColor)),
                          Text(enabled ? "Activé" : "Désactivé", style: GoogleFonts.poppins(fontSize: 12, color: enabled ? Colors.green : Colors.grey)),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: enabled,
                      activeColor: _primaryColor,
                      onChanged: (v) => _updatePreference(p, {"enabled": v})
                    ),
                  ],
                ),
                if (enabled) ...[
                  const Divider(height: 24),
                  Text("Recevoir via :", style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['inapp', 'email', 'sms', 'push'].map((channelName) {
                      final isSelected = channels.contains(channelName);
                      return FilterChip(
                        label: Text(channelName.toUpperCase()),
                        labelStyle: GoogleFonts.poppins(
                          fontSize: 11, 
                          fontWeight: FontWeight.w600,
                          color: isSelected ? Colors.white : _textColor
                        ),
                        selected: isSelected,
                        checkmarkColor: Colors.white,
                        selectedColor: _primaryColor,
                        backgroundColor: Colors.grey.shade100,
                        shape: const StadiumBorder(side: BorderSide(color: Colors.transparent)),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                        onSelected: (sel) {
                          final newChannels = Set<String>.from(channels);
                          if (sel) newChannels.add(channelName); else newChannels.remove(channelName);
                          _updatePreference(p, {"channels": newChannels.toList()});
                        },
                      );
                    }).toList(),
                  ),
                ]
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDevicesTab() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
             Text("Mes Appareils", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
             ElevatedButton.icon(
               onPressed: () async {
                 // Dialog d'ajout simplifié et stylisé
                 final providerCtrl = TextEditingController();
                 final tokenCtrl = TextEditingController();
                 final res = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      title: Text('Nouvel appareil', style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
                      content: Column(mainAxisSize: MainAxisSize.min, children: [
                        TextField(controller: providerCtrl, decoration: InputDecoration(labelText: 'Provider (ex: fcm)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
                        const SizedBox(height: 12),
                        TextField(controller: tokenCtrl, decoration: InputDecoration(labelText: 'Token', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Annuler', style: TextStyle(color: Colors.grey))),
                        ElevatedButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          style: ElevatedButton.styleFrom(backgroundColor: _primaryColor, shape: const StadiumBorder()),
                          child: const Text('Ajouter'),
                        ),
                      ],
                    )
                 );
                 if (res == true) {
                    final provider = providerCtrl.text.trim();
                    final token = tokenCtrl.text.trim();
                    if (provider.isNotEmpty && token.isNotEmpty) await _createDevice(provider, token);
                 }
               }, 
               icon: const Icon(Icons.add_circle_outline, size: 18), 
               label: const Text('Ajouter'),
               style: ElevatedButton.styleFrom(
                 backgroundColor: _textColor, 
                 foregroundColor: Colors.white,
                 shape: const StadiumBorder(),
                 padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
               ),
             ),
          ],
        ),
      ),
      Expanded(
        child: devices.isEmpty
            ? _buildEmptyState(Icons.phonelink_erase, 'Aucun appareil connecté')
            : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: devices.length,
                itemBuilder: (context, idx) {
                  final d = devices[idx];
                  final id = d['id'];
                  final provider = d['provider']?.toString() ?? '';
                  final token = d['token']?.toString() ?? '';
                  final created = d['created_at']?.toString() ?? '';
                  
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        backgroundColor: Colors.blue.shade50,
                        child: Icon(Icons.smartphone, color: Colors.blue.shade700),
                      ),
                      title: Text(provider.toUpperCase(), style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 14)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(token, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey)),
                        Text("Ajouté le: ${_fmtDate(created)}", style: GoogleFonts.poppins(fontSize: 10, color: Colors.grey.shade400)),
                      ]),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                        onPressed: () async { if (id != null) await _deleteDevice(id); }
                      ),
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: AppBar(
        title: Text('Centre de Notifications', style: GoogleFonts.poppins(color: _textColor, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: _textColor),
        actions: [
          IconButton(
            onPressed: _initializeAndLoad, 
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.grey.shade100, shape: BoxShape.circle),
              child: const Icon(Icons.sync, size: 20)
            )
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(30),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: _primaryColor,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [BoxShadow(color: _primaryColor.withOpacity(0.3), blurRadius: 4, offset: const Offset(0, 2))],
              ),
              labelColor: Colors.white,
              unselectedLabelColor: Colors.grey.shade600,
              labelStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12),
              padding: const EdgeInsets.all(4),
              tabs: const [
                Tab(text: 'Reçus'),
                Tab(text: 'Modèles'),
                Tab(text: 'Réglages'),
                Tab(text: 'Appareils'),
              ],
            ),
          ),
        ),
      ),
      body: error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 50, color: Colors.redAccent.withOpacity(0.5)),
                  const SizedBox(height: 16),
                  Text(error!, style: GoogleFonts.poppins(color: Colors.redAccent)),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _initializeAndLoad, 
                    style: ElevatedButton.styleFrom(backgroundColor: _primaryColor),
                    child: const Text('Réessayer')
                  )
                ],
              )
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildNotificationsTab(),
                _buildTemplatesTab(),
                _buildPreferencesTab(),
                _buildDevicesTab(),
              ],
            ),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }
} 