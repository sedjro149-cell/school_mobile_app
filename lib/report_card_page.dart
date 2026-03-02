import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// --- Modèles de données ---

class SubjectData {
  final String name;
  final double? coefficient;
  final double? averageSubject;
  final double? averageCoeff;
  final double? averageInterro;
  final String comment;
  // Détails
  final String i1, i2, i3, d1, d2;

  SubjectData({
    required this.name,
    this.coefficient,
    this.averageSubject,
    this.averageCoeff,
    this.averageInterro,
    required this.comment,
    this.i1 = "-", this.i2 = "-", this.i3 = "-", this.d1 = "-", this.d2 = "-",
  });

  factory SubjectData.fromJson(Map<String, dynamic> json) {
    double? safeDouble(dynamic v) {
      if (v == null || v == "") return null;
      if (v is double) return v;
      if (v is int) return v.toDouble();
      return double.tryParse(v.toString());
    }
    String fmt(dynamic v) => (v == null || v == "") ? "-" : v.toString();

    return SubjectData(
      name: json['subject'] ?? "Matière inconnue",
      coefficient: safeDouble(json['coefficient']),
      averageSubject: safeDouble(json['average_subject']),
      averageCoeff: safeDouble(json['average_coeff']),
      averageInterro: safeDouble(json['average_interro']),
      comment: json['comment'] ?? "",
      i1: fmt(json['interrogation1']),
      i2: fmt(json['interrogation2']),
      i3: fmt(json['interrogation3']),
      d1: fmt(json['devoir1']),
      d2: fmt(json['devoir2']),
    );
  }
}

class ReportCardData {
  final String studentFirstname;
  final String studentLastname;
  final String studentClass;
  final String term;
  final double? termAverage;
  final int? rank;
  final double? bestAverage;
  final double? worstAverage;
  final List<SubjectData> subjects;

  ReportCardData({
    required this.studentFirstname,
    required this.studentLastname,
    required this.studentClass,
    required this.term,
    this.termAverage,
    this.rank,
    this.bestAverage,
    this.worstAverage,
    required this.subjects,
  });

  factory ReportCardData.fromJson(Map<String, dynamic> json) {
    double? safeDouble(dynamic v) {
      if (v == null || v == "") return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    var listSubjects = json['subjects'] as List? ?? [];
    List<SubjectData> parsedSubjects = listSubjects.map((s) => SubjectData.fromJson(s)).toList();

    return ReportCardData(
      studentFirstname: json['student_firstname'] ?? "",
      studentLastname: json['student_lastname'] ?? "",
      studentClass: json['student_class'] ?? "",
      term: json['term'] ?? "",
      termAverage: safeDouble(json['term_average']),
      rank: json['rank'],
      bestAverage: safeDouble(json['best_average']),
      worstAverage: safeDouble(json['worst_average']),
      subjects: parsedSubjects,
    );
  }
}

// --- Page Principale ---

class ReportCardPage extends StatefulWidget {
  final String apiUrl;
  final String? studentId; 
  
  const ReportCardPage({Key? key, required this.apiUrl, this.studentId}) : super(key: key);

  @override
  State<ReportCardPage> createState() => _ReportCardPageState();
}

class _ReportCardPageState extends State<ReportCardPage> {
  bool isLoading = false;
  String? error;
  ReportCardData? reportCard;
  String selectedTerm = 'T1';

  @override
  void initState() {
    super.initState();
    _fetchReportCard();
  }

  // --- Helpers UI ---
  Color _getMentionColor(double? avg) {
    if (avg == null) return Colors.grey;
    if (avg >= 16) return const Color(0xFF10B981); // Très Bien (Green)
    if (avg >= 14) return const Color(0xFF84CC16); // Bien (Lime)
    if (avg >= 12) return const Color(0xFF6366F1); // Assez Bien (Indigo)
    if (avg >= 10) return const Color(0xFFF59E0B); // Passable (Amber)
    return const Color(0xFFEF4444); // Insuffisant (Red)
  }

  String _getMentionLabel(double? avg) {
    if (avg == null) return "—";
    if (avg >= 16) return "Très Bien";
    if (avg >= 14) return "Bien";
    if (avg >= 12) return "Assez Bien";
    if (avg >= 10) return "Passable";
    return "Insuffisant";
  }

