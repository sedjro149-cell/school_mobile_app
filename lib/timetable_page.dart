// lib/pages/timetable_page.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'config.dart';

class TimetablePage extends StatefulWidget {
  final String studentId;
  final String? apiUrl;
  const TimetablePage({Key? key, required this.studentId, this.apiUrl}) : super(key: key);

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> with SingleTickerProviderStateMixin {
  final String defaultApi = ApiConfig.apiUrl;
  late final String apiBase;

  bool isLoading = true;
  String? error;

  // Données normalisées : keys = weekday(int 1..7) -> list of normalized slot maps
  Map<int, List<Map<String, dynamic>>> slotsByWeekday = {};
  
  // Liste des classes disponibles. Structure: {id, name, level, child_name}
  List<Map<String, dynamic>> availableClasses = [];
  
  String? selectedClassId;
  String? selectedClassName;
  String? selectedChildName; // Pour afficher "Emploi du temps de Junior"

  int _selectedWeekday = 1;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    apiBase = (widget.apiUrl?.trim().isNotEmpty ?? false) ? widget.apiUrl!.trim() : defaultApi;
    final now = DateTime.now().weekday;
    _selectedWeekday = (now >= 1 && now <= 7) ? now : 1;
    _initAndFetch();
  }

  // -----------------------------
  // Helpers : normalization / parsing
  // -----------------------------
  Future<Map<String, String>> _authHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access');
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (token != null && token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  int _parseWeekday(dynamic v) {
    try {
      if (v == null) return 1;
      if (v is int) {
        if (v >= 1 && v <= 7) return v;
        if (v >= 0 && v <= 6) return v == 0 ? 7 : v;
      }
      final s = v.toString().trim();
      final maybe = int.tryParse(RegExp(r'\d+').stringMatch(s) ?? '');
      if (maybe != null) {
        if (maybe >= 1 && maybe <= 7) return maybe;
        if (maybe >= 0 && maybe <= 6) return maybe == 0 ? 7 : maybe;
      }
      final lower = s.toLowerCase();
      if (lower.startsWith('mon') || lower.startsWith('lun')) return 1;
      if (lower.startsWith('tue') || lower.startsWith('mar')) return 2;
      if (lower.startsWith('wed') || lower.startsWith('mer')) return 3;
      if (lower.startsWith('thu') || lower.startsWith('jeu')) return 4;
      if (lower.startsWith('fri') || lower.startsWith('ven')) return 5;
      if (lower.startsWith('sat') || lower.startsWith('sam')) return 6;
      if (lower.startsWith('sun') || lower.startsWith('dim')) return 7;
    } catch (_) {}
    return 1;
  }

  String _formatTime(dynamic t) {
    try {
      if (t == null) return "00:00";
      if (t is DateTime) {
        final h = t.hour.toString().padLeft(2, '0');
        final m = t.minute.toString().padLeft(2, '0');
        return "$h:$m";
      }
      String s = t.toString().trim();
      if (s.isEmpty) return "00:00";
      // Gère le format HH:MM:SS
      if (s.contains(':')) {
        final parts = s.split(':');
        final hh = (parts.isNotEmpty ? parts[0].padLeft(2, '0') : '00');
        final mm = (parts.length > 1 ? parts[1].padLeft(2, '0') : '00');
        // On ignore les secondes si elles existent
        return "$hh:$mm";
      }
      // Gère les formats bruts (ex: 1500)
      final digits = RegExp(r'\d+').stringMatch(s) ?? '';
      if (digits.length >= 3) {
        final asInt = int.tryParse(digits) ?? 0;
        final hh = (asInt ~/ 100).toString().padLeft(2, '0');
        final mm = (asInt % 100).toString().padLeft(2, '0');
        return "$hh:$mm";
      }
    } catch (_) {}
    return "00:00";
  }

  int _timeComparable(dynamic s) {
    final formatted = _formatTime(s);
    final parts = formatted.split(':');
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return h * 60 + m;
  }

  Map<String, dynamic> _extractClass(dynamic json) {
    final id = json == null ? '' : (json['id']?.toString() ?? json['identifier']?.toString() ?? '');
    final name = json == null ? 'Classe' : (json['name']?.toString() ?? json['label']?.toString() ?? 'Classe');
    final level = json == null ? '' : (json['level']?.toString() ?? '');
    return {'id': id, 'name': name, 'level': level};
  }

  // -----------------------------
  // CORRECTION CRITIQUE : Parsing Intelligent
  // -----------------------------
  Map<String, dynamic> _normalizeSlot(dynamic raw) {
    final Map<String, dynamic> out = {};

    if (raw is Map) {
      raw.forEach((k, v) {
        out[k.toString()] = v;
      });
    }

    // 1. Récupération prioritaire des NOMS à la racine (ex: "subject_name": "Français")
    String subjectName = out['subject_name']?.toString() ?? '';
    String teacherName = out['teacher_name']?.toString() ?? '';
    String roomName = out['room']?.toString() ?? out['room_name']?.toString() ?? '';

    // 2. Fallback Subject : Si vide, on cherche dans l'objet imbriqué
    if (subjectName.isEmpty || subjectName == 'null') {
      final sub = out['subject'];
      if (sub is Map) {
        subjectName = sub['name']?.toString() ?? sub['label']?.toString() ?? 'Matière';
      } else if (sub != null) {
        // C'est un ID (ex: 4), on n'affiche rien ou "Matière" pour ne pas montrer l'ID
        subjectName = 'Matière';
      }
    }

    // 3. Fallback Teacher : Si vide, on cherche dans l'objet imbriqué
    if (teacherName.isEmpty || teacherName == 'null') {
      final t = out['teacher'];
      if (t is Map) {
        teacherName = (t['user']?['last_name'] ?? t['last_name'] ?? t['name'] ?? '').toString();
      } else if (t != null) {
        // Si c'est un ID (ex: T332038), on ne l'affiche pas
        final tStr = t.toString();
        // On n'affiche que si ça ne ressemble pas à un ID bizarre
        if (!tStr.startsWith('T') && tStr.length > 2) {
           teacherName = tStr;
        } else {
           teacherName = '';
        }
      }
    }

    out['subject_name'] = (subjectName.isEmpty || subjectName == 'null') ? 'Matière' : subjectName;
    out['teacher_name'] = (teacherName == 'null') ? '' : teacherName;
    out['room'] = (roomName == 'null') ? '' : roomName;

    // Champs standards
    out['weekday'] = _parseWeekday(out['weekday'] ?? out['day'] ?? out['week_day'] ?? out['weekDay']);
    out['starts_at'] = _formatTime(out['starts_at'] ?? out['start'] ?? out['startsAt'] ?? out['time']);
    out['ends_at'] = _formatTime(out['ends_at'] ?? out['end'] ?? out['endsAt'] ?? out['time_end'] ?? out['timeEnd']);
    out['id'] = out['id']?.toString() ?? '';

    // --- NOUVEAU : normaliser school_class et school_class_name ---
    String schoolClassId = '';
    String schoolClassName = '';

    // plusieurs clés possibles selon l'API
    final dynamic scCandidate = out['school_class'] ?? out['class'] ?? out['schoolClass'] ?? out['school_class_id'] ?? out['schoolClassId'] ?? out['class_id'];

    if (scCandidate != null) {
      if (scCandidate is Map) {
        schoolClassId = (scCandidate['id'] ?? scCandidate['identifier'])?.toString() ?? '';
        schoolClassName = (scCandidate['name'] ?? scCandidate['label'])?.toString() ?? '';
      } else {
        final s = scCandidate.toString();
        final digits = RegExp(r'\d+').stringMatch(s) ?? '';
        if (digits.isNotEmpty) {
          schoolClassId = digits;
        } else {
          schoolClassName = s;
        }
      }
    }

    // fallback si l'API renvoie explicitement un champ school_class_id
    if ((out['school_class_id'] ?? out['class_id'] ?? out['schoolClassId']) != null) {
      schoolClassId = (out['school_class_id'] ?? out['class_id'] ?? out['schoolClassId']).toString();
    }

    out['school_class'] = schoolClassId; // on garde l'id (string) dans cette clé
    out['school_class_name'] = schoolClassName.isNotEmpty ? schoolClassName : (out['school_class_name']?.toString() ?? out['school_class_label']?.toString() ?? '');

    return out;
  }

  // -----------------------------
  // Fetching
  // -----------------------------
  Future<void> _initAndFetch() async {
    setState(() {
      isLoading = true;
      error = null;
    });
    try {
      await _fetchProfileAndClasses();
      await _fetchTimetableEntries();
    } catch (e) {
      setState(() {
        error = "Erreur de chargement: $e";
        isLoading = false;
      });
    }
  }

  Future<void> _fetchProfileAndClasses() async {
    final uri = Uri.parse("$apiBase/core/me/");
    final resp = await http.get(uri, headers: await _authHeaders());
    if (resp.statusCode != 200) throw Exception("Auth Failed (${resp.statusCode})");

    final me = jsonDecode(resp.body) as Map<String, dynamic>;
    List<Map<String, dynamic>> rawClasses = [];
    String role = 'student';

    if (me.containsKey('students') && (me['students'] is List)) role = 'parent';
    else if (me.containsKey('classes') || me.containsKey('subject')) role = 'teacher';
    else if (me.containsKey('school_class')) role = 'student';

    if (role == 'student') {
      if (me['school_class'] != null) rawClasses.add(_extractClass(me['school_class']));
    } 
    // CORRECTION PARENT : Associer l'enfant à la classe
    else if (role == 'parent') {
      for (var s in (me['students'] as List? ?? [])) {
        if (s == null) continue;
        String childName = '';
        if (s is Map) {
          childName = s['first_name'] ?? s['name'] ?? 'Enfant';
        }
        
        try {
          if (s is Map && s['school_class'] != null) {
            var c = _extractClass(s['school_class']);
            c['child_name'] = childName; 
            rawClasses.add(c);
          } else if (s is Map && s['school_class_id'] != null) {
            rawClasses.add({
              'id': s['school_class_id'].toString(), 
              'name': s['school_class_name']?.toString() ?? 'Classe', 
              'level': '',
              'child_name': childName
            });
          }
        } catch (_) {}
      }
      
      // Logique de pré-sélection basée sur widget.studentId si fourni
      if (widget.studentId.isNotEmpty) {
        for (var s in (me['students'] as List? ?? [])) {
             try {
               final sid = s is Map ? (s['id']?.toString() ?? s['student_id']?.toString() ?? '') : s.toString();
               if (sid == widget.studentId) {
                  // On récupère les infos pour initialiser la vue
                  if (s is Map) selectedChildName = s['first_name'] ?? s['name'];
                  
                  if (s is Map && s['school_class'] != null) {
                    final c = _extractClass(s['school_class']);
                    selectedClassId = c['id'];
                    selectedClassName = c['name'];
                  } else if (s is Map && s['school_class_id'] != null) {
                    selectedClassId = s['school_class_id'].toString();
                    selectedClassName = s['school_class_name']?.toString();
                  }
                  break;
               }
             } catch (_) {}
        }
      }
    } 
    else if (role == 'teacher') {
      for (var c in (me['classes'] as List? ?? [])) rawClasses.add(_extractClass(c));
    }

    // Déduplication intelligente
    // On veut garder les doublons de classe SI c'est pour des enfants différents
    availableClasses = [];
    final seen = <String>{};
    
    for (var c in rawClasses) {
      final id = (c['id'] ?? '').toString();
      final childName = c['child_name']?.toString() ?? '';
      
      // Clé unique : ID_Classe + Nom_Enfant (pour gérer les jumeaux ou frères dans même classe)
      final uniqueKey = "$id|$childName"; 
      
      if (id.isNotEmpty && !seen.contains(uniqueKey)) {
        seen.add(uniqueKey);
        availableClasses.add({
          'id': id,
          'name': c['name'] ?? 'Classe',
          'level': c['level'] ?? '',
          'child_name': childName // On garde l'info
        });
      }
    }

    // Fallback selection par défaut
    if ((selectedClassId == null || selectedClassId!.isEmpty) && availableClasses.isNotEmpty) {
      selectedClassId = availableClasses.first['id']?.toString();
      selectedClassName = availableClasses.first['name']?.toString();
      selectedChildName = availableClasses.first['child_name']?.toString();
    }
  }

  Future<void> _fetchTimetableEntries() async {
    setState(() {
      isLoading = true;
      error = null;
    });

    // Construction requête filtrée
    final q = <String, String>{};
    if (selectedClassId != null && selectedClassId!.isNotEmpty) {
      q['school_class'] = selectedClassId!; // Standard Django filter
      q['class_id'] = selectedClassId!;     // Fallback
    }
    // On n'ajoute student_id que si on n'a pas sélectionné de classe spécifique manuellement
    // ou si l'API en a besoin pour les permissions.
    if (widget.studentId.isNotEmpty) {
      q['student_id'] = widget.studentId;
    }

    Future<http.Response> callEndpoint(String path) async {
      final base = apiBase.replaceAll(RegExp(r'/$'), '');
      Uri uri = Uri.parse('$base$path');
      if (q.isNotEmpty) uri = uri.replace(queryParameters: q);
      return http.get(uri, headers: await _authHeaders());
    }

    try {
      http.Response resp = await callEndpoint('/academics/timetable/');

      if (resp.statusCode == 404) {
        resp = await callEndpoint('/academics/class-schedule/');
      }

      if (resp.statusCode == 200) {
        final body = resp.body;
        List<dynamic> list = [];
        try {
          final decoded = jsonDecode(body);
          if (decoded is List) list = decoded;
          else if (decoded is Map && decoded.containsKey('results')) list = decoded['results'] as List<dynamic>;
          else if (decoded is Map) list = [decoded];
        } catch (_) {
          list = [];
        }

        final Map<int, List<Map<String, dynamic>>> grouped = {};

        for (var raw in list) {
          try {
            final slot = _normalizeSlot(raw);
            // double vérification : si l'API renvoie du "vrac", on filtre côté client par classe ID
            if (selectedClassId != null && selectedClassId!.isNotEmpty) {
              // slot['school_class'] est maintenant normalisé en string id (voir _normalizeSlot)
              final slotClassId = (slot['school_class'] ?? '').toString();
              if (slotClassId.isNotEmpty) {
                if (slotClassId != selectedClassId) {
                  // Skip si ça ne correspond pas à la classe choisie
                  continue;
                }
              } else {
                // si slot n'a pas d'id de classe normalisé, on peut essayer d'extraire depuis raw (fallback)
                final rawSc = raw is Map ? (raw['school_class'] ?? raw['class'] ?? raw['school_class_id'] ?? raw['class_id']) : null;
                final rawScStr = rawSc?.toString() ?? '';
                final digits = RegExp(r'\d+').stringMatch(rawScStr) ?? '';
                if (digits.isNotEmpty && digits != selectedClassId) {
                  continue;
                }
                // sinon, si on ne peut pas déterminer la classe côté client, on laisse passer
              }
            }

            final wd = (slot['weekday'] is int) ? slot['weekday'] as int : _parseWeekday(slot['weekday']);
            grouped.putIfAbsent(wd, () => []).add(slot);
          } catch (_) {}
        }

        // Tri par heure
        grouped.forEach((k, v) {
          v.sort((a, b) {
            final ta = _timeComparable(a['starts_at']);
            final tb = _timeComparable(b['starts_at']);
            return ta.compareTo(tb);
          });
        });

        setState(() {
          slotsByWeekday = grouped;
          isLoading = false;
        });
      } else if (resp.statusCode == 401) {
        setState(() {
          error = "Session expirée. Veuillez vous reconnecter.";
          isLoading = false;
        });
      } else {
        setState(() {
          error = "Erreur (${resp.statusCode})";
          isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        error = "Erreur réseau";
        isLoading = false;
      });
    }
  }

  // -----------------------------
  // UI
  // -----------------------------
  @override
  Widget build(BuildContext context) {
    final weekDays = [1, 2, 3, 4, 5, 6, 7];
    final labels = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              // Jours de la semaine
              Container(
                height: 85,
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: weekDays.length,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemBuilder: (ctx, index) {
                    final dayNum = weekDays[index];
                    final isSelected = _selectedWeekday == dayNum;
                    return _buildDayCapsule(labels[index], dayNum, isSelected);
                  },
                ),
              ),
              Expanded(
                child: isLoading
                    ? _buildLoading()
                    : (error != null ? _buildError() : _buildTimelineForDay(_selectedWeekday)),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: availableClasses.length > 1
          ? FloatingActionButton.extended(
              onPressed: _showClassSelector,
              label: const Text("Changer d'enfant"),
              icon: const Icon(Icons.people_alt_rounded),
              backgroundColor: Colors.indigo,
            )
          : null,
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Emploi du temps", style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black87)),
                Row(
                  children: [
                    if (selectedClassName != null)
                       Flexible(
                         child: Text(selectedClassName!, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 14, color: Colors.indigo, fontWeight: FontWeight.w600))
                       ),
                    if (selectedChildName != null && selectedChildName!.isNotEmpty)
                       Flexible(
                         child: Text(" • $selectedChildName", overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 14, color: Colors.grey[600], fontWeight: FontWeight.normal))
                       ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10)]),
            child: IconButton(
              icon: const Icon(Icons.refresh_rounded, color: Colors.black87),
              onPressed: () async {
                await _fetchTimetableEntries();
                if (_scrollController.hasClients) _scrollController.jumpTo(0);
              },
            ),
          )
        ],
      ),
    );
  }

  Widget _buildDayCapsule(String label, int dayNum, bool isSelected) {
    final hasClass = slotsByWeekday.containsKey(dayNum) && (slotsByWeekday[dayNum]?.isNotEmpty ?? false);
    return GestureDetector(
      onTap: () => setState(() {
        _selectedWeekday = dayNum;
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(right: 12),
        width: 60,
        decoration: BoxDecoration(
          color: isSelected ? Colors.indigo : Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: isSelected ? [BoxShadow(color: Colors.indigo.withOpacity(0.4), blurRadius: 8, offset: const Offset(0, 4))] : [BoxShadow(color: Colors.grey.withOpacity(0.1), blurRadius: 4, offset: const Offset(0, 2))],
          border: isSelected ? null : Border.all(color: Colors.transparent),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500, color: isSelected ? Colors.white70 : Colors.grey)),
            const SizedBox(height: 4),
            Text(hasClass ? "•" : "", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: isSelected ? Colors.white : Colors.indigo)),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineForDay(int day) {
    final slots = slotsByWeekday[day] ?? [];
    if (slots.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(FontAwesomeIcons.mugHot, size: 48, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text("Aucun cours ce jour-ci", style: GoogleFonts.poppins(color: Colors.grey, fontSize: 16)),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      itemCount: slots.length,
      itemBuilder: (ctx, index) {
        final slot = slots[index];
        final nextSlot = index < slots.length - 1 ? slots[index + 1] : null;
        return _buildTimelineItem(slot, nextSlot, index == slots.length - 1);
      },
    );
  }

  Color _getSubjectColor(String subjectName) {
    final colors = [
      const Color(0xFF5D9CEC), const Color(0xFF4FC1E9), const Color(0xFF48CFAD),
      const Color(0xFFA0D468), const Color(0xFFFFCE54), const Color(0xFFFC6E51),
      const Color(0xFFED5565), const Color(0xFFAC92EC), const Color(0xFFEC87C0),
    ];
    int index = subjectName.codeUnits.fold(0, (p, c) => p + c);
    return colors[index % colors.length];
  }

  Widget _buildTimelineItem(Map<String, dynamic> slot, dynamic nextSlot, bool isLast) {
    final start = slot['starts_at']?.toString() ?? '00:00';
    final end = slot['ends_at']?.toString() ?? '00:00';

    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;
    final startMinutes = _timeComparable(start);
    final endMinutes = _timeComparable(end);

    final isToday = DateTime.now().weekday == _selectedWeekday;
    final isPast = isToday && nowMinutes > endMinutes;
    final isCurrent = isToday && nowMinutes >= startMinutes && nowMinutes <= endMinutes;

    final subjectName = slot['subject_name']?.toString() ?? 'Matière';
    final room = slot['room']?.toString() ?? '';
    final teacher = slot['teacher_name']?.toString() ?? '';

    final accentColor = _getSubjectColor(subjectName);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(start, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
                Text(end, style: GoogleFonts.poppins(fontWeight: FontWeight.w500, fontSize: 11, color: Colors.grey)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            children: [
              Container(
                width: 14, height: 14,
                decoration: BoxDecoration(
                  color: isCurrent ? accentColor : Colors.white,
                  border: Border.all(color: isCurrent ? accentColor.withOpacity(0.3) : Colors.grey.shade300, width: 3),
                  shape: BoxShape.circle,
                  boxShadow: isCurrent ? [BoxShadow(color: accentColor.withOpacity(0.4), blurRadius: 8)] : [],
                ),
              ),
              Expanded(child: Container(width: 2, color: Colors.grey.shade200)),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24.0),
              child: Opacity(
                opacity: isPast ? 0.6 : 1.0,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(color: isCurrent ? accentColor.withOpacity(0.15) : Colors.black.withOpacity(0.04), blurRadius: 15, offset: const Offset(0, 5))
                    ],
                    border: isCurrent ? Border.all(color: accentColor.withOpacity(0.5), width: 1.5) : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      children: [
                        Positioned(left: 0, top: 0, bottom: 0, width: 4, child: Container(color: accentColor)),
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            if (isCurrent)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(color: accentColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                                child: Text("EN COURS", style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.bold, color: accentColor)),
                              ),
                            Row(children: [Expanded(child: Text(subjectName, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)))]),
                            const SizedBox(height: 8),
                            Row(children: [
                              if (room.isNotEmpty) ...[
                                Icon(Icons.location_on_rounded, size: 14, color: Colors.grey.shade400),
                                const SizedBox(width: 4),
                                Text(room, style: GoogleFonts.poppins(fontSize: 13, color: Colors.black54)),
                                const SizedBox(width: 16),
                              ],
                              if (teacher.isNotEmpty) ...[
                                Icon(Icons.person, size: 14, color: Colors.grey.shade400),
                                const SizedBox(width: 4),
                                Expanded(child: Text(teacher, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 13, color: Colors.black54))),
                              ]
                            ])
                          ]),
                        )
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showClassSelector() {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text("Choisir un emploi du temps", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),
                ...availableClasses.map((c) {
                  final bool isSelected = c['id'] == selectedClassId && c['child_name'] == selectedChildName;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: isSelected ? Colors.indigo : Colors.grey.shade100,
                      child: Icon(Icons.school_rounded, color: isSelected ? Colors.white : Colors.grey),
                    ),
                    title: Text(c['name'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                    subtitle: c['child_name'] != null && c['child_name'].toString().isNotEmpty
                        ? Text("Pour : ${c['child_name']}", style: GoogleFonts.poppins(fontSize: 12, color: Colors.indigo))
                        : null,
                    trailing: isSelected ? const Icon(Icons.check_circle, color: Colors.indigo) : null,
                    onTap: () {
                      setState(() {
                        selectedClassId = c['id']?.toString();
                        selectedClassName = c['name']?.toString();
                        selectedChildName = c['child_name']?.toString();
                      });
                      Navigator.pop(context);
                      _fetchTimetableEntries();
                    },
                  );
                })
              ]),
            ));
  }

  Widget _buildLoading() => const Center(child: CircularProgressIndicator(color: Colors.indigo));

  Widget _buildError() => Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.error_outline, size: 40, color: Colors.redAccent),
          const SizedBox(height: 10),
          Text(error ?? "Erreur inconnue", style: GoogleFonts.poppins()),
          TextButton(onPressed: _initAndFetch, child: const Text("Réessayer"))
        ]),
      );

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }
}