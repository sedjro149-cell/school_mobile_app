// child_details_page.dart
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Config & Pages
import 'config.dart';
import 'report_card_page.dart';
import 'timetable_page.dart';
import 'fees_page.dart';

class ChildDetailsPage extends StatefulWidget {
  const ChildDetailsPage({Key? key}) : super(key: key);

  @override
  State<ChildDetailsPage> createState() => _ChildDetailsPageState();
}

class _ChildDetailsPageState extends State<ChildDetailsPage> with SingleTickerProviderStateMixin {
  // --- Configuration & State ---
  final String baseApi = "${ApiConfig.apiUrl}";
  bool isLoading = true;
  String? error;
  
  Map<String, dynamic>? parentProfile;
  List<Map<String, dynamic>> children = [];
  String? selectedChildId;

  late AnimationController _animController;

  // --- Couleurs & Styles (Thème Local) ---
  final Color _primaryColor = const Color(0xFF4F46E5); // Indigo vibrant
  final Color _bgBase = const Color(0xFFF8FAFC); // Slate 50
  final Color _cardBg = Colors.white;
  
  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _fetchProfile();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  // --- Helpers Utilitaires ---
  Map<String, dynamic> _asMap(dynamic maybe) {
    if (maybe == null) return {};
    if (maybe is Map) {
      try { return Map<String, dynamic>.from(maybe); } catch (_) {}
    }
    return {};
  }

  String _displayNameFrom(Map<String, dynamic> userOrRoot) {
    if (userOrRoot.isEmpty) return 'Parent';
    Map<String, dynamic> userMap = userOrRoot;
    if (userOrRoot.containsKey('user') && userOrRoot['user'] is Map) {
      userMap = Map<String, dynamic>.from(userOrRoot['user']);
    }
    final first = (userMap['first_name'] ?? userMap['firstname'] ?? '').toString();
    final last = (userMap['last_name'] ?? userMap['lastname'] ?? '').toString();
    if (first.isNotEmpty || last.isNotEmpty) {
      return "${first.trim()} ${last.trim()}".trim();
    }
    return userMap['username']?.toString() ?? 'Parent';
  }

  String _formatSex(String? s) {
    if (s == null) return '-';
    final v = s.toLowerCase();
    if (v == 'm' || v == 'male' || v == 'masculin') return 'Masculin';
    if (v == 'f' || v == 'female' || v == 'feminin' || v == 'féminin') return 'Féminin';
    return s.toUpperCase();
  }

  String _computeAge(String? dob) {
    if (dob == null || dob.trim().isEmpty) return '-';
    try {
      // accepte format ISO yyyy-mm-dd ou yyyy-mm-ddTHH:MM:SS
      final d = DateTime.parse(dob);
      final now = DateTime.now();
      int years = now.year - d.year;
      if (now.month < d.month || (now.month == d.month && now.day < d.day)) years--;
      return "$years ans";
    } catch (_) {
      return '-';
    }
  }

  // --- Logique Auth & API (Intouchée pour garantir la stabilité) ---

