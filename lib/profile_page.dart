import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'config.dart';

// Import des pages de navigation
import 'report_card_page.dart';
import 'timetable_page.dart';
import 'notes_page.dart';
import 'subjects_page.dart';
import 'class_details_page.dart'; 
import 'notes_page.dart';
class ProfilePage extends StatefulWidget {
  const ProfilePage({Key? key}) : super(key: key);

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> with SingleTickerProviderStateMixin {
  final String baseApi = "${ApiConfig.apiUrl}";
  Map<String, dynamic>? profile;
  bool isLoading = true;
  String? error;
  late AnimationController _animController;

  // --- COULEURS & THEME ---
  final Color primaryColor = const Color(0xFF4338CA); // Indigo 700
  final Color accentColor = const Color(0xFF6366F1);  // Indigo 500
  final Color bgColor = const Color(0xFFF1F5F9);      // Slate 100

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _loadProfile();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  // ===========================================================================
  // === LOGIQUE D'EXTRACTION DE DONNÉES (Le Cœur du Fix) ===
  // ===========================================================================

  Map<String, dynamic> _toMap(dynamic v) {
    if (v == null) return {};
    if (v is Map) return Map<String, dynamic>.from(v);
    return {};
  }

  String _safe(dynamic val, [String fallback = ""]) {
    if (val == null) return fallback;
    return val.toString().trim().isEmpty ? fallback : val.toString().trim();
  }

  /// Cette fonction est capable de trouver le nom peu importe comment le serializer l'a envoyé
  String _smartGetName(Map<String, dynamic> data) {
    // 1. Chercher dans les champs plats définis par tes Serializers (firstname/lastname)
    String f = _safe(data['firstname']); 
    if (f.isEmpty) f = _safe(data['first_name']); // Cas JSON standard

    String l = _safe(data['lastname']);
    if (l.isEmpty) l = _safe(data['last_name']); // Cas JSON standard

    // 2. Si vide, chercher dans l'objet 'user' imbriqué (UserSerializer)
    if (f.isEmpty && l.isEmpty && data.containsKey('user')) {
      final u = _toMap(data['user']);
      f = _safe(u['first_name']);
      if (f.isEmpty) f = _safe(u['firstname']);
      
      l = _safe(u['last_name']);
      if (l.isEmpty) l = _safe(u['lastname']);
    }

    // 3. Construction du résultat
    if (f.isNotEmpty || l.isNotEmpty) {
      return "${_capitalize(f)} ${_capitalize(l)}".trim();
    }

    // 4. Dernier recours : username
    String uName = _safe(data['username']);
    if (uName.isEmpty && data.containsKey('user')) {
      uName = _safe(_toMap(data['user'])['username']);
    }

    return uName.isNotEmpty ? uName : "Utilisateur";
  }

  String _capitalize(String s) {
    if (s.isEmpty) return "";
    return s[0].toUpperCase() + s.substring(1).toLowerCase();
  }

  String _getInitials(String name) {
    if (name.isEmpty) return 'U';
    final parts = name.trim().split(' ');
    if (parts.length > 1) return (parts[0][0] + parts[1][0]).toUpperCase();
    return parts[0][0].toUpperCase();
  }

  // --- NOUVEAU LOGIC D'EXTRACTION DE CLASSE ---
  /// Récupère le nom de la classe
  String _getClassName(Map<String, dynamic> data) {
    // Cas 1: L'objet imbriqué complet {id: 1, name: "Classe"} (provenant de StudentSerializer)
    if (data['school_class'] != null && data['school_class'] is Map) {
      return _safe(data['school_class']['name'], "Non assigné");
    }
    
    // Cas 2: Si le NestedSerializer a exposé un champ 'class_name' plat
    if (_safe(data['class_name']).isNotEmpty) {
      return _safe(data['class_name']);
    }
    
    // Cas 3: Si le NestedSerializer a exposé un champ 'name' plat (parfois le cas pour une classe)
    if (_safe(data['name']).isNotEmpty) {
      return _safe(data['name']);
    }

    // Cas 4: Si l'objet enfant dans la liste Parent n'a que l'ID de classe (school_class_id ou school_class)
    if (_safe(data['school_class_id']).isNotEmpty) {
      return "Classe ID: ${_safe(data['school_class_id'])}";
    }
    if (_safe(data['school_class']).isNotEmpty) {
      // Si school_class est une simple chaîne (l'ID)
      return "Classe ID: ${_safe(data['school_class'])}";
    }

    return "Non assigné";
  }
  // --- FIN NOUVEAU LOGIC ---

  // ===========================================================================
  // === API CALL ===
  // ===========================================================================

  Future<void> _loadProfile() async {
    setState(() { isLoading = true; error = null; });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');
      
      if (token == null) { _logout(); return; }

      final resp = await http.get(
        Uri.parse('$baseApi/core/me/'), 
        headers: {
          'Authorization': 'Bearer $token', 
          'Accept': 'application/json; charset=UTF-8'
        }
      );

      if (resp.statusCode == 200) {
        setState(() {
          profile = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
          isLoading = false;
        });
        _animController.forward(from: 0);
      } else if (resp.statusCode == 401 || resp.statusCode == 403) {
        _logout();
      } else {
        setState(() { error = 'Erreur ${resp.statusCode}'; isLoading = false; });
      }
    } catch (e) {
      setState(() { error = 'Erreur de connexion: ${e.toString()}'; isLoading = false; });
    }
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (!mounted) return;
    // Utiliser un `popAndPushNamed` si la route `/login` existe pour une meilleure UX
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
  }

