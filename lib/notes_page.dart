import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart'; // Assure-toi que ApiConfig.apiUrl est présent

class StudentGradeData {
  final dynamic id;
  final String fullName;
  int? draftId;
  final Map<String, TextEditingController> controllers;
  bool isSaving = false;
  String? error;

  StudentGradeData({
    required this.id,
    required this.fullName,
    this.draftId,
    required Map<String, String?> initialValues,
  }) : controllers = {
          'i1': TextEditingController(text: initialValues['i1'] ?? ''),
          'i2': TextEditingController(text: initialValues['i2'] ?? ''),
          'i3': TextEditingController(text: initialValues['i3'] ?? ''),
          'd1': TextEditingController(text: initialValues['d1'] ?? ''),
          'd2': TextEditingController(text: initialValues['d2'] ?? ''),
        };

  double get average {
    List<double> vals = [];
    for (var c in controllers.values) {
      final v = double.tryParse(c.text.replaceAll(',', '.'));
      if (v != null) vals.add(v);
    }
    return vals.isEmpty ? 0.0 : vals.reduce((a, b) => a + b) / vals.length;
  }

  void dispose() {
    for (var c in controllers.values) {
      c.dispose();
    }
  }
}

class NotesPage extends StatefulWidget {
  final int? schoolClassId;
  final int? subjectId;
  final dynamic studentId;
  final String term;

  const NotesPage({
    Key? key,
    this.schoolClassId,
    this.subjectId,
    this.studentId,
    this.term = 'T1',
  }) : super(key: key);

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  bool _isLoading = true;
  String? _globalError;
  List<StudentGradeData> _students = []; // Initialisé vide, jamais null
  String? _token;
  final Map<dynamic, Timer?> _debounceTimers = {};

