import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';

// ═══════════════════════════════════════════════════════════════
//  ENUMS
// ═══════════════════════════════════════════════════════════════

enum DraftStatus { idle, saving, saved, error }
enum ViewMode    { drafts, submitted }

// Colonnes disponibles — ordre fixe
const _colKeys   = ['i1', 'i2', 'i3', 'd1', 'd2'];
const _colLabels = ['Int. 1', 'Int. 2', 'Int. 3', 'Dev. 1', 'Dev. 2'];

// ═══════════════════════════════════════════════════════════════
//  MODÈLES
// ═══════════════════════════════════════════════════════════════

class DraftRow {
  final String studentId;
  final String fullName;

  int?        draftId;
  DraftStatus status;
  String?     errorMsg;
  bool        selectedForSubmit;

  final TextEditingController i1, i2, i3, d1, d2;

  DraftRow({
    required this.studentId,
    required this.fullName,
    this.draftId,
    Map<String, String?> values = const {},
  })  : status            = draftId != null ? DraftStatus.saved : DraftStatus.idle,
        errorMsg          = null,
        selectedForSubmit = draftId != null,
        i1 = TextEditingController(text: _clean(values['i1'])),
        i2 = TextEditingController(text: _clean(values['i2'])),
        i3 = TextEditingController(text: _clean(values['i3'])),
        d1 = TextEditingController(text: _clean(values['d1'])),
        d2 = TextEditingController(text: _clean(values['d2']));

  static String _clean(String? v) {
    if (v == null || v == 'null') return '';
    final d = double.tryParse(v);
    if (d == null) return '';
    return d == d.truncateToDouble() ? d.toInt().toString() : d.toString();
  }

  void dispose() {
    i1.dispose(); i2.dispose(); i3.dispose(); d1.dispose(); d2.dispose();
  }

  TextEditingController ctrlFor(String key) {
    switch (key) {
      case 'i1': return i1;
      case 'i2': return i2;
      case 'i3': return i3;
      case 'd1': return d1;
      case 'd2': return d2;
      default:   return i1;
    }
  }

  bool get hasAnyValue =>
      [i1, i2, i3, d1, d2].any((c) => c.text.trim().isNotEmpty);

  String get localAverage {
    final vals = <double>[];
    for (final c in [i1, i2, i3, d1, d2]) {
      final v = double.tryParse(c.text.replaceAll(',', '.'));
      if (v != null) vals.add(v);
    }
    if (vals.isEmpty) return '—';
    return (vals.reduce((a, b) => a + b) / vals.length).toStringAsFixed(2);
  }
}

class SubmittedRow {
  final String studentId;
  final String fullName;
  final int    gradeId;
  final String i1, i2, i3, d1, d2;
  final String avgInterro, avgSubject;

  const SubmittedRow({
    required this.studentId,
    required this.fullName,
    required this.gradeId,
    required this.i1, required this.i2, required this.i3,
    required this.d1, required this.d2,
    required this.avgInterro,
    required this.avgSubject,
  });

  String valFor(String key) {
    switch (key) {
      case 'i1': return i1;
      case 'i2': return i2;
      case 'i3': return i3;
      case 'd1': return d1;
      case 'd2': return d2;
      default:   return '—';
    }
  }

  static String _fmt(dynamic v) {
    if (v == null) return '—';
    final d = double.tryParse(v.toString());
    if (d == null) return '—';
    return d == d.truncateToDouble() ? d.toInt().toString() : d.toStringAsFixed(2);
  }

  factory SubmittedRow.fromJson(Map<String, dynamic> g, String fullName) =>
      SubmittedRow(
        studentId:  g['student_id']?.toString() ?? '',
        fullName:   fullName,
        gradeId:    g['id'] is int
            ? g['id'] as int
            : int.tryParse(g['id']?.toString() ?? '') ?? 0,
        i1: _fmt(g['interrogation1']), i2: _fmt(g['interrogation2']),
        i3: _fmt(g['interrogation3']), d1: _fmt(g['devoir1']),
        d2: _fmt(g['devoir2']),
        avgInterro: _fmt(g['average_interro']),
        avgSubject: _fmt(g['average_subject']),
      );
}