  // ===========================================================================
  // === UI BUILDER ===
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: isLoading
            ? Center(child: CircularProgressIndicator(color: primaryColor))
            : (error != null || profile == null)
                ? _buildErrorState()
                : _buildContent(),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.wifi_off, size: 64, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          Text("Impossible de charger le profil", style: GoogleFonts.poppins(fontSize: 16)),
          Text(error ?? "Vérifiez votre connexion ou l'API.", style: GoogleFonts.poppins(fontSize: 12, color: Colors.red)),
          TextButton(onPressed: _loadProfile, child: const Text("Réessayer"))
        ],
      ),
    );
  }

  Widget _buildContent() {
    // Détection Rôle basée sur les champs uniques des serializers
    final isParent = profile!.containsKey('students'); // ParentSerializer a 'students'
    final isStudent = profile!.containsKey('school_class') && !isParent; // StudentSerializer a 'school_class'
    final isTeacher = profile!.containsKey('subject') || (profile!.containsKey('classes') && !isParent && !isStudent);

    String roleLabel = "Utilisateur";
    if (isParent) roleLabel = "Parent";
    if (isStudent) roleLabel = "Élève";
    if (isTeacher) roleLabel = "Enseignant";

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        _buildSliverHeader(roleLabel),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              FadeTransition(
                opacity: _animController,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
                      .animate(CurvedAnimation(parent: _animController, curve: Curves.easeOut)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 20),
                      // Carte Infos Personnelles (Email, Tel, ID)
                      _buildMainInfoCard(isParent, isStudent, isTeacher),
                      const SizedBox(height: 25),

                      // Section dynamique selon le rôle
                      if (isParent) _buildParentSection(),
                      if (isStudent) _buildStudentSection(profile!),
                      if (isTeacher) _buildTeacherSection(),

                      const SizedBox(height: 40),
                      _buildLogoutButton(),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  // --- HEADER SLIVER ---
  Widget _buildSliverHeader(String role) {
    final fullName = _smartGetName(profile!);
    final initials = _getInitials(fullName);

    return SliverAppBar(
      expandedHeight: 250,
      pinned: true,
      backgroundColor: primaryColor,
      elevation: 0,
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [const Color(0xFF312E81), primaryColor], // Indigo foncé -> Indigo
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            Positioned(right: -60, top: -60, child: CircleAvatar(radius: 140, backgroundColor: Colors.white.withOpacity(0.05))),
            
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 40),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle, 
                    border: Border.all(color: Colors.white.withOpacity(0.3), width: 2)
                  ),
                  child: CircleAvatar(
                    radius: 46,
                    backgroundColor: Colors.white,
                    child: Text(initials, style: GoogleFonts.poppins(fontSize: 28, fontWeight: FontWeight.bold, color: primaryColor)),
                  ),
                ),
                const SizedBox(height: 12),
                Text(fullName, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(20)),
                  child: Text(role.toUpperCase(), style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        IconButton(onPressed: _loadProfile, icon: const Icon(Icons.refresh, color: Colors.white))
      ],
    );
  }

  // --- CARTE INFOS PRINCIPALES ---
  Widget _buildMainInfoCard(bool isParent, bool isStudent, bool isTeacher) {
    // user est toujours un objet imbriqué via UserSerializer
    final user = _toMap(profile!['user']); 
    final email = _safe(user['email']);
    final phone = _safe(profile!['phone']); // Champ direct dans ParentSerializer
    final id = _safe(profile!['id']);

    String? subLabel;
    String? subValue;

    if (isTeacher && profile!['subject'] != null) {
      subLabel = "Matière";
      subValue = _safe(_toMap(profile!['subject'])['name']);
    } else if (isStudent) {
      subLabel = "Classe";
      subValue = _getClassName(profile!);
    }

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 15, offset: const Offset(0, 5))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Mes Informations", style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(6)),
                child: Text("ID: $id", style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: primaryColor)),
              )
            ],
          ),
          const Divider(height: 30),
          if (email.isNotEmpty) _infoRow(Icons.email_outlined, "Email", email),
          const SizedBox(height: 16),
          if (phone.isNotEmpty) 
            _infoRow(Icons.phone_outlined, "Téléphone", phone)
          else if (isParent)
            _infoRow(Icons.phone_missed, "Téléphone", "Non renseigné", isGrey: true),
            
          if (subLabel != null && subValue != null) ...[
            const SizedBox(height: 16),
            _infoRow(Icons.class_outlined, subLabel, subValue, isPrimary: true),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {bool isPrimary = false, bool isGrey = false}) {
    return Row(
      children: [
        Icon(icon, size: 20, color: isGrey ? Colors.grey.shade300 : Colors.grey.shade400),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade500)),
              Text(
                value, 
                style: GoogleFonts.poppins(
                  fontSize: 14, 
                  fontWeight: isPrimary ? FontWeight.bold : FontWeight.w500,
                  color: isPrimary ? primaryColor : (isGrey ? Colors.grey : Colors.black87)
                )
              ),
            ],
          ),
        )
      ],
    );
  }

  // --- SECTION PARENT (CORRIGÉE) ---
  Widget _buildParentSection() {
    final students = profile!['students'] is List ? profile!['students'] as List : [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text("Mes Enfants", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 16),
        if (students.isEmpty)
          Container(
            padding: const EdgeInsets.all(30),
            width: double.infinity,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                Icon(FontAwesomeIcons.child, size: 40, color: Colors.grey.shade200),
                const SizedBox(height: 10),
                Text("Aucun enfant associé.", style: GoogleFonts.poppins(color: Colors.grey)),
              ],
            ),
          ),
        
        ...students.map((childData) {
          final c = _toMap(childData);
          // UTILISATION DE _smartGetName POUR LES ENFANTS AUSSI
          final name = _smartGetName(c); 
          final sId = _safe(c['id']);
          final className = _getClassName(c); // Utilise la fonction améliorée

          return Container(
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: primaryColor.withOpacity(0.08), blurRadius: 15, offset: const Offset(0, 5))],
            ),
            child: Column(
              children: [
                // Header Enfant
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Colors.grey.shade100)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.orange.shade50,
                        child: Text(_getInitials(name), style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.orange)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                // Badge Classe
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(6)),
                                  child: Text(className, style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.blue)),
                                ),
                                const SizedBox(width: 8),
                                // Badge ID
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(6)),
                                  child: Text(sId, style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600)),
                                ),
                              ],
                            )
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Actions
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                       _childActionBtn(sId, "Notes", FontAwesomeIcons.pencil, Colors.blue, 
                        () => Navigator.push(context, MaterialPageRoute(builder: (_) => NotesPage(studentId: sId)))),
                      _childActionBtn(sId, "Bulletin", FontAwesomeIcons.fileLines, Colors.purple, 
                        () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportCardPage(apiUrl: baseApi, studentId: sId)))),
                      _childActionBtn(sId, "Horaires", FontAwesomeIcons.calendarDay, Colors.orange, 
                        () => Navigator.push(context, MaterialPageRoute(builder: (_) => TimetablePage(studentId: sId)))),
                    ],
                  ),
                )
              ],
            ),
          );
        }).toList()
      ],
    );
  }

  Widget _childActionBtn(String sId, String label, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 80,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 5),
            Text(label, style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  // --- SECTION ELEVE ---
  Widget _buildStudentSection(Map<String, dynamic> p) {
    final sId = _safe(p['id']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Mon Espace", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 1.5,
          children: [
            _dashboardCard("Notes", "Devoirs & Compos", FontAwesomeIcons.pencil, const Color(0xFF3B82F6), 
               () => Navigator.push(context, MaterialPageRoute(builder: (_) => NotesPage(studentId: sId)))),
            _dashboardCard("Emploi du temps", "Planning", FontAwesomeIcons.calendar, const Color(0xFF8B5CF6), 
               () => Navigator.push(context, MaterialPageRoute(builder: (_) => TimetablePage(studentId: sId)))),
            _dashboardCard("Bulletins", "Trimestres", FontAwesomeIcons.fileContract, const Color(0xFF10B981), 
               () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportCardPage(apiUrl: baseApi, studentId: sId)))),
            _dashboardCard("Matières", "Mes Cours", FontAwesomeIcons.book, const Color(0xFFF59E0B), 
               () => Navigator.pushNamed(context, '/subjects', arguments: {'studentId': sId})),
          ],
        ),
      ],
    );
  }

  Widget _dashboardCard(String title, String subtitle, IconData icon, Color color, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.grey.shade200),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: color),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(subtitle, style: GoogleFonts.poppins(fontSize: 10, color: Colors.grey)),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  // --- SECTION ENSEIGNANT ---
  Widget _buildTeacherSection() {
    final classesRaw = profile!['classes'] is List ? profile!['classes'] as List : [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("Mes Classes", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
            Chip(label: Text("${classesRaw.length}", style: const TextStyle(color: Colors.white)), backgroundColor: primaryColor, padding: EdgeInsets.zero)
          ],
        ),
        const SizedBox(height: 10),
        
        if (classesRaw.isEmpty)
           const Card(child: Padding(padding: EdgeInsets.all(20), child: Center(child: Text("Aucune classe affectée.")))),

        ...classesRaw.map((c) {
          final cls = _toMap(c);
          final String classId = _safe(cls['id']);
          final String className = _safe(cls['name'], "Classe");

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(10)),
                child: Icon(FontAwesomeIcons.users, size: 18, color: primaryColor),
              ),
              title: Text(className, style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
              subtitle: Text("Niveau: ${_safe(cls['level'], "N/A")}", style: GoogleFonts.poppins(fontSize: 12)),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              
              // --- MODIFICATION ICI ---
              onTap: () {
                // On dirige vers la page détaillée
                Navigator.push(
                  context, 
                  MaterialPageRoute(
                    builder: (_) => ClassDetailsPage(
                      classId: classId,
                      className: className,
                      apiUrl: baseApi,
                      // On ne passe pas initialData car 'cls' ici est incomplet. 
                      // La nouvelle page va charger le reste.
                    )
                  )
                );
              },
              // ------------------------
            ),
          );
        }).toList()
      ],
    );
  }
  Widget _buildLogoutButton() {
    return TextButton.icon(
      onPressed: _logout,
      style: TextButton.styleFrom(
        backgroundColor: Colors.red.shade50,
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(Icons.logout, color: Colors.red.shade400, size: 20),
      label: Text("Se déconnecter", style: GoogleFonts.poppins(color: Colors.red.shade500, fontWeight: FontWeight.w600)),
    );
  }
}