  final Color _primaryColor = const Color(0xFF6366F1); // Indigo Premium
  final Color _accentColor = const Color(0xFF10B981); // Emerald Green

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  @override
  void dispose() {
    _debounceTimers.values.forEach((t) => t?.cancel());
    for (var s in _students) s.dispose();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString('access');
      await _fetchData();
    } catch (e) {
      setState(() => _globalError = "Erreur de chargement des données");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchData() async {
    // 1. Récupération Étudiants
    Uri sUri = widget.studentId != null
        ? Uri.parse('${ApiConfig.apiUrl}/academics/students/${widget.studentId}/')
        : Uri.parse('${ApiConfig.apiUrl}/academics/students/')
            .replace(queryParameters: {'school_class': widget.schoolClassId.toString()});

    final sResp = await http.get(sUri, headers: _headers);
    if (sResp.statusCode != 200) throw Exception();

    final sData = jsonDecode(sResp.body);
    List<dynamic> rawStudents = (widget.studentId != null) 
        ? [sData] 
        : _safeList(sData);

    // 2. Récupération Brouillons
    final dUri = Uri.parse('${ApiConfig.apiUrl}/academics/draft-grades/').replace(queryParameters: {
      'term': widget.term,
      if (widget.subjectId != null) 'subject': widget.subjectId.toString(),
      if (widget.studentId != null) 'student': widget.studentId.toString(),
    });
    final dResp = await http.get(dUri, headers: _headers);
    final rawDrafts = _safeList(jsonDecode(dResp.body));

    // 3. Mapping
    _students = rawStudents.map<StudentGradeData>((s) {
      final sid = s['id'];
      final d = rawDrafts.firstWhere((dr) => dr['student'] == sid || dr['student_id'] == sid, orElse: () => null);
      
      return StudentGradeData(
        id: sid,
        fullName: _formatName(s),
        draftId: d?['id'],
        initialValues: {
          'i1': d?['interrogation1']?.toString(),
          'i2': d?['interrogation2']?.toString(),
          'i3': d?['interrogation3']?.toString(),
          'd1': d?['devoir1']?.toString(),
          'd2': d?['devoir2']?.toString(),
        },
      );
    }).toList();
  }

  List<dynamic> _safeList(dynamic data) {
    if (data is List) return data;
    if (data is Map && data.containsKey('results')) return data['results'] as List;
    return [];
  }

  String _formatName(dynamic s) {
    if (s['user'] != null) {
      return "${s['user']['first_name'] ?? ''} ${s['user']['last_name'] ?? ''}".trim();
    }
    return "${s['first_name'] ?? ''} ${s['last_name'] ?? ''}".trim();
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $_token',
  };

  void _onFieldChanged(StudentGradeData student) {
    setState(() {}); // Update moyenne
    _debounceTimers[student.id]?.cancel();
    _debounceTimers[student.id] = Timer(const Duration(milliseconds: 900), () => _saveDraft(student));
  }

  Future<void> _saveDraft(StudentGradeData s) async {
    if (!mounted) return;
    setState(() => s.isSaving = true);
    try {
      final payload = {
        "term": widget.term,
        "student": s.id,
        if (widget.subjectId != null) "subject": widget.subjectId,
        "interrogation1": double.tryParse(s.controllers['i1']!.text.replaceAll(',', '.')),
        "interrogation2": double.tryParse(s.controllers['i2']!.text.replaceAll(',', '.')),
        "interrogation3": double.tryParse(s.controllers['i3']!.text.replaceAll(',', '.')),
        "devoir1": double.tryParse(s.controllers['d1']!.text.replaceAll(',', '.')),
        "devoir2": double.tryParse(s.controllers['d2']!.text.replaceAll(',', '.')),
      };

      final url = s.draftId == null 
          ? '${ApiConfig.apiUrl}/academics/draft-grades/'
          : '${ApiConfig.apiUrl}/academics/draft-grades/${s.draftId}/';
      
      final resp = s.draftId == null 
          ? await http.post(Uri.parse(url), headers: _headers, body: jsonEncode(payload))
          : await http.patch(Uri.parse(url), headers: _headers, body: jsonEncode(payload));

      if (resp.statusCode <= 201) {
        s.draftId = jsonDecode(resp.body)['id'];
        s.error = null;
      } else {
        s.error = "!";
      }
    } catch (e) {
      s.error = "!";
    } finally {
      if (mounted) setState(() => s.isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        centerTitle: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Notes & Évaluations", style: GoogleFonts.poppins(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 18)),
            Text("${widget.term} • ${widget.schoolClassId ?? 'Étudiant'}", style: GoogleFonts.poppins(color: Colors.grey, fontSize: 11)),
          ],
        ),
        leading: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_ios_new, color: Colors.black, size: 20)),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _isLoading 
            ? _buildLoading() 
            : _globalError != null 
                ? _buildError() 
                : _buildList(),
      ),
    );
  }

  Widget _buildLoading() => Center(child: CircularProgressIndicator(color: _primaryColor, strokeWidth: 3));

  Widget _buildError() => Center(child: Text(_globalError!, style: GoogleFonts.poppins()));

  Widget _buildList() {
    if (_students.isEmpty) return Center(child: Text("Aucun élève trouvé", style: GoogleFonts.poppins()));
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      itemCount: _students.length,
      itemBuilder: (context, index) => _buildStudentCard(_students[index]),
    );
  }

  Widget _buildStudentCard(StudentGradeData student) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 15, offset: const Offset(0, 8))],
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            leading: CircleAvatar(backgroundColor: _primaryColor.withOpacity(0.1), child: Text(student.fullName.isNotEmpty ? student.fullName[0] : "?", style: TextStyle(color: _primaryColor))),
            title: Text(student.fullName, style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 15)),
            subtitle: Row(
              children: [
                Text("Moyenne: ", style: GoogleFonts.poppins(fontSize: 12)),
                Text(student.average.toStringAsFixed(2), style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.bold, color: _primaryColor)),
              ],
            ),
            trailing: _buildStatusIcon(student),
          ),
          const Divider(height: 1, indent: 20, endIndent: 20),
          Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _inputBox("Int 1", student.controllers['i1']!, student),
                  _inputBox("Int 2", student.controllers['i2']!, student),
                  _inputBox("Int 3", student.controllers['i3']!, student),
                  const SizedBox(width: 12),
                  _inputBox("Dev 1", student.controllers['d1']!, student, isDevoir: true),
                  _inputBox("Dev 2", student.controllers['d2']!, student, isDevoir: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputBox(String label, TextEditingController ctrl, StudentGradeData s, {bool isDevoir = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.poppins(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          Container(
            width: 60,
            height: 48,
            decoration: BoxDecoration(
              color: isDevoir ? _primaryColor.withOpacity(0.05) : const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDevoir ? _primaryColor.withOpacity(0.2) : Colors.transparent),
            ),
            child: TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              onChanged: (_) => _onFieldChanged(s),
              style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.bold),
              decoration: const InputDecoration(border: InputBorder.none, hintText: "-"),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIcon(StudentGradeData s) {
    if (s.isSaving) return SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _primaryColor));
    if (s.error != null) return const Icon(Icons.error_outline, color: Colors.red, size: 20);
    if (s.draftId != null) return Icon(Icons.check_circle_rounded, color: _accentColor, size: 20);
    return const Icon(Icons.edit_note, color: Colors.grey, size: 20);
  }
}