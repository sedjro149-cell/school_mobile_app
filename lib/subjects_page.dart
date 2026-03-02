// lib/pages/subjects_page.dart
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'config.dart';

class SubjectsPage extends StatefulWidget {
  final String? studentId; // peut être S000000 ou null (ou P000000 si mal passé)
  final String? apiUrl;
  const SubjectsPage({Key? key, this.studentId, this.apiUrl}) : super(key: key);

  @override
  State<SubjectsPage> createState() => _SubjectsPageState();
}

class _SubjectsPageState extends State<SubjectsPage> with SingleTickerProviderStateMixin {
  final String defaultApi = "${ApiConfig.apiUrl}";
  late final String apiBase;

  bool isLoading = true;
  String? error;

  List<Map<String, dynamic>> subjects = [];
  List<Map<String, dynamic>> availableClasses = [];
  List<Map<String, dynamic>> children = []; // pour les parents: liste d'enfants

  String? selectedClassId;
  String? selectedClassName;

  String? selectedStudentId; // l'ID de l'élève choisi (S000...)
  String? selectedStudentName;

  String searchTerm = '';
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    apiBase = (widget.apiUrl?.trim().isNotEmpty ?? false) ? widget.apiUrl!.trim() : defaultApi;

    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _initializeAndLoad();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  // --- Helpers Couleurs ---
  Color _getSubjectColor(String name) {
    final colors = [
      const Color(0xFF5D9CEC),
      const Color(0xFF4FC1E9),
      const Color(0xFF48CFAD),
      const Color(0xFFA0D468),
      const Color(0xFFFFCE54),
      const Color(0xFFFC6E51),
      const Color(0xFFED5565),
      const Color(0xFFAC92EC),
      const Color(0xFFEC87C0),
      const Color(0xFF656D78),
    ];
    int index = name.codeUnits.fold(0, (p, c) => p + c);
    return colors[index % colors.length];
  }

