// lib/pages/class_info_page.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart'; // Adapte "ton_nom_app"


// Si ces pages existent dans ton projet, elles seront utilisées pour la navigation.
// Adapte les imports si tes fichiers sont dans un autre dossier.
import 'timetable_page.dart';
import 'subjects_page.dart';
import 'notes_page.dart';

import 'report_card_page.dart';

class ClassInfoPage extends StatefulWidget {
  const ClassInfoPage({Key? key}) : super(key: key);

  @override
  State<ClassInfoPage> createState() => _ClassInfoPageState();
}

class _ClassInfoPageState extends State<ClassInfoPage> {
  final String defaultApi = "${ApiConfig.apiUrl}";
  late final String apiBase;

  bool isLoading = true;
  String? error;
  List<Map<String, dynamic>> classes = [];
  Map<String, bool> expanded = {};
  String search = '';

  @override
  void initState() {
    super.initState();
    apiBase = defaultApi;
    _fetchClasses();
  }

  // ---- Auth helpers (shared pattern) ----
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

  Future<void> _handleAuthFailure() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access');
    await prefs.remove('refresh');
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
  }

  // ---- Fetch classes from server ----
  Future<void> _fetchClasses() async {
    setState(() {
      isLoading = true;
      error = null;
      classes = [];
      expanded = {};
    });

    try {
      final resp = await _getWithAuth("$apiBase/academics/school-classes/");
      if (resp.statusCode == 200) {
        final List<dynamic> data = jsonDecode(resp.body) as List<dynamic>;
        final parsed = <Map<String, dynamic>>[];
        for (final e in data) {
          if (e is Map) parsed.add(Map<String, dynamic>.from(e));
        }
        setState(() {
          classes = parsed;
          for (final c in parsed) {
            final id = (c['id']?.toString() ?? UniqueKey().toString());
            expanded[id] = false;
          }
          isLoading = false;
        });
        return;
      }

      if (resp.statusCode == 401 || resp.statusCode == 403) {
        await _handleAuthFailure();
        return;
      }

      setState(() {
        error = "Erreur API: ${resp.statusCode}";
        isLoading = false;
      });
    } catch (e) {
      setState(() {
        error = "Erreur réseau: $e";
        isLoading = false;
      });
    }
  }

  // ---- Helpers to parse student display ----
  String _studentDisplay(Map<String, dynamic> s) {
    // Back-end peut renvoyer l'objet Student complet (avec user) ou seulement first_name/last_name pairs.
    try {
      if (s.containsKey('user') && s['user'] is Map) {
        final u = Map<String, dynamic>.from(s['user']);
        final fn = (u['first_name'] ?? u['firstname'] ?? '').toString();
        final ln = (u['last_name'] ?? u['lastname'] ?? '').toString();
        if (fn.trim().isNotEmpty || ln.trim().isNotEmpty) return "${fn.trim()} ${ln.trim()}".trim();
        if (u['username'] != null) return u['username'].toString();
      }
      final fn = (s['first_name'] ?? s['firstname'] ?? '').toString();
      final ln = (s['last_name'] ?? s['lastname'] ?? '').toString();
      if (fn.trim().isNotEmpty || ln.trim().isNotEmpty) return "${fn.trim()} ${ln.trim()}".trim();
      if (s['username'] != null) return s['username'].toString();
      if (s['id'] != null) return s['id'].toString();
    } catch (_) {}
    return 'Élève';
  }

  // ---- UI building ----
  Widget _classCard(Map<String, dynamic> cls) {
    final id = cls['id']?.toString() ?? '';
    final name = (cls['name'] ?? 'Classe').toString();
    final level = (cls['level'] is Map) ? (cls['level']['name'] ?? cls['level']['id'] ?? '')?.toString() ?? '' : (cls['level']?.toString() ?? '');
    final studs = (cls['students'] is List) ? List.from(cls['students'] as List) : <dynamic>[];

    final filteredStudents = (search.trim().isEmpty)
        ? studs
        : studs.where((s) {
            try {
              final label = _studentDisplay(s is Map ? Map<String, dynamic>.from(s) : <String, dynamic>{}).toLowerCase();
              return label.contains(search.toLowerCase());
            } catch (_) {
              return false;
            }
          }).toList();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8)]),
      child: Column(children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          leading: CircleAvatar(child: Text((name.isNotEmpty ? name[0] : 'C'))),
          title: Text(name, style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
          subtitle: level.isNotEmpty ? Text("Niveau : $level", style: GoogleFonts.poppins(color: Colors.black54)) : null,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            // button to see class subjects
            IconButton(
              icon: const Icon(Icons.book),
              tooltip: "Matières",
              onPressed: () {
                // open subjects page for this class
                Navigator.push(context, MaterialPageRoute(builder: (_) => SubjectsPage(studentId: null, apiUrl: apiBase))).then((_) => _fetchClasses());
                // note: our SubjectsPage supports a class selector; we can also open by passing arguments if you prefer direct filter
              },
            ),
            IconButton(
              icon: Icon(expanded[id] == true ? Icons.expand_less : Icons.expand_more),
              onPressed: () => setState(() => expanded[id] = !(expanded[id] ?? false)),
            ),
          ]),
        ),
        if (expanded[id] == true)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("${filteredStudents.length} élèves", style: GoogleFonts.poppins(color: Colors.black54)),
              const SizedBox(height: 8),
              if (filteredStudents.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text("Aucun élève affichable pour cette classe (selon votre rôle).", style: GoogleFonts.poppins(color: Colors.black54)))
              else
                Column(
                  children: filteredStudents.map<Widget>((s) {
                    final sm = (s is Map) ? Map<String, dynamic>.from(s) : <String, dynamic>{};
                    final label = _studentDisplay(sm);
                    final sid = sm['id']?.toString() ?? '';
                    return Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(10)),
                      child: Row(children: [
                        CircleAvatar(radius: 18, child: Text(label.isNotEmpty ? label[0].toUpperCase() : 'E')),
                        const SizedBox(width: 10),
                        Expanded(child: Text(label, style: GoogleFonts.poppins(fontWeight: FontWeight.w600))),
                        // quick actions per student
                        IconButton(
                          icon: const Icon(Icons.note),
                          tooltip: "Notes",
                          onPressed: sid.isNotEmpty ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => NotesPage(studentId: sid))) : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.school),
                          tooltip: "Bulletin",
                          onPressed: sid.isNotEmpty
                              ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportCardPage(apiUrl: apiBase, studentId: sid)))
                              : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.schedule),
                          tooltip: "Emploi du temps",
                          onPressed: sid.isNotEmpty ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => TimetablePage(studentId: sid, apiUrl: apiBase))) : null,
                        ),
                      ]),
                    );
                  }).toList(),
                )
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        title: Text('Classes', style: GoogleFonts.poppins(color: Colors.black87, fontWeight: FontWeight.w700)),
        centerTitle: true,
        actions: [IconButton(icon: const Icon(Icons.refresh, color: Colors.black87), onPressed: _fetchClasses)],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(error!, style: GoogleFonts.poppins(color: Colors.red))))
              : Column(children: [
                  // search bar
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        const Icon(Icons.search, color: Colors.black54),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            decoration: InputDecoration(hintText: 'Rechercher une classe / un élève', border: InputBorder.none, hintStyle: GoogleFonts.poppins(color: Colors.black38)),
                            onChanged: (v) => setState(() => search = v),
                          ),
                        ),
                        if (search.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() => search = ''),
                          )
                      ]),
                    ),
                  ),
                  Expanded(
                    child: classes.isEmpty
                        ? Center(child: Text('Aucune classe disponible pour votre profil.', style: GoogleFonts.poppins(color: Colors.black54)))
                        : RefreshIndicator(
                            onRefresh: () async => _fetchClasses(),
                            child: ListView.builder(
                              padding: const EdgeInsets.only(bottom: 24, top: 8),
                              itemCount: classes.length,
                              itemBuilder: (context, idx) {
                                final cls = classes[idx];
                                // if search applies to class name and no student-level match, filter out
                                final name = (cls['name'] ?? '').toString().toLowerCase();
                                final students = (cls['students'] is List) ? List.from(cls['students'] as List) : <dynamic>[];
                                if (search.trim().isNotEmpty) {
                                  final matchesClass = name.contains(search.toLowerCase());
                                  final matchesStudent = students.any((s) {
                                    try {
                                      final label = _studentDisplay(s is Map ? Map<String, dynamic>.from(s) : <String,dynamic>{}).toLowerCase();
                                      return label.contains(search.toLowerCase());
                                    } catch (_) {
                                      return false;
                                    }
                                  });
                                  if (!matchesClass && !matchesStudent) return const SizedBox.shrink();
                                }
                                return _classCard(cls);
                              },
                            ),
                          ),
                  ),
                ]),
    );
  }
}