  String _fmtDouble(double? v, {int decimals = 2}) {
    if (v == null) return "-";
    return v.toStringAsFixed(decimals);
  }

  // --- Logique API ---
  Future<void> _fetchReportCard() async {
    setState(() {
      isLoading = true;
      error = null;
      reportCard = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');
      
      final queryParams = <String, String>{
        'term': selectedTerm,
      };
      if (widget.studentId != null && widget.studentId!.isNotEmpty) {
        queryParams['student_id'] = widget.studentId!;
      }

      final uri = Uri.parse("${widget.apiUrl}/academics/report-cards/")
          .replace(queryParameters: queryParams);

      final response = await http.get(uri, headers: {
        'Content-Type': 'application/json',
        'Authorization': token != null ? 'Bearer $token' : '',
      });

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        if (data.isNotEmpty) {
          setState(() {
            reportCard = ReportCardData.fromJson(data[0]);
            isLoading = false;
          });
        } else {
          setState(() {
            error = "Aucun bulletin trouvé pour ce trimestre.";
            isLoading = false;
          });
        }
      } else if (response.statusCode == 401) {
        setState(() { error = "Session expirée. Veuillez vous reconnecter."; isLoading = false; });
      } else {
        setState(() {
          error = "Erreur ${response.statusCode}: Impossible de récupérer le bulletin.";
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

  // --- Widgets UI ---

  // 1. Carte Résumé (Haut de page)
  Widget _buildSummaryCard(ReportCardData data) {
    final mentionColor = _getMentionColor(data.termAverage);
    
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [mentionColor.withOpacity(0.9), mentionColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(color: mentionColor.withOpacity(0.4), blurRadius: 12, offset: const Offset(0, 6))
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("MOYENNE GÉNÉRALE", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1)),
                  Text(
                    data.termAverage != null ? data.termAverage!.toStringAsFixed(2) : "—",
                    style: GoogleFonts.poppins(color: Colors.white, fontSize: 42, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(12)),
                child: Column(
                  children: [
                    Text("RANG", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold)),
                    Text(
                      data.rank != null ? "${data.rank}e" : "-",
                      style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              )
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: Colors.white.withOpacity(0.3)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMiniStat("Meilleure", data.bestAverage, Icons.arrow_upward),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  _getMentionLabel(data.termAverage).toUpperCase(),
                  style: GoogleFonts.poppins(color: mentionColor, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
              _buildMiniStat("Faible", data.worstAverage, Icons.arrow_downward),
            ],
          )
        ],
      ),
    );
  }

  Widget _buildMiniStat(String label, double? val, IconData icon) {
    return Column(
      children: [
        Row(children: [
          Icon(icon, color: Colors.white70, size: 14),
          const SizedBox(width: 4),
          Text(label, style: GoogleFonts.poppins(color: Colors.white70, fontSize: 11)),
        ]),
        Text(val != null ? val.toStringAsFixed(2) : "-", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
      ],
    );
  }

  // 2. Tuile de matière (Liste) - ajout des moyennes interro & coeff
  Widget _buildSubjectTile(SubjectData subject) {
    final color = _getMentionColor(subject.averageSubject);
    
    // Remplacement des Colors.slate par Colors.blueGrey
    final textColor = Colors.blueGrey[800];
    final subTextColor = Colors.blueGrey[500];
    final iconColor = Colors.blueGrey[400];
    final detailBg = Colors.blueGrey[50]; 

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade100),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: Colors.transparent,
        collapsedBackgroundColor: Colors.transparent,
        leading: Container(
          width: 40, height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle),
          child: Text(
            subject.averageSubject != null ? subject.averageSubject!.toStringAsFixed(0) : "-",
            style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: color),
          ),
        ),
        title: Text(subject.name, style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 15, color: textColor)),
        // subtitle amélioré : coefficient + moyenne coefficiée + moyenne interros (si disponibles)
        subtitle: Row(
          children: [
            Text("Coef: ${subject.coefficient ?? 1}", style: GoogleFonts.poppins(fontSize: 12, color: subTextColor)),
            const SizedBox(width: 8),
            // Moyenne coefficiée
            if (subject.averageCoeff != null) ...[
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                child: Text("Moy coeff: ${_fmtDouble(subject.averageCoeff)}", style: GoogleFonts.poppins(fontSize: 11, color: subTextColor, fontWeight: FontWeight.w600)),
              ),
            ],
            // Moyenne interrogations
            if (subject.averageInterro != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                child: Text("Moy I: ${_fmtDouble(subject.averageInterro, decimals: 1)}", style: GoogleFonts.poppins(fontSize: 11, color: subTextColor, fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              subject.averageSubject != null ? subject.averageSubject!.toStringAsFixed(2) : "-",
              style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 16, color: color),
            ),
            Icon(Icons.expand_more, size: 18, color: iconColor),
          ],
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            color: detailBg, // Background gris très clair
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildDetailColumn("Interrogations", [
                        "I1: ${subject.i1}",
                        "I2: ${subject.i2}",
                        "I3: ${subject.i3}",
                        // afficher clairement la moyenne des interros (demandée)
                        "Moy interro: ${subject.averageInterro != null ? _fmtDouble(subject.averageInterro) : '-'}"
                      ], Colors.blue),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildDetailColumn("Devoirs", [
                        "D1: ${subject.d1}",
                        "D2: ${subject.d2}",
                        // afficher la moyenne coefficiée pour cette matière (demandée)
                        "Moy coeff.: ${subject.averageCoeff != null ? _fmtDouble(subject.averageCoeff) : '-'}"
                      ], Colors.purple),
                    ),
                  ],
                ),
                if (subject.comment.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.blueGrey.shade200)),
                    child: Text(
                      "👨‍🏫 ${subject.comment}",
                      style: GoogleFonts.poppins(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.blueGrey[600]),
                    ),
                  ),
                ]
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildDetailColumn(String title, List<String> items, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: GoogleFonts.poppins(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
        const SizedBox(height: 4),
        ...items.map((t) => Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(t, style: GoogleFonts.poppins(fontSize: 12, color: Colors.blueGrey[700])),
        ))
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC), // Fond gris très clair
      appBar: AppBar(
        title: Text("Bulletin Scolaire", style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: Colors.blueGrey[800])),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: Colors.blueGrey[800]),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: selectedTerm,
              icon: const Icon(Icons.calendar_today, size: 18),
              style: GoogleFonts.poppins(color: Colors.indigo, fontWeight: FontWeight.bold),
              items: ['T1', 'T2', 'T3'].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() => selectedTerm = v);
                  _fetchReportCard();
                }
              },
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error!, textAlign: TextAlign.center, style: GoogleFonts.poppins(color: Colors.red))))
            : reportCard == null
              ? Center(child: Text("Aucune donnée disponible", style: GoogleFonts.poppins()))
              : RefreshIndicator(
                  onRefresh: _fetchReportCard,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 40),
                    children: [
                      // Header Info Élève
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Colors.indigo.shade50,
                              radius: 24,
                              child: Text(
                                reportCard!.studentFirstname.isNotEmpty ? reportCard!.studentFirstname[0] : "?",
                                style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.indigo, fontSize: 20),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("${reportCard!.studentFirstname} ${reportCard!.studentLastname}", style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blueGrey[900])),
                                Text("Classe: ${reportCard!.studentClass}", style: GoogleFonts.poppins(color: Colors.blueGrey[500], fontSize: 13)),
                              ],
                            )
                          ],
                        ),
                      ),
                      
                      _buildSummaryCard(reportCard!),
                      
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                        child: Text("DÉTAIL DES MATIÈRES", style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.blueGrey[400], fontSize: 12, letterSpacing: 1)),
                      ),
                      
                      if (reportCard!.subjects.isEmpty)
                        Padding(padding: const EdgeInsets.all(30), child: Center(child: Text("Aucune matière notée.", style: GoogleFonts.poppins(color: Colors.grey))))
                      else
                        ...reportCard!.subjects.map((s) => _buildSubjectTile(s)).toList(),
                    ],
                  ),
                ),
    );
  }
}