  Future<Map<String, String>> _authHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access');
    return {
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<bool> _tryRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    final refresh = prefs.getString('refresh');
    if (refresh == null) return false;
    try {
      final r = await http.post(Uri.parse("$baseApi/token/refresh/"),
          headers: {'Content-Type': 'application/json'}, body: jsonEncode({'refresh': refresh}));
      if (r.statusCode == 200) {
        final body = jsonDecode(r.body);
        await prefs.setString('access', body['access']);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<http.Response> _getWithAuth(String url) async {
    var resp = await http.get(Uri.parse(url), headers: await _authHeaders());
    if (resp.statusCode == 401) {
      if (await _tryRefreshToken()) {
        resp = await http.get(Uri.parse(url), headers: await _authHeaders());
      }
    }
    return resp;
  }

  // --- NOUVELLE LOGIQUE : récupération robuste des enfants ---
  Future<void> _fetchProfile() async {
    setState(() { isLoading = true; error = null; });
    try {
      // 1) Récupérer /core/me/ pour le profil parent (affichage prénom+nom)
      final meResp = await _getWithAuth("$baseApi/core/me/");
      if (meResp.statusCode == 200) {
        try {
          final meJson = jsonDecode(meResp.body) as Map<String, dynamic>;
          parentProfile = meJson;
        } catch (_) {
          parentProfile = null;
        }
      } else {
        // garde parentProfile null mais continue (on veut tenter d'obtenir enfants)
        print("Warning: /core/me/ -> ${meResp.statusCode}");
      }

      // 2) Tenter de récupérer la liste d'enfants via l'endpoint recommandé /core/students/
      List<Map<String, dynamic>> kids = [];
      try {
        final studentsUri = "$baseApi/core/students/";
        final resp = await _getWithAuth(studentsUri);
        print("GET $studentsUri -> ${resp.statusCode}");
        print("body(${resp.statusCode}): ${resp.body?.toString().substring(0, resp.body.length > 800 ? 800 : resp.body.length)}");
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is List) {
            kids = decoded.map((e) {
              if (e is Map) {
                try { return Map<String, dynamic>.from(e); } catch (_) { return <String,dynamic>{}; }
              }
              return <String,dynamic>{};
            }).where((m) => m.isNotEmpty).toList();
          } else if (decoded is Map && decoded.containsKey('results')) {
            final res = decoded['results'] as List? ?? [];
            kids = res.map((e) {
              if (e is Map) {
                try { return Map<String, dynamic>.from(e); } catch (_) { return <String,dynamic>{}; }
              }
              return <String,dynamic>{};
            }).where((m) => m.isNotEmpty).toList();
          }
        } else {
          final adminUri = "$baseApi/core/admin/students/";
          final adminResp = await _getWithAuth(adminUri);
          print("GET $adminUri -> ${adminResp.statusCode}");
          if (adminResp.statusCode == 200) {
            final decoded = jsonDecode(adminResp.body);
            if (decoded is List) {
              kids = decoded.map((e) {
                if (e is Map) {
                  try { return Map<String, dynamic>.from(e); } catch (_) { return <String,dynamic>{}; }
                }
                return <String,dynamic>{};
              }).where((m) => m.isNotEmpty).toList();
            } else if (decoded is Map && decoded.containsKey('results')) {
              final res = decoded['results'] as List? ?? [];
              kids = res.map((e) {
                if (e is Map) {
                  try { return Map<String, dynamic>.from(e); } catch (_) { return <String,dynamic>{}; }
                }
                return <String,dynamic>{};
              }).where((m) => m.isNotEmpty).toList();
            }
          } else {
            print("Neither /core/students/ nor /core/admin/students/ returned 200.");
          }
        }
      } catch (e) {
        print("Error fetching students list: $e");
      }

      // 3) Si on a des enfants, vérifier pour chaque si des champs clés manquent.
      if (kids.isNotEmpty) {
        for (int i = 0; i < kids.length; i++) {
          final k = kids[i];
          final bool missingFirstname = (k['firstname'] == null || k['firstname'].toString().trim().isEmpty)
              && !(k['user'] is Map && (k['user']['first_name'] != null && k['user']['first_name'].toString().isNotEmpty));
          final bool missingLastname = (k['lastname'] == null || k['lastname'].toString().trim().isEmpty)
              && !(k['user'] is Map && (k['user']['last_name'] != null && k['user']['last_name'].toString().isNotEmpty));
          final bool missingClass = (k['school_class'] == null) || (k['school_class'] is Map && (k['school_class']['name'] == null));
          final bool missingSex = (k['sex'] == null || k['sex'].toString().trim().isEmpty);

          if (missingFirstname || missingLastname || missingClass || missingSex) {
            final sid = k['id']?.toString();
            if (sid != null && sid.isNotEmpty) {
              try {
                final detailUri = "$baseApi/core/admin/students/$sid/";
                final dResp = await _getWithAuth(detailUri);
                print("GET $detailUri -> ${dResp.statusCode}");
                if (dResp.statusCode == 200) {
                  final decoded = jsonDecode(dResp.body);
                  if (decoded is Map) {
                    final detailMap = Map<String, dynamic>.from(decoded);
                    detailMap.forEach((key, val) {
                      if (val != null && (k[key] == null || k[key].toString().trim().isEmpty)) {
                        k[key] = val;
                      }
                    });
                    kids[i] = k;
                  }
                } else {
                  // ignore
                }
              } catch (e) {
                print("Error fetching detail for $sid : $e");
              }
            }
          }
        }
      }

      // 4) Si on n'a toujours rien, tenter d'extraire du /core/me/
      if (kids.isEmpty && parentProfile != null) {
        try {
          final p = parentProfile!;
          if (p.containsKey('students') && p['students'] is List) {
            final raw = p['students'] as List;
            kids = raw.map((e) {
              if (e is Map) {
                try { return Map<String, dynamic>.from(e); } catch (_) { return <String,dynamic>{}; }
              }
              return <String,dynamic>{};
            }).where((m) => m.isNotEmpty).toList();
          }
        } catch (_) {}
      }

      // 5) Mise à jour du state
      setState(() {
        children = kids;
        if (children.isNotEmpty && (selectedChildId == null || !children.any((c) => c['id'].toString() == selectedChildId))) {
          selectedChildId = children.first['id']?.toString();
        }
        isLoading = false;
        if (children.isEmpty) error = "Aucun enfant trouvé pour ce compte.";
      });

      _animController.forward(from: 0.0);
    } catch (e) {
      setState(() { error = e.toString(); isLoading = false; });
    }
  }

  // --- UI BUILDERS (modifiés pour la robustesse) ---

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map && args.containsKey('student_id')) {
      final sid = args['student_id']?.toString();
      if (sid != null && sid.isNotEmpty) selectedChildId = sid;
    }