  Future<Map<String, String>> _buildAuthHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access') ?? '';
    return {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _initializeAndLoad() async {
    setState(() {
      isLoading = true;
      error = null;
      subjects = [];
      availableClasses = [];
      children = [];
      selectedClassId = null;
      selectedClassName = null;
      selectedStudentId = null;
      selectedStudentName = null;
    });

    try {
      final meResp = await http.get(Uri.parse("$apiBase/core/me/"), headers: await _buildAuthHeaders());
      if (meResp.statusCode != 200) throw Exception("Authentification échouée (${meResp.statusCode})");

      final meJson = jsonDecode(meResp.body) as Map<String, dynamic>;
      _parseProfileAndClasses(meJson);

      await _fetchSubjects();

      _animController.forward(from: 0);
    } catch (e) {
      setState(() {
        error = "Erreur: $e";
        isLoading = false;
      });
    }
  }

  void _parseProfileAndClasses(Map<String, dynamic> meJson) {
    List<Map<String, dynamic>> cls = [];
    children = [];
    String role = 'unknown';

    if (meJson.containsKey('students')) role = 'parent';
    else if (meJson.containsKey('school_class')) role = 'student';
    else if (meJson.containsKey('classes')) role = 'teacher';

    if (role == 'student' && meJson['school_class'] is Map) {
      try { cls.add(Map<String, dynamic>.from(meJson['school_class'])); } catch (_) {}
    } else if (role == 'parent') {
      for (var s in (meJson['students'] as List? ?? [])) {
        if (s is Map<String, dynamic>) {
          children.add({
            'id': s['id']?.toString() ?? '',
            'name': "${s['firstname'] ?? ''} ${s['lastname'] ?? ''}".trim(),
            'raw': s,
          });
          if (s['school_class'] is Map) {
            try { cls.add(Map<String, dynamic>.from(s['school_class'])); } catch (_) {}
          }
        }
      }

      // Pré-sélection d'enfant si widget.studentId passe
      if (widget.studentId != null && widget.studentId!.trim().isNotEmpty && widget.studentId!.trim().toUpperCase().startsWith('S')) {
        final found = children.firstWhere((c) => c['id'].toString() == widget.studentId!.toString(), orElse: () => {});
        if (found.isNotEmpty) {
          selectedStudentId = found['id']?.toString();
          selectedStudentName = (found['name']?.toString() ?? '');
        }
      }

      // Si pas de selection et on a des enfants, on peut pré-sélectionner le premier enfant
      if ((selectedStudentId == null || selectedStudentId!.isEmpty) && children.isNotEmpty) {
        selectedStudentId = children.first['id']?.toString();
        selectedStudentName = children.first['name']?.toString();
      }
    } else if (role == 'teacher') {
      for (var c in (meJson['classes'] as List? ?? [])) {
        if (c is Map<String, dynamic>) cls.add(Map<String, dynamic>.from(c));
      }
    }

    // Dedup classes
    final ids = <String>{};
    availableClasses = cls.where((c) {
      final idStr = c['id']?.toString() ?? '';
      if (idStr.isEmpty) return false;
      if (ids.contains(idStr)) return false;
      ids.add(idStr);
      return true;
    }).toList();

    // IMPORTANT: pour parent, ne pas auto-sélectionner une classe (on privilégie l'élève)
    if (availableClasses.isNotEmpty && (selectedClassId == null || selectedClassId!.isEmpty)) {
      // auto-select only for non-parent roles
      if (!(meJson.containsKey('students'))) {
        selectedClassId = availableClasses.first['id']?.toString();
        selectedClassName = availableClasses.first['name']?.toString();
      }
    }
  }

  Future<void> _fetchSubjects() async {
    setState(() {
      isLoading = true;
      error = null;
      subjects = [];
    });

    try {
      // Construire queryParams comme dans ReportCardPage
      final queryParams = <String, String>{};

      // Priorité : student (selectedStudentId puis widget.studentId)
      String? studentToUse;
      if (selectedStudentId != null && selectedStudentId!.isNotEmpty) {
        studentToUse = selectedStudentId;
      } else if (widget.studentId != null && widget.studentId!.trim().isNotEmpty && widget.studentId!.trim().toUpperCase().startsWith('S')) {
        studentToUse = widget.studentId!.trim();
      }

      if (studentToUse != null) {
        queryParams['student_id'] = studentToUse;
      } else if (selectedClassId != null && selectedClassId!.isNotEmpty) {
        queryParams['school_class'] = selectedClassId!;
      }

      final uri = Uri.parse("$apiBase/academics/class-subjects/").replace(queryParameters: queryParams.isEmpty ? null : queryParams);

      // debug : afficher l'URI construit pour vérifier ce qui part
      // (utile pour debugging via log de l'app)
      print("Subjects GET -> $uri");

      final response = await http.get(uri, headers: await _buildAuthHeaders());

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          setState(() {
            subjects = decoded.map((e) {
              if (e is Map<String, dynamic>) return Map<String, dynamic>.from(e);
              return <String, dynamic>{};
            }).toList();
            isLoading = false;
          });
        } else if (decoded is Map) {
          // parfois un objet unique
          setState(() {
            subjects = [Map<String, dynamic>.from(decoded)];
            isLoading = false;
          });
        } else {
          setState(() {
            subjects = [];
            isLoading = false;
          });
        }
      } else if (response.statusCode == 401) {
        setState(() {
          error = "Session expirée. Veuillez vous reconnecter.";
          isLoading = false;
        });
      } else {
        setState(() {
          error = "Erreur ${response.statusCode}: Impossible de récupérer les matières.";
          isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        error = "Erreur réseau : $e";
        isLoading = false;
      });
    }
  }

  // --- Filtering & helpers ---
  List<Map<String, dynamic>> _filteredSubjects() {
    if (searchTerm.isEmpty) return subjects;
    return subjects.where((s) {
      final name = _getVal(s, 'name').toLowerCase();
      return name.contains(searchTerm.toLowerCase());
    }).toList();
  }