// ═══════════════════════════════════════════════════════════════
//  PAGE
// ═══════════════════════════════════════════════════════════════

class TeacherGradesPage extends StatefulWidget {
  final String  classId;
  final String  className;
  final String? subjectId;
  final String? subjectName;

  const TeacherGradesPage({
    Key? key,
    required this.classId,
    required this.className,
    this.subjectId,
    this.subjectName,
  }) : super(key: key);

  @override
  State<TeacherGradesPage> createState() => _TeacherGradesPageState();
}

class _TeacherGradesPageState extends State<TeacherGradesPage>
    with SingleTickerProviderStateMixin {

  // ── state ─────────────────────────────────────────────────────
  String   _term      = 'T1';
  ViewMode _mode      = ViewMode.drafts;
  bool     _isLoading = true;
  String?  _globalError;
  int      _colIndex  = 0; // colonne active : 0..4

  List<DraftRow>             _draftRows     = <DraftRow>[];
  List<SubmittedRow>         _submittedRows = <SubmittedRow>[];
  List<Map<String, dynamic>> _students      = <Map<String, dynamic>>[];

  String? _token;
  String? _resolvedSubjectId;
  String? _resolvedSubjectName;
  bool    _isSubmitting = false;

  final Map<String, Timer?> _timers = {};
  late final PageController _pageCtrl;

  // ── design ────────────────────────────────────────────────────
  static const _indigo   = Color(0xFF4F46E5);
  static const _emerald  = Color(0xFF059669);
  static const _amber    = Color(0xFFD97706);
  static const _rose     = Color(0xFFE11D48);
  static const _bg       = Color(0xFFF1F5F9);
  static const _textDark = Color(0xFF1E293B);
  static const _textGrey = Color(0xFF64748B);
  static const _slate    = Color(0xFF94A3B8);

  Color get _colColor => _colIndex < 3 ? _indigo : _amber;

  // ── lifecycle ─────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _resolvedSubjectId   = widget.subjectId;
    _resolvedSubjectName = widget.subjectName;
    _load();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _timers.values.forEach((t) => t?.cancel());
    for (final r in _draftRows) r.dispose();
    super.dispose();
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $_token',
  };

  // ═══════════════════════════════════════════════════════════════
  //  CHARGEMENT
  // ═══════════════════════════════════════════════════════════════

  Future<void> _load() async {
    setState(() { _isLoading = true; _globalError = null; });
    try {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString('access');
      if (_resolvedSubjectId == null) await _fetchSubjectFromProfile();
      await Future.wait([_fetchStudents(), _fetchDrafts(), _fetchSubmitted()]);
      _buildRows();
    } catch (e) {
      if (mounted) setState(() => _globalError = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchSubjectFromProfile() async {
    final resp = await http.get(
        Uri.parse('${ApiConfig.apiUrl}/core/me/'), headers: _headers);
    if (resp.statusCode != 200) return;
    final data    = jsonDecode(utf8.decode(resp.bodyBytes));
    final subject = data['subject'] ?? data['teacher']?['subject'];
    if (subject is Map) {
      _resolvedSubjectId   = subject['id']?.toString();
      _resolvedSubjectName = subject['name']?.toString();
    } else if (subject != null) {
      _resolvedSubjectId = subject.toString();
    }
  }

  Future<void> _fetchStudents() async {
    final uri  = Uri.parse(
        '${ApiConfig.apiUrl}/core/admin/students/by-class/${widget.classId}/');
    debugPrint('[GRADES] Students → $uri');
    final resp = await http.get(uri, headers: _headers);
    if (resp.statusCode != 200) {
      throw Exception('Élèves introuvables (${resp.statusCode})');
    }
    _students = _safeList(jsonDecode(utf8.decode(resp.bodyBytes)));
  }

  List<Map<String, dynamic>> _rawDrafts    = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _rawSubmitted = <Map<String, dynamic>>[];

  Future<void> _fetchDrafts() async {
    final params = <String, String>{'term': _term};
    if (_resolvedSubjectId != null) params['subject'] = _resolvedSubjectId!;
    final uri = Uri.parse('${ApiConfig.apiUrl}/academics/draft-grades/')
        .replace(queryParameters: params);
    debugPrint('[GRADES] Drafts → $uri');
    final resp = await http.get(uri, headers: _headers);
    _rawDrafts = resp.statusCode == 200
        ? _safeList(jsonDecode(utf8.decode(resp.bodyBytes)))
        : <Map<String, dynamic>>[];
  }

  Future<void> _fetchSubmitted() async {
    final params = <String, String>{
      'term': _term,
      'school_class': widget.classId,
    };
    if (_resolvedSubjectId != null) params['subject'] = _resolvedSubjectId!;
    final uri = Uri.parse('${ApiConfig.apiUrl}/academics/grades/')
        .replace(queryParameters: params);
    debugPrint('[GRADES] Submitted → $uri');
    try {
      final resp = await http.get(uri, headers: _headers)
          .timeout(const Duration(seconds: 20));
      debugPrint('[GRADES] Submitted status: ${resp.statusCode}');
      _rawSubmitted = resp.statusCode == 200
          ? _safeList(jsonDecode(utf8.decode(resp.bodyBytes)))
          : <Map<String, dynamic>>[];
    } on TimeoutException {
      debugPrint('[GRADES] Submitted timeout');
      _rawSubmitted = <Map<String, dynamic>>[];
    } catch (e) {
      debugPrint('[GRADES] Submitted error: $e');
      _rawSubmitted = <Map<String, dynamic>>[];
    }
  }

  void _buildRows() {
    // ── DraftRows
    for (final r in _draftRows) r.dispose();
    _draftRows = _students.map((s) {
      final sid   = s['id']?.toString() ?? '';
      final draft = _findIn(_rawDrafts, (d) =>
          d['student_id']?.toString() == sid ||
          d['student']?.toString()    == sid);
      return DraftRow(
        studentId: sid,
        fullName:  _formatName(s),
        draftId: draft == null
            ? null
            : (draft['id'] is int
                ? draft['id'] as int
                : int.tryParse(draft['id']?.toString() ?? '')),
        values: draft == null
            ? <String, String?>{}
            : {
                'i1': draft['interrogation1']?.toString(),
                'i2': draft['interrogation2']?.toString(),
                'i3': draft['interrogation3']?.toString(),
                'd1': draft['devoir1']?.toString(),
                'd2': draft['devoir2']?.toString(),
              },
      );
    }).toList()
      ..sort((a, b) => a.fullName.compareTo(b.fullName));

    // ── SubmittedRows
    final nameMap = <String, String>{
      for (final s in _students)
        s['id']?.toString() ?? '': _formatName(s),
    };
    _submittedRows = _rawSubmitted.map((g) {
      final sid  = g['student_id']?.toString() ?? g['student']?.toString() ?? '';
      final name = nameMap[sid] ??
          '${g['student_firstname'] ?? ''} ${g['student_lastname'] ?? ''}'.trim();
      return SubmittedRow.fromJson(g, name.isEmpty ? 'Élève' : name);
    }).toList()
      ..sort((a, b) => a.fullName.compareTo(b.fullName));
  }

  // ═══════════════════════════════════════════════════════════════
  //  HELPERS
  // ═══════════════════════════════════════════════════════════════

  Map<String, dynamic>? _findIn(
      List<Map<String, dynamic>> list,
      bool Function(Map<String, dynamic>) test) {
    for (final item in list) {
      if (test(item)) return item;
    }
    return null;
  }

  List<Map<String, dynamic>> _safeList(dynamic data) {
    List<dynamic> raw;
    if (data is List) {
      raw = data;
    } else if (data is Map && data['results'] is List) {
      raw = data['results'] as List<dynamic>;
    } else {
      return <Map<String, dynamic>>[];
    }
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  String _formatName(Map<String, dynamic> s) {
    final user = s['user'];
    if (user is Map) {
      final fn = (user['first_name'] ?? '').toString().trim();
      final ln = (user['last_name']  ?? '').toString().trim();
      if (fn.isNotEmpty || ln.isNotEmpty) return '$fn $ln'.trim();
      return (user['username'] ?? 'Élève').toString();
    }
    final fn = (s['first_name']       ?? s['student_firstname'] ?? '').toString().trim();
    final ln = (s['last_name']        ?? s['student_lastname']  ?? '').toString().trim();
    if (fn.isNotEmpty || ln.isNotEmpty) return '$fn $ln'.trim();
    return (s['username'] ?? 'Élève').toString();
  }

  // ═══════════════════════════════════════════════════════════════
  //  NAVIGATION COLONNES
  // ═══════════════════════════════════════════════════════════════

  void _goToCol(int idx) {
    if (idx < 0 || idx >= 5) return;
    setState(() => _colIndex = idx);
    _pageCtrl.animateToPage(
      idx,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  AUTO-SAVE
  // ═══════════════════════════════════════════════════════════════

  void _onFieldChanged(DraftRow row) {
    setState(() {});
    _timers[row.studentId]?.cancel();
    _timers[row.studentId] =
        Timer(const Duration(milliseconds: 800), () => _saveDraft(row));
  }

  Future<void> _saveDraft(DraftRow row) async {
    if (!mounted || !row.hasAnyValue) return;
    if (_resolvedSubjectId == null) return;
    setState(() => row.status = DraftStatus.saving);

    final payload = <String, dynamic>{
      'term'          : _term,
      'student'       : row.studentId,
      'subject'       : _resolvedSubjectId,
      'interrogation1': double.tryParse(row.i1.text.replaceAll(',', '.')),
      'interrogation2': double.tryParse(row.i2.text.replaceAll(',', '.')),
      'interrogation3': double.tryParse(row.i3.text.replaceAll(',', '.')),
      'devoir1'       : double.tryParse(row.d1.text.replaceAll(',', '.')),
      'devoir2'       : double.tryParse(row.d2.text.replaceAll(',', '.')),
    };

    try {
      final isUpdate = row.draftId != null;
      final url = isUpdate
          ? Uri.parse(
              '${ApiConfig.apiUrl}/academics/draft-grades/${row.draftId}/')
          : Uri.parse('${ApiConfig.apiUrl}/academics/draft-grades/');
      final resp = isUpdate
          ? await http.patch(url, headers: _headers, body: jsonEncode(payload))
          : await http.post(url,  headers: _headers, body: jsonEncode(payload));

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final body  = jsonDecode(resp.body) as Map<String, dynamic>;
        row.draftId = body['id'] is int
            ? body['id'] as int
            : int.tryParse(body['id']?.toString() ?? '');
        row.status            = DraftStatus.saved;
        row.errorMsg          = null;
        row.selectedForSubmit = true;
      } else {
        row.status   = DraftStatus.error;
        row.errorMsg = _parseError(resp.body);
      }
    } catch (_) {
      row.status   = DraftStatus.error;
      row.errorMsg = 'Erreur réseau';
    }
    if (mounted) setState(() {});
  }

  String _parseError(String body) {
    try {
      final d = jsonDecode(body);
      if (d is Map) return (d['detail'] ?? d.values.first).toString();
    } catch (_) {}
    return 'Erreur de sauvegarde';
  }

  // ═══════════════════════════════════════════════════════════════
  //  SOUMISSION
  // ═══════════════════════════════════════════════════════════════

  List<DraftRow> get _selectedRows =>
      _draftRows.where((r) => r.draftId != null && r.selectedForSubmit).toList();

  void _onSubmitTap() {
    if (_selectedRows.isEmpty) {
      _snack('Sélectionnez au moins un élève.', isError: true);
      return;
    }
    _showSubmitDialog();
  }

  Future<void> _doSubmit() async {
    setState(() => _isSubmitting = true);
    Navigator.pop(context);
    try {
      final toDelete =
          _draftRows.where((r) => r.draftId != null && !r.selectedForSubmit);
      for (final r in toDelete) {
        await http.delete(
            Uri.parse(
                '${ApiConfig.apiUrl}/academics/draft-grades/${r.draftId}/'),
            headers: _headers);
      }
      final resp = await http.post(
        Uri.parse('${ApiConfig.apiUrl}/academics/draft-grades/submit/'),
        headers: _headers,
        body: jsonEncode({'term': _term, 'school_class': widget.classId}),
      );
      if (resp.statusCode == 201) {
        final count =
            ((jsonDecode(resp.body) as Map)['created'] as List?)?.length ?? 0;
        _snack('✓ $count note(s) soumises !', isError: false);
      } else {
        final body       = jsonDecode(resp.body) as Map<String, dynamic>;
        final detail     = body['detail']?.toString() ?? 'Soumission échouée';
        final collisions = body['collisions'] as List? ?? <dynamic>[];
        _showErrorDialog(detail, collisions);
      }
    } catch (_) {
      _snack('Erreur réseau lors de la soumission', isError: true);
    } finally {
      await Future.wait([_fetchDrafts(), _fetchSubmitted()]);
      _buildRows();
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  //  DIALOGS / SNACKS
  // ═══════════════════════════════════════════════════════════════

  void _snack(String msg, {required bool isError}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.poppins(color: Colors.white)),
      backgroundColor: isError ? _rose : _emerald,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
    ));
  }

  void _showSubmitDialog() {
    final selected   = _selectedRows.length;
    final unselected =
        _draftRows.where((r) => r.draftId != null && !r.selectedForSubmit).length;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Confirmer la soumission',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.bold, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _dRow(Icons.check_circle_rounded, _emerald,
                '$selected élève(s) soumis définitivement'),
            if (unselected > 0) ...[
              const SizedBox(height: 8),
              _dRow(Icons.delete_outline_rounded, _rose,
                  '$unselected draft(s) non sélectionné(s) supprimés'),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _rose.withOpacity(0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _rose.withOpacity(0.2)),
              ),
              child: Row(children: [
                Icon(Icons.lock_outline, color: _rose, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Action irréversible.',
                    style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: _rose,
                        fontWeight: FontWeight.w500),
                  ),
                ),
              ]),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                Text('Annuler', style: GoogleFonts.poppins(color: _textGrey)),
          ),
          ElevatedButton(
            onPressed: _doSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _indigo,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: Text('Soumettre',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String detail, List<dynamic> collisions) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Soumission échouée',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.bold, color: _rose)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(detail, style: GoogleFonts.poppins(fontSize: 14)),
            if (collisions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Conflits :',
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600, fontSize: 13)),
              ...collisions.map((c) => Text(
                    '• ${c['student_name'] ?? c['student_id']}',
                    style: GoogleFonts.poppins(fontSize: 13, color: _textGrey),
                  )),
            ],
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: _indigo,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: Text('OK',
                style: GoogleFonts.poppins(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _dRow(IconData icon, Color color, String text) => Row(children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: GoogleFonts.poppins(fontSize: 13))),
      ]);

  // ═══════════════════════════════════════════════════════════════
  //  BUILD PRINCIPAL
  // ═══════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    final draftCount     = _draftRows.where((r) => r.draftId != null).length;
    final submittedCount = _submittedRows.length;

    return Scaffold(
      backgroundColor: _bg,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          _buildBand(draftCount, submittedCount),
          _buildTermSelector(),
          _buildModeSelector(draftCount, submittedCount),
          // Tabs colonnes — visibles dans les deux modes
          if (!_isLoading && _globalError == null) _buildColTabs(),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar:
          (_mode == ViewMode.drafts && !_isLoading) ? _buildBottomBar() : null,
    );
  }

  // ── AppBar ────────────────────────────────────────────────────
  PreferredSizeWidget _buildAppBar() => AppBar(
        elevation: 0,
        backgroundColor: _indigo,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Notes',
                style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: Colors.white)),
            Text(widget.className,
                style:
                    GoogleFonts.poppins(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: _isLoading ? null : _load,
          ),
        ],
      );

  // ── Bande stats ───────────────────────────────────────────────
  Widget _buildBand(int draftCount, int submittedCount) => Container(
        color: _indigo,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Row(
          children: [
            _statChip(Icons.people_rounded, '${_students.length}', 'élèves'),
            const SizedBox(width: 12),
            _statChip(
                Icons.edit_note_rounded, '$draftCount', 'brouillons'),
            const SizedBox(width: 12),
            _statChip(Icons.lock_rounded, '$submittedCount', 'soumis'),
            const Spacer(),
            if (_resolvedSubjectName != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(_resolvedSubjectName!,
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      );

  Widget _statChip(IconData icon, String val, String label) => Row(
        children: [
          Icon(icon, color: Colors.white60, size: 14),
          const SizedBox(width: 4),
          RichText(
            text: TextSpan(children: [
              TextSpan(
                  text: val,
                  style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13)),
              TextSpan(
                  text: ' $label',
                  style: GoogleFonts.poppins(
                      color: Colors.white60, fontSize: 11)),
            ]),
          ),
        ],
      );

  // ── Trimestre ─────────────────────────────────────────────────
  Widget _buildTermSelector() => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
            Text('Trimestre :',
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: _textGrey,
                    fontWeight: FontWeight.w500)),
            const SizedBox(width: 12),
            ...['T1', 'T2', 'T3'].map((t) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      if (_term != t) {
                        setState(() => _term = t);
                        _load();
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 7),
                      decoration: BoxDecoration(
                        color: _term == t ? _indigo : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(t,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _term == t ? Colors.white : _textGrey,
                          )),
                    ),
                  ),
                )),
          ],
        ),
      );

  // ── Segmented Brouillons / Soumises ──────────────────────────
  Widget _buildModeSelector(int draftCount, int submittedCount) => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              _modeChip(
                label: '✏️  Brouillons',
                count: draftCount,
                active: _mode == ViewMode.drafts,
                activeColor: _indigo,
                onTap: () => setState(() => _mode = ViewMode.drafts),
              ),
              _modeChip(
                label: '🔒  Soumises',
                count: submittedCount,
                active: _mode == ViewMode.submitted,
                activeColor: _emerald,
                onTap: () => setState(() => _mode = ViewMode.submitted),
              ),
            ],
          ),
        ),
      );

  Widget _modeChip({
    required String label,
    required int count,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: active ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: active
                  ? [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 6,
                          offset: const Offset(0, 2))
                    ]
                  : <BoxShadow>[],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label,
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: active ? activeColor : _textGrey)),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: active
                        ? activeColor.withOpacity(0.12)
                        : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('$count',
                      style: GoogleFonts.poppins(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: active ? activeColor : _textGrey)),
                ),
              ],
            ),
          ),
        ),
      );

  // ── Tabs colonnes ─────────────────────────────────────────────
  Widget _buildColTabs() => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Row(
          children: List.generate(5, (i) {
            final active = _colIndex == i;
            final color  = i < 3 ? _indigo : _amber;
            return Expanded(
              child: GestureDetector(
                onTap: () => _goToCol(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: active ? color : color.withOpacity(0.07),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_colLabels[i],
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : color,
                          )),
                      const SizedBox(height: 3),
                      // Indicateur de complétion
                      _colProgress(i, color, active),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      );

  /// Barre de progression : X / total élèves ont une valeur dans cette colonne
  Widget _colProgress(int colIdx, Color color, bool active) {
    if (_isLoading) return const SizedBox(height: 4);
    final key   = _colKeys[colIdx];
    final total = _mode == ViewMode.drafts
        ? _draftRows.length
        : _submittedRows.length;
    if (total == 0) return const SizedBox(height: 4);

    final filled = _mode == ViewMode.drafts
        ? _draftRows
            .where((r) => r.ctrlFor(key).text.trim().isNotEmpty)
            .length
        : _submittedRows.where((r) => r.valFor(key) != '—').length;

    return SizedBox(
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: filled / total,
          backgroundColor:
              active ? Colors.white.withOpacity(0.3) : color.withOpacity(0.15),
          valueColor: AlwaysStoppedAnimation<Color>(
              active ? Colors.white : color),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  BODY
  // ═══════════════════════════════════════════════════════════════

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: _indigo, strokeWidth: 2.5),
            const SizedBox(height: 14),
            Text('Chargement...',
                style: GoogleFonts.poppins(color: _textGrey, fontSize: 13)),
          ],
        ),
      );
    }

    if (_globalError != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.wifi_off_rounded,
                size: 48, color: Colors.grey.shade300),
            const SizedBox(height: 12),
            Text(_globalError!,
                style: GoogleFonts.poppins(color: _textGrey),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      );
    }

    return _mode == ViewMode.drafts
        ? _buildDraftPageView()
        : _buildSubmittedPageView();
  }

  // ═══════════════════════════════════════════════════════════════
  //  MODE BROUILLONS — PageView par colonne
  // ═══════════════════════════════════════════════════════════════

  Widget _buildDraftPageView() {
    if (_draftRows.isEmpty) {
      return Center(
        child: Text('Aucun élève dans cette classe',
            style: GoogleFonts.poppins(color: _textGrey)),
      );
    }

    return PageView.builder(
      controller: _pageCtrl,
      itemCount: 5,
      onPageChanged: (i) => setState(() => _colIndex = i),
      itemBuilder: (_, colIdx) => _buildDraftColumn(colIdx),
    );
  }

  Widget _buildDraftColumn(int colIdx) {
    final key   = _colKeys[colIdx];
    final color = colIdx < 3 ? _indigo : _amber;

    return RefreshIndicator(
      color: _indigo,
      onRefresh: () async {
        await Future.wait([_fetchDrafts(), _fetchSubmitted()]);
        _buildRows();
        setState(() {});
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 100),
        itemCount: _draftRows.length,
        itemBuilder: (_, i) => _buildDraftCell(_draftRows[i], i, key, color),
      ),
    );
  }

  Widget _buildDraftCell(
      DraftRow row, int index, String key, Color color) {
    final ctrl     = row.ctrlFor(key);
    final hasDraft = row.draftId != null;
    final hasValue = ctrl.text.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: hasDraft
            ? _indigo.withOpacity(0.025)
            : (index.isEven ? Colors.white : const Color(0xFFFAFAFF)),
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade100),
          left: BorderSide(
              width: 3, color: hasDraft ? _indigo : Colors.transparent),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          // Checkbox sélection soumission
          SizedBox(
            width: 28,
            child: hasDraft
                ? Checkbox(
                    value: row.selectedForSubmit,
                    activeColor: _indigo,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4)),
                    onChanged: (v) =>
                        setState(() => row.selectedForSubmit = v ?? false),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )
                : const SizedBox.shrink(),
          ),

          // Avatar
          CircleAvatar(
            radius: 15,
            backgroundColor: _indigo.withOpacity(0.1),
            child: Text(
              row.fullName.isNotEmpty ? row.fullName[0].toUpperCase() : '?',
              style: TextStyle(
                  color: _indigo,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),

          // Nom complet — toujours visible, jamais tronqué si possible
          Expanded(
            child: Text(
              row.fullName,
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: _textDark),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),

          // Champ de saisie — unique, grand, facile à taper
          SizedBox(
            width: 72,
            height: 44,
            child: Container(
              decoration: BoxDecoration(
                color: hasValue
                    ? color.withOpacity(0.07)
                    : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasValue ? color : Colors.grey.shade300,
                  width: hasValue ? 1.5 : 1,
                ),
              ),
              child: TextField(
                controller: ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.center,
                onChanged: (_) => _onFieldChanged(row),
                style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: hasValue ? color : _slate),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 10),
                  hintText: '—',
                  hintStyle: GoogleFonts.poppins(
                      color: Colors.grey.shade300, fontSize: 16),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Icône statut save + indicateur note saisie
          SizedBox(
            width: 28,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _draftStatusIcon(row),
                if (hasValue && row.status == DraftStatus.idle)
                  Icon(Icons.circle, size: 8, color: color.withOpacity(0.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _draftStatusIcon(DraftRow row) {
    switch (row.status) {
      case DraftStatus.saving:
        return SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
                strokeWidth: 1.5, color: _indigo));
      case DraftStatus.saved:
        return Icon(Icons.check_circle,
            color: _emerald.withOpacity(0.7), size: 18);
      case DraftStatus.error:
        return Tooltip(
            message: row.errorMsg ?? 'Erreur',
            child: Icon(Icons.error_outline, color: _rose, size: 18));
      case DraftStatus.idle:
      default:
        return const SizedBox.shrink();
    }
  }

  // ═══════════════════════════════════════════════════════════════
  //  MODE SOUMIS — PageView par colonne (lecture seule)
  // ═══════════════════════════════════════════════════════════════

  Widget _buildSubmittedPageView() {
    if (_submittedRows.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_open_rounded,
                size: 48, color: Colors.grey.shade300),
            const SizedBox(height: 12),
            Text('Aucune note soumise pour $_term',
                style: GoogleFonts.poppins(color: _textGrey, fontSize: 13)),
          ],
        ),
      );
    }

    return PageView.builder(
      controller: _pageCtrl,
      itemCount: 5,
      onPageChanged: (i) => setState(() => _colIndex = i),
      itemBuilder: (_, colIdx) => _buildSubmittedColumn(colIdx),
    );
  }

  Widget _buildSubmittedColumn(int colIdx) {
    final key   = _colKeys[colIdx];
    final color = colIdx < 3 ? _indigo : _amber;
    // Colonne spéciale index 4 → afficher aussi la moyenne
    final showAvg = colIdx == 4;

    return RefreshIndicator(
      color: _emerald,
      onRefresh: () async {
        await _fetchSubmitted();
        _buildRows();
        setState(() {});
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
        itemCount: _submittedRows.length,
        itemBuilder: (_, i) => _buildSubmittedCell(
            _submittedRows[i], i, key, color, showAvg),
      ),
    );
  }

  Widget _buildSubmittedCell(
      SubmittedRow row, int index, String key, Color color, bool showAvg) {
    final val = row.valFor(key);

    return Container(
      decoration: BoxDecoration(
        color: index.isEven ? _emerald.withOpacity(0.025) : Colors.white,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade100),
          left: const BorderSide(width: 3, color: _emerald),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          // Avatar
          CircleAvatar(
            radius: 15,
            backgroundColor: _emerald.withOpacity(0.12),
            child: Text(
              row.fullName.isNotEmpty ? row.fullName[0].toUpperCase() : '?',
              style: TextStyle(
                  color: _emerald,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),

          // Nom complet
          Expanded(
            child: Text(
              row.fullName,
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: _textDark),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),

          // Valeur — lecture seule
          Container(
            width: 72,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.grey.shade200),
            ),
            alignment: Alignment.center,
            child: Text(val,
                style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: val == '—' ? _slate : color)),
          ),

          // Moyenne (dernier onglet uniquement)
          if (showAvg) ...[
            const SizedBox(width: 8),
            Container(
              width: 60,
              height: 44,
              decoration: BoxDecoration(
                color: _emerald.withOpacity(0.07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _emerald.withOpacity(0.3)),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Moy.',
                      style: GoogleFonts.poppins(
                          fontSize: 9,
                          color: _emerald,
                          fontWeight: FontWeight.w600)),
                  Text(row.avgSubject,
                      style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: _emerald)),
                ],
              ),
            ),
          ] else
            const SizedBox(width: 36),

          // Cadenas
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(Icons.lock_rounded,
                size: 14, color: _emerald.withOpacity(0.4)),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  BOTTOM BAR
  // ═══════════════════════════════════════════════════════════════

  Widget _buildBottomBar() {
    final hasDraftRows =
        _draftRows.where((r) => r.draftId != null).toList();
    final selectedCnt = _selectedRows.length;
    final allSelected = hasDraftRows.isNotEmpty &&
        hasDraftRows.every((r) => r.selectedForSubmit);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 12,
              offset: const Offset(0, -3))
        ],
      ),
      child: Row(
        children: [
          if (hasDraftRows.isNotEmpty) ...[
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: allSelected,
                activeColor: _indigo,
                onChanged: (_) => setState(() {
                  for (final r in hasDraftRows) {
                    r.selectedForSubmit = !allSelected;
                  }
                }),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => setState(() {
                for (final r in hasDraftRows) {
                  r.selectedForSubmit = !allSelected;
                }
              }),
              child: Text('Tout',
                  style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: _textGrey,
                      fontWeight: FontWeight.w500)),
            ),
            const SizedBox(width: 12),
          ],
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$selectedCnt sélectionné(s)',
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: _textDark)),
              Text('sur ${hasDraftRows.length} brouillon(s)',
                  style:
                      GoogleFonts.poppins(fontSize: 11, color: _textGrey)),
            ],
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed:
                (_isSubmitting || selectedCnt == 0) ? null : _onSubmitTap,
            icon: _isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded, size: 16),
            label: Text(
              _isSubmitting ? 'En cours...' : 'Soumettre ($selectedCnt)',
              style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600, fontSize: 14),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  selectedCnt > 0 ? _indigo : Colors.grey.shade300,
              foregroundColor: Colors.white,
              elevation: selectedCnt > 0 ? 2 : 0,
              padding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ],
      ),
    );
  }
}