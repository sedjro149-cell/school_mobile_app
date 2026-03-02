import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'notes_page.dart';
import 'report_card_page.dart';
import 'timetable_page.dart';
import 'teacher_grades_page.dart'; // ➕ Import de la nouvelle page

class ClassDetailsPage extends StatefulWidget {
  final String classId;
  final String className;
  final String apiUrl;
  final Map<String, dynamic>? initialData;

  // ➕ Matière du prof (optionnel — récupérée via profil si absent)
  final String? subjectId;
  final String? subjectName;

  const ClassDetailsPage({
    Key? key,
    required this.classId,
    required this.className,
    required this.apiUrl,
    this.initialData,
    this.subjectId,
    this.subjectName,
  }) : super(key: key);

  @override
  State<ClassDetailsPage> createState() => _ClassDetailsPageState();
}

class _ClassDetailsPageState extends State<ClassDetailsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool isLoading = true;
  String? error;
  Map<String, dynamic> classDetails = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    if (widget.initialData != null &&
        widget.initialData!.containsKey('students')) {
      setState(() {
        classDetails = widget.initialData!;
        isLoading = false;
      });
    } else {
      _fetchClassDetails();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchClassDetails() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');
      final url = Uri.parse(
          '${widget.apiUrl}/academics/school-classes/${widget.classId}/');

      final response = await http.get(url, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });

      if (response.statusCode == 200) {
        setState(() {
          classDetails = jsonDecode(utf8.decode(response.bodyBytes));
          isLoading = false;
        });
      } else {
        setState(() {
          error =
              "Erreur ${response.statusCode}: Impossible de charger les détails.";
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

  String _getDisplayName(Map<String, dynamic> item) {
    if (item['user'] is Map) {
      final u = item['user'];
      final fn = u['first_name'] ?? u['firstname'] ?? '';
      final ln = u['last_name'] ?? u['lastname'] ?? '';
      if (fn.toString().isNotEmpty) return "$fn $ln";
      return u['username'] ?? 'Inconnu';
    }
    final fn = item['first_name'] ?? item['firstname'] ?? '';
    final ln = item['last_name'] ?? item['lastname'] ?? '';
    if (fn.toString().isNotEmpty) return "$fn $ln";
    return item['username'] ?? item['name'] ?? 'Nom Inconnu';
  }

  // ➕ Navigation vers la page de saisie des notes
  void _navigateToGrades() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeacherGradesPage(
          classId: widget.classId,
          className: widget.className,
          subjectId: widget.subjectId,
          subjectName: widget.subjectName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final students = (classDetails['students'] is List)
        ? List.from(classDetails['students'])
        : [];
    final teachers = (classDetails['teachers'] is List)
        ? List.from(classDetails['teachers'])
        : [];

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FB),
      appBar: AppBar(
        title: Text(widget.className,
            style: GoogleFonts.poppins(
                color: Colors.black87, fontWeight: FontWeight.w700)),
        backgroundColor: Colors.white,
        elevation: 1,
        iconTheme: const IconThemeData(color: Colors.black87),
        bottom: TabBar(
          controller: _tabController,
          labelColor: const Color(0xFF4338CA),
          unselectedLabelColor: Colors.grey,
          indicatorColor: const Color(0xFF4338CA),
          tabs: [
            Tab(text: "Élèves (${students.length})"),
            Tab(text: "Enseignants (${teachers.length})"),
          ],
        ),
      ),
      // ➕ FAB pour accéder directement à la saisie des notes
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _navigateToGrades,
        backgroundColor: const Color(0xFF4338CA),
        icon: const Icon(Icons.edit_note_rounded, color: Colors.white),
        label: Text(
          "Saisir les notes",
          style: GoogleFonts.poppins(
              color: Colors.white, fontWeight: FontWeight.w600),
        ),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Text(error!,
                      style: GoogleFonts.poppins(color: Colors.red)))
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildList(students, isStudent: true),
                    _buildList(teachers, isStudent: false),
                  ],
                ),
    );
  }

  Widget _buildList(List items, {required bool isStudent}) {
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
                isStudent
                    ? FontAwesomeIcons.userGraduate
                    : FontAwesomeIcons.chalkboardUser,
                size: 40,
                color: Colors.grey.shade300),
            const SizedBox(height: 10),
            Text(
                isStudent
                    ? "Aucun élève trouvé"
                    : "Aucun autre enseignant",
                style: GoogleFonts.poppins(color: Colors.grey)),
          ],
        ),
      );
    }

    return ListView.builder(
      // ➕ Padding en bas pour ne pas être masqué par le FAB
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index] is Map
            ? Map<String, dynamic>.from(items[index])
            : <String, dynamic>{};
        final name = _getDisplayName(item);
        final id = item['id']?.toString() ?? '';

        String subjectName = '';
        if (!isStudent) {
          if (item['subject'] is Map && item['subject']['name'] != null) {
            subjectName = item['subject']['name'].toString();
          } else if (item['subject_name'] != null) {
            subjectName = item['subject_name'].toString();
          } else if (item['subjects'] is List &&
              item['subjects'].isNotEmpty) {
            final first = item['subjects'].first;
            if (first is Map && first['name'] != null) {
              subjectName = first['name'].toString();
            } else if (first is String) {
              subjectName = first;
            }
          }
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2))
            ],
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: isStudent
                  ? Colors.blue.shade50
                  : Colors.orange.shade50,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: GoogleFonts.poppins(
                    fontWeight: FontWeight.bold,
                    color: isStudent
                        ? Colors.blue.shade700
                        : Colors.orange.shade700),
              ),
            ),
            title: Text(name,
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
            subtitle: !isStudent && subjectName.isNotEmpty
                ? Text(subjectName,
                    style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500))
                : null,
            trailing: isStudent
                ? PopupMenuButton<String>(
                    onSelected: (value) {
                      // ➕ "notes" navigue désormais vers la page globale de la classe
                      if (value == 'notes') _navigateToGrades();
                      if (value == 'bulletin')
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ReportCardPage(
                                    apiUrl: widget.apiUrl,
                                    studentId: id)));
                      if (value == 'timetable')
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => TimetablePage(
                                    studentId: id,
                                    apiUrl: widget.apiUrl)));
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                          value: 'notes',
                          child: Row(children: [
                            Icon(Icons.edit, size: 18),
                            SizedBox(width: 8),
                            Text("Notes")
                          ])),
                      const PopupMenuItem(
                          value: 'bulletin',
                          child: Row(children: [
                            Icon(Icons.file_copy, size: 18),
                            SizedBox(width: 8),
                            Text("Bulletin")
                          ])),
                      const PopupMenuItem(
                          value: 'timetable',
                          child: Row(children: [
                            Icon(Icons.calendar_today, size: 18),
                            SizedBox(width: 8),
                            Text("Emploi du temps")
                          ])),
                    ],
                  )
                : null,
          ),
        );
      },
    );
  }
}