  String _getVal(Map<String, dynamic> item, String key) {
    if (item.containsKey(key) && item[key] != null) return item[key].toString();
    if (item['subject'] is Map && (item['subject'] as Map).containsKey(key) && item['subject'][key] != null) return item['subject'][key].toString();
    if (key == 'name') return item['subject_name']?.toString() ?? 'Matière';
    return '';
  }

  bool _getBool(Map<String, dynamic> item, String key) {
    if (item.containsKey(key) && item[key] == true) return true;
    if (item['subject'] is Map && item['subject'][key] == true) return true;
    return false;
  }

  // --- UI ---
  @override
  Widget build(BuildContext context) {
    final filtered = _filteredSubjects();

    return Scaffold(
      backgroundColor: const Color(0xFFF2F5F9),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            _buildSliverAppBar(),
            _buildStickySearchBar(),
            if (isLoading)
              const SliverFillRemaining(child: Center(child: CircularProgressIndicator(color: Colors.indigo)))
            else if (error != null)
              SliverFillRemaining(child: Center(child: Text(error!, style: GoogleFonts.poppins(color: Colors.red))))
            else if (filtered.isEmpty)
              _buildEmptyState()
            else
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 30),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = filtered[index];
                      return AnimatedBuilder(
                        animation: _animController,
                        builder: (context, child) {
                          final double start = (index * 0.05).clamp(0.0, 1.0);
                          final double end = (start + 0.4).clamp(0.0, 1.0);
                          final anim = CurvedAnimation(parent: _animController, curve: Interval(start, end, curve: Curves.easeOut));
                          return Transform.translate(
                            offset: Offset(0, 50 * (1 - anim.value)),
                            child: Opacity(opacity: anim.value, child: child),
                          );
                        },
                        child: _buildSubjectCard(item),
                      );
                    },
                    childCount: filtered.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliverAppBar() {
    final titleText = availableClasses.length > 1
      ? (selectedClassName ?? 'Matières')
      : (children.isNotEmpty ? (selectedStudentName ?? 'Programme') : 'Programme');

    return SliverAppBar(
      expandedHeight: 140.0,
      floating: false,
      pinned: true,
      backgroundColor: Colors.indigo,
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.only(left: 20, bottom: 16),
        title: Text(
          titleText,
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        background: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [Colors.indigo.shade800, Colors.indigo.shade400], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Stack(
            children: [
              Positioned(right: -30, top: -20, child: Icon(FontAwesomeIcons.bookOpen, size: 150, color: Colors.white.withOpacity(0.1))),
              Positioned(
                bottom: 60, left: 20,
                child: Row(
                  children: [
                    if (children.length > 1)
                      GestureDetector(
                        onTap: _showStudentSelector,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            children: [
                              Text(selectedStudentName ?? "Choisir un enfant", style: GoogleFonts.poppins(fontSize: 10, color: Colors.white)),
                              const SizedBox(width: 4),
                              const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 14)
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    if (availableClasses.length > 1)
                      GestureDetector(
                        onTap: _showClassSelector,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            children: [
                              Text("Changer de classe", style: GoogleFonts.poppins(fontSize: 10, color: Colors.white)),
                              const SizedBox(width: 4),
                              const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 14)
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              )
            ],
          ),
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh, color: Colors.white70),
          onPressed: _initializeAndLoad,
        )
      ],
    );
  }

  Widget _buildStickySearchBar() {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _SliverSearchDelegate(
        child: Container(
          height: 70,
          color: const Color(0xFFF2F5F9),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(15),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: TextField(
              onChanged: (v) => setState(() => searchTerm = v),
              decoration: InputDecoration(
                hintText: "Rechercher une matière...",
                hintStyle: GoogleFonts.poppins(color: Colors.grey.shade400, fontSize: 14),
                prefixIcon: Icon(Icons.search, color: Colors.grey.shade400),
                suffixIcon: searchTerm.isNotEmpty ? IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => searchTerm = '')) : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubjectCard(Map<String, dynamic> item) {
    final name = _getVal(item, 'name');
    final color = _getSubjectColor(name);
    final coeff = double.tryParse(_getVal(item, 'coefficient'));
    final hours = double.tryParse(_getVal(item, 'hours_per_week'));
    final isOptional = _getBool(item, 'is_optional');

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: color.withOpacity(0.08), blurRadius: 15, offset: const Offset(0, 6)),
          BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 2, offset: const Offset(0, 1)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {}, // À étendre
            splashColor: color.withOpacity(0.1),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 56, height: 56,
                    decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
                    child: Center(
                      child: FaIcon(isOptional ? FontAwesomeIcons.star : FontAwesomeIcons.bookOpen, color: color, size: 22),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (isOptional)
                              Container(
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(6)),
                                child: Text("Option", style: GoogleFonts.poppins(fontSize: 10, color: Colors.orange.shade800, fontWeight: FontWeight.w600)),
                              ),
                            Text(availableClasses.length > 1 ? (selectedClassName ?? 'Classe') : 'Matière principale',
                                style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade500)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (coeff != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Text("Coeff ${coeff.toStringAsFixed(0)}", style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.black54)),
                        ),
                      if (hours != null)
                        Row(
                          children: [
                            Icon(Icons.access_time_rounded, size: 12, color: color.withOpacity(0.7)),
                            const SizedBox(width: 4),
                            Text("${hours.toStringAsFixed(0)}h", style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
                          ],
                        )
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SliverFillRemaining(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Colors.indigo.shade50, shape: BoxShape.circle), child: Icon(Icons.search_off_rounded, size: 50, color: Colors.indigo.shade200)),
            const SizedBox(height: 16),
            Text("Aucune matière trouvée", style: GoogleFonts.poppins(color: Colors.grey, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  void _showClassSelector() {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => Container(
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Sélectionner une classe", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              ...availableClasses.map((c) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(8)), child: Icon(Icons.class_, color: Colors.indigo.shade400, size: 20)),
                title: Text(c['name']?.toString() ?? '', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                trailing: selectedClassId == c['id']?.toString() ? const Icon(Icons.check_circle, color: Colors.green) : null,
                onTap: () {
                  setState(() {
                    selectedClassId = c['id']?.toString();
                    selectedClassName = c['name']?.toString();
                    // Choix explicite de classe -> effacer sélection d'élève
                    selectedStudentId = null;
                    selectedStudentName = null;
                  });
                  Navigator.pop(context);
                  _fetchSubjects();
                },
              )).toList(),
              const SizedBox(height: 20),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    selectedClassId = null;
                    selectedClassName = null;
                  });
                  Navigator.pop(context);
                  _fetchSubjects();
                },
                icon: const Icon(Icons.clear),
                label: const Text("Voir matières par élève"),
              ),
              const SizedBox(height: 8),
            ],
          ),
        )
    );
  }

  void _showStudentSelector() {
    if (children.isEmpty) return;
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => Container(
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Sélectionner un enfant", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              ...children.map((c) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text((c['name']?.toString().isNotEmpty ?? false) ? c['name'][0].toString() : '?')),
                title: Text(c['name']?.toString() ?? '', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                trailing: selectedStudentId == c['id']?.toString() ? const Icon(Icons.check_circle, color: Colors.green) : null,
                onTap: () {
                  setState(() {
                    selectedStudentId = c['id']?.toString();
                    selectedStudentName = c['name']?.toString();
                    // Choix d'un enfant -> efface sélection de classe (forcer filtre par élève)
                    selectedClassId = null;
                    selectedClassName = null;
                  });
                  Navigator.pop(context);
                  _fetchSubjects();
                },
              )).toList(),
              const SizedBox(height: 12),
            ],
          ),
        )
    );
  }
}

class _SliverSearchDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  _SliverSearchDelegate({required this.child});
  @override
  double get minExtent => 70;
  @override
  double get maxExtent => 70;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;
  @override
  bool shouldRebuild(_SliverSearchDelegate oldDelegate) => false;
}