    if (isLoading) return _buildLoadingState();
    if (error != null) return _buildErrorState();
    if (children.isEmpty) return _buildEmptyState();

    final activeChild = children.firstWhere(
      (c) => c['id'].toString() == selectedChildId, 
      orElse: () => children.first
    );

    return Scaffold(
      backgroundColor: _bgBase,
      body: Stack(
        children: [
          Positioned(
            top: -100, right: -50,
            child: Container(
              width: 300, height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [_primaryColor.withOpacity(0.2), Colors.transparent]),
              ),
            ),
          ),
          
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 20),
                _buildChildSelector(),
                const SizedBox(height: 20),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(position: Tween(begin: const Offset(0, 0.1), end: Offset.zero).animate(animation), child: child)),
                    child: SingleChildScrollView(
                      key: ValueKey<String>(selectedChildId ?? 'none'),
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      child: Column(
                        children: [
                          _buildStudentIdentityCard(activeChild),
                          const SizedBox(height: 25),
                          _buildSectionTitle("Tableau de bord"),
                          const SizedBox(height: 15),
                          _buildDashboardGrid(activeChild),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    String parentName = 'Parent';
    if (parentProfile != null) {
      final p = parentProfile!;
      Map<String, dynamic> userMap = _asMap(p['user']);
      if (userMap.isNotEmpty) parentName = _displayNameFrom(userMap);
      else parentName = _displayNameFrom(p);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Bonjour,", style: GoogleFonts.poppins(fontSize: 14, color: Colors.grey.shade600)),
              Text(parentName.isNotEmpty ? parentName : "Parent", 
                style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.w700, color: Colors.black87)),
            ],
          ),
          Container(
            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)]),
            child: IconButton(
              icon: const Icon(Icons.refresh_rounded), 
              color: _primaryColor,
              onPressed: _fetchProfile,
            ),
          )
        ],
      ),
    );
  }

  Widget _buildChildSelector() {
    if (children.length < 2) return const SizedBox.shrink();

    return SizedBox(
      height: 90,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: children.length,
        itemBuilder: (ctx, index) {
          final child = children[index];
          final id = child['id']?.toString() ?? index.toString();
          final isSelected = id == selectedChildId;
          final userMap = _asMap(child['user']);
          final firstName = (userMap['first_name'] ?? child['firstname'] ?? userMap['username'] ?? 'Child').toString();

          return GestureDetector(
            onTap: () => setState(() => selectedChildId = id),
            child: Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? _primaryColor : Colors.transparent,
                        width: isSelected ? 2.5 : 0,
                      ),
                      boxShadow: isSelected ? [BoxShadow(color: _primaryColor.withOpacity(0.3), blurRadius: 12)] : [],
                    ),
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: isSelected ? _primaryColor : Colors.grey.shade200,
                      child: CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.white,
                        child: Text(
                          firstName.isNotEmpty ? firstName.substring(0, 1).toUpperCase() : '?',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.bold, 
                            fontSize: 20,
                            color: isSelected ? _primaryColor : Colors.grey.shade400
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 64,
                    child: Text(
                      firstName,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                        color: isSelected ? Colors.black87 : Colors.grey,
                      ),
                    ),
                  )
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStudentIdentityCard(Map<String, dynamic> child) {
    final user = _asMap(child['user']);
    final schoolClass = _asMap(child['school_class']);
    final firstName = (child['firstname'] ?? user['first_name'] ?? '').toString();
    final lastName = (child['lastname'] ?? user['last_name'] ?? '').toString();
    final fullName = [firstName, lastName].where((s) => s.isNotEmpty).join(' ').trim();
    final className = schoolClass['name'] ?? 'Classe inconnue';
    final level = schoolClass['level'] ?? '';
    final matricule = child['matricule'] ?? child['id'] ?? '-';
    final sex = _formatSex(child['sex']?.toString());
    final dob = child['date_of_birth']?.toString() ?? '-';
    final email = user['email']?.toString() ?? '-';
    final age = _computeAge(child['date_of_birth']?.toString());

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [_primaryColor, const Color(0xFF6366F1)],
          begin: Alignment.topLeft, end: Alignment.bottomRight
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(color: _primaryColor.withOpacity(0.4), blurRadius: 20, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), shape: BoxShape.circle),
                child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(20)),
                child: Text("Année 2024-2025", style: GoogleFonts.poppins(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500)),
              )
            ],
          ),
          const SizedBox(height: 20),
          Text(fullName.isNotEmpty ? fullName : 'Étudiant', style: GoogleFonts.poppins(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),

          // Chips (wrap to avoid overflow)
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _labelValueChip("Prénom", firstName.isNotEmpty ? firstName : "-"),
              _labelValueChip("Nom", lastName.isNotEmpty ? lastName : "-"),
              _labelValueChip("Classe", className.toString()),
            ],
          ),

          const SizedBox(height: 12),

          // badges (class, sexe, date naiss)
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _infoBadge(Icons.class_, className),
              _infoBadge(Icons.person, sex),
              _infoBadge(Icons.calendar_today, dob),
            ],
          ),

          const SizedBox(height: 12),

          // email (flexible)
          if (email != '-' && email.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Text(
                email,
                style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),

          const SizedBox(height: 16),

          // mini stats (no duplicate 'sex' to avoid duplication)
          Row(
            children: [
               _buildMiniStat("Matricule", matricule.toString()),
               Container(height: 20, width: 1, color: Colors.white.withOpacity(0.3), margin: const EdgeInsets.symmetric(horizontal: 15)),
               _buildMiniStat("Niveau", level?.toString() ?? className.toString()),
               Container(height: 20, width: 1, color: Colors.white.withOpacity(0.3), margin: const EdgeInsets.symmetric(horizontal: 15)),
               _buildMiniStat("Âge", age),
            ],
          )
        ],
      ),
    );
  }

  Widget _labelValueChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: GoogleFonts.poppins(color: Colors.white70, fontSize: 10, letterSpacing: 0.6)),
          const SizedBox(height: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(value, style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _infoBadge(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white70),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(text, style: GoogleFonts.poppins(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.6), fontSize: 10, letterSpacing: 1)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: Text(value, style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Row(
      children: [
        Text(title, style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87)),
      ],
    );
  }

  Widget _buildDashboardGrid(Map<String, dynamic> child) {
    final idStr = child['id']?.toString() ?? '';

    final List<Map<String, dynamic>> actions = [
      {
        'title': 'Bulletin',
        'subtitle': 'Rapports trimestriels',
        'icon': Icons.description_outlined,
        'color': Colors.blue.shade400,
        'bg': Colors.blue.shade50,
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportCardPage(apiUrl: baseApi, studentId: idStr))),
      },
      {
        'title': 'Emploi du temps',
        'subtitle': 'Planning hebdo',
        'icon': Icons.calendar_month_rounded,
        'color': Colors.purple.shade400,
        'bg': Colors.purple.shade50,
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => TimetablePage(studentId: idStr, apiUrl: baseApi))),
      },
      {
        'title': 'Frais & Paiements',
        'subtitle': 'État financier et paiements',
        'icon': Icons.account_balance_wallet_outlined,
        'color': Colors.green.shade400,
        'bg': Colors.green.shade50,
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => FeesPage())),
        'fullWidth': true,
      },
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        double width = constraints.maxWidth;
        // responsive: small screens -> 1 column, else 2
        final bool singleColumn = width < 520;
        final double gap = 15;
        final int columns = singleColumn ? 1 : 2;
        final double itemWidth = (width - (gap * (columns - 1))) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: actions.map((item) {
            final isFull = item['fullWidth'] == true;
            final double w = isFull ? width : itemWidth;
            return SizedBox(
              width: w,
              child: _buildActionCard(item),
            );
          }).toList(),
        );
      }
    );
  }

  Widget _buildActionCard(Map<String, dynamic> item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item['onTap'],
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: Colors.grey.shade200, blurRadius: 10, offset: const Offset(0, 5)),
            ],
            border: Border.all(color: Colors.grey.shade100),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: item['bg'],
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(child: Icon(item['icon'], color: item['color'], size: 20)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(item['title'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 15, color: Colors.black87), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(item['subtitle'], style: GoogleFonts.poppins(fontWeight: FontWeight.w400, fontSize: 12, color: Colors.grey.shade500), maxLines: 2, softWrap: true, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: Colors.grey.shade300),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text("Chargement des données...", style: GoogleFonts.poppins(color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Scaffold(
      appBar: AppBar(title: const Text("Oups"), centerTitle: true),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.wifi_off_rounded, size: 64, color: Colors.red.shade300),
              const SizedBox(height: 16),
              Text(error ?? "Une erreur inconnue est survenue", textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 16)),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _fetchProfile,
                icon: const Icon(Icons.refresh),
                label: const Text("Réessayer"),
                style: ElevatedButton.styleFrom(backgroundColor: _primaryColor, foregroundColor: Colors.white),
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Scaffold(
      appBar: AppBar(title: const Text("Enfant(s)")),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.family_restroom, size: 80, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text("Aucun enfant associé", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
