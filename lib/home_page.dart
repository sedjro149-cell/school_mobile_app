import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Pour gérer la barre d'état
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'config.dart';

// Import pages
import 'notes_page.dart';
import 'report_card_page.dart';
import 'timetable_page.dart';
import 'subjects_page.dart';
import 'profile_page.dart';
import 'class_info_page.dart';
import 'child_details_page.dart';
import 'fees_page.dart';
import 'teacher_classes_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({Key? key}) : super(key: key);
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  Map<String, dynamic>? profile;
  bool isLoading = true;
  String? errorMessage;
  int _notifCount = 0;

  // Animation controller pour l'apparition fluide
  late AnimationController _animController;

  static String get _ME_ENDPOINT => '${ApiConfig.apiUrl}/core/me/';
  static String get _NOTIFS_ENDPOINT => '${ApiConfig.apiUrl}/notifications/';

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

    // Appel après le build pour lancer le fetch
    WidgetsBinding.instance.addPostFrameCallback((_) {
      fetchProfile();
      _animController.forward();
    });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  // ---------- Helpers & Logique (Conservés et optimisés) ----------

  String _greeting() {
    var hour = DateTime.now().hour;
    if (hour < 12) return 'Bonjour';
    if (hour < 18) return 'Bon après-midi';
    return 'Bonsoir';
  }

  Map<String, dynamic> _asMap(dynamic maybe) {
    if (maybe == null) return <String, dynamic>{};
    if (maybe is Map) return Map<String, dynamic>.from(maybe);
    return <String, dynamic>{};
  }

  String _displayName(Map<String, dynamic>? p) {
    if (p == null) return 'Invité';
    final userMap = p.containsKey('user') && p['user'] != null ? _asMap(p['user']) : _asMap(p);
    final first = (userMap['first_name'] ?? userMap['firstname'] ?? '').toString().trim();
    final last = (userMap['last_name'] ?? userMap['lastname'] ?? '').toString().trim();
    if (first.isNotEmpty) return first;
    return (userMap['username'] ?? 'Utilisateur').toString();
  }

  String _getRoleLabel(Map<String, dynamic>? p) {
    if (p == null) return '';
    if (p.containsKey('students')) return 'Espace Parent';
    if (p.containsKey('teacher_id') || p.containsKey('classes')) return 'Espace Enseignant';
    if (p.containsKey('school_class')) {
      final className = _asMap(p['school_class'])['name'] ?? '';
      return 'Élève ${className.isNotEmpty ? "· $className" : ""}';
    }
    return 'Mon Espace';
  }

  Future<void> fetchProfile() async {
    setState(() { isLoading = true; errorMessage = null; });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');

      if (token == null || token.isEmpty) {
        setState(() { profile = null; isLoading = false; });
        return;
      }

      final uri = Uri.parse(_ME_ENDPOINT);
      final resp = await http.get(uri, headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'});

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        setState(() { profile = data; isLoading = false; });
        _fetchNotificationsCount();
      } else if (resp.statusCode == 401 || resp.statusCode == 403) {
        _forceLogout();
      } else {
        setState(() { errorMessage = 'Erreur serveur (${resp.statusCode})'; isLoading = false; profile = null; });
      }
    } catch (e) {
      setState(() { errorMessage = 'Erreur de connexion'; isLoading = false; profile = null; });
    }
  }

  Future<void> _fetchNotificationsCount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');
      if (token == null) return;
      final resp = await http.get(Uri.parse(_NOTIFS_ENDPOINT), headers: {'Authorization': 'Bearer $token'});
      if (resp.statusCode == 200) {
        final List arr = jsonDecode(resp.body);
        int unread = arr.where((e) => e['read'] != true).length;
        if (mounted) setState(() => _notifCount = unread);
      }
    } catch (_) {}
  }

  Future<void> _forceLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access');
    await prefs.remove('refresh');
    if (mounted) Navigator.pushReplacementNamed(context, '/login');
  }

  // ---------- Construction de l'UI ----------

  @override
  Widget build(BuildContext context) {
    // Palette de couleurs moderne
    final bgGradientStart = const Color(0xFFF9FAFD); // Blanc bleuté très léger
    final bgGradientEnd = const Color(0xFFF0F4F8);

    return Scaffold(
      backgroundColor: bgGradientStart,
      extendBodyBehindAppBar: true, // Important pour l'effet de transparence
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark, // Icônes de status bar noires
        child: Stack(
          children: [
            // Arrière-plan subtil
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bgGradientStart, bgGradientEnd],
                ),
              ),
            ),
            // Formes décoratives floues (Blobs) en arrière plan
            Positioned(
              top: -100, right: -100,
              child: _blurredBlob(Colors.indigo.withOpacity(0.08), 300),
            ),
            Positioned(
              top: 200, left: -50,
              child: _blurredBlob(Colors.purple.withOpacity(0.05), 200),
            ),

            // Contenu principal
            isLoading 
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2)) 
              : _buildMainContent(),
          ],
        ),
      ),
    );
  }

  Widget _blurredBlob(Color color, double size) {
    return Container(
      width: size, height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
        child: Container(color: Colors.transparent),
      ),
    );
  }

  Widget _buildMainContent() {
    // Si pas connecté ou erreur
    if (profile == null) {
      return _buildGuestLanding();
    }

    return RefreshIndicator(
      onRefresh: fetchProfile,
      color: Colors.indigo,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          _buildSliverAppBar(),
          _buildSliverHeader(),
          _buildSliverGrid(),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  // 1. La barre d'app flottante et moderne
  Widget _buildSliverAppBar() {
    return SliverAppBar(
      backgroundColor: Colors.transparent, // Transparence totale au début
      elevation: 0,
      pinned: true,
      expandedHeight: 0, // Pas d'expansion classique, on gère le header séparément
      toolbarHeight: 70,
      flexibleSpace: ClipRRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(color: Colors.white.withOpacity(0.5)),
        ),
      ),
      title: Row(
        children: [
          // Petit logo ou icône
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.indigo.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.school_rounded, color: Colors.indigo, size: 20),
          ),
          const SizedBox(width: 10),
          Text(
            'SchoolConnect',
            style: GoogleFonts.poppins(color: Colors.black87, fontWeight: FontWeight.w600, fontSize: 16),
          ),
        ],
      ),
      actions: [
        // NOUVEAU BOUTON : Annonces
        _buildAnnouncementButton(),
        const SizedBox(width: 8),
        _buildNotificationButton(),
        const SizedBox(width: 16),
      ],
    );
  }

  Widget _buildIconButton({
    required IconData icon,
    required VoidCallback onTap,
    required Color iconColor,
    Color? badgeColor,
    String? badgeText,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        width: 45, height: 45,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.grey.shade200),
          borderRadius: BorderRadius.circular(15),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, color: iconColor, size: 22),
            if (badgeColor != null && badgeText != null)
              Positioned(
                top: 8, right: 8,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle),
                  child: Text(
                    badgeText,
                    style: GoogleFonts.poppins(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              )
          ],
        ),
      ),
    );
  }

  // Bouton Annonces
  Widget _buildAnnouncementButton() {
    return _buildIconButton(
      icon: FontAwesomeIcons.bullhorn,
      iconColor: Colors.indigo.shade600,
      onTap: () => Navigator.pushNamed(context, '/announcements', arguments: {'apiUrl': ApiConfig.apiUrl}),
    );
  }

  Widget _buildNotificationButton() {
    return _buildIconButton(
      icon: Icons.notifications_outlined,
      iconColor: Colors.black87,
      onTap: () async {
        await Navigator.pushNamed(context, '/notifications');
        _fetchNotificationsCount();
      },
      badgeColor: _notifCount > 0 ? Colors.red : null,
      badgeText: _notifCount > 0 ? (_notifCount > 9 ? '9+' : '$_notifCount') : null,
    );
  }

  // 2. Le gros titre "Bonjour"
  Widget _buildSliverHeader() {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _greeting() + ',',
              style: GoogleFonts.poppins(fontSize: 16, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            Text(
              _displayName(profile),
              style: GoogleFonts.poppins(fontSize: 28, color: Colors.black87, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.indigo.shade50,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _getRoleLabel(profile),
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.indigo, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 3. La Grille de cartes (Bento Grid) — responsive et stable
  Widget _buildSliverGrid() {
    final cards = _getMenuCards(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final double maxWidth = constraints.crossAxisExtent; // largeur disponible (après padding)
          // responsive columns: 1, 2, or 3 depending on width
          int columns = 1;
          if (maxWidth >= 1000) columns = 3;
          else if (maxWidth >= 600) columns = 2;
          else columns = 1;

          // target card height to keep proportions consistent
          const double targetCardHeight = 150.0;
          final double childAspectRatio = (maxWidth / columns) / targetCardHeight;

          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              childAspectRatio: childAspectRatio,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final animation = CurvedAnimation(parent: _animController, curve: Interval(0.05 * index.clamp(0, 10), 1.0, curve: Curves.easeOut));
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(animation),
                    child: cards[index],
                  ),
                );
              },
              childCount: cards.length,
            ),
          );
        },
      ),
    );
  }

  // ---------- Logique de génération des cartes (Adaptée) ----------
  List<Widget> _getMenuCards(BuildContext context) {
    List<Widget> items = [];
    final cleanProfile = profile ?? {};

    // Raccourcis pour vérifier les rôles
    final isStudent = cleanProfile.containsKey('school_class');
    final isParent = cleanProfile.containsKey('students');
    final isTeacher = cleanProfile.containsKey('classes') || cleanProfile.containsKey('teacher_id');

    // Carte Profil (Toujours présente)
    items.add(_ModernMenuCard(
      title: 'Mon Profil',
      subtitle: 'Données personnelles',
      icon: FontAwesomeIcons.userAstronaut,
      color: Colors.indigo,
      onTap: () => Navigator.pushNamed(context, '/profile', arguments: cleanProfile),
    ));

    // NOUVELLE CARTE: Annonces (pour tous les rôles)
    items.add(_ModernMenuCard(
      title: 'Annonces',
      subtitle: 'Actualités & événements',
      icon: FontAwesomeIcons.scroll,
      color: Colors.purple,
      onTap: () => Navigator.pushNamed(context, '/announcements', arguments: {'apiUrl': ApiConfig.apiUrl}),
    ));

    // Student cards
    if (isStudent) {
      final sId = (cleanProfile['id'] ?? cleanProfile['student_id'] ?? cleanProfile['user']?['id'])?.toString() ?? '';

      items.add(_ModernMenuCard(
        title: 'Notes',
        subtitle: 'Dernières évals',
        icon: FontAwesomeIcons.chartLine,
        color: Colors.blue,
        onTap: () => sId.isEmpty 
          ? Navigator.pushNamed(context, '/notes', arguments: {'studentId': cleanProfile['id']})
          : Navigator.push(context, MaterialPageRoute(builder: (_) => NotesPage(studentId: sId))),
      ));

      items.add(_ModernMenuCard(
        title: 'Emploi du temps',
        subtitle: 'Cette semaine',
        icon: FontAwesomeIcons.calendarDay,
        color: Colors.deepPurple,
        onTap: () => sId.isEmpty 
          ? Navigator.pushNamed(context, '/timetable', arguments: {'studentId': cleanProfile['id']})
          : Navigator.push(context, MaterialPageRoute(builder: (_) => TimetablePage(studentId: sId, apiUrl: ApiConfig.apiUrl))),
      ));

      items.add(_ModernMenuCard(
        title: 'Bulletin',
        subtitle: 'Trimestriel',
        icon: FontAwesomeIcons.fileContract,
        color: Colors.teal,
        onTap: () => sId.isEmpty 
          ? Navigator.pushNamed(context, '/report_card', arguments: {'studentId': cleanProfile['id']})
          : Navigator.push(context, MaterialPageRoute(builder: (_) => ReportCardPage(apiUrl: ApiConfig.apiUrl, studentId: sId))),
      ));

      items.add(_ModernMenuCard(
        title: 'Matières',
        subtitle: 'Cours & PDF',
        icon: FontAwesomeIcons.bookOpen,
        color: Colors.orange,
        onTap: () => Navigator.pushNamed(context, '/subjects', arguments: {'studentId': sId}),
      ));

      items.add(_ModernMenuCard(
        title: 'Paiements',
        subtitle: 'Status des frais',
        icon: FontAwesomeIcons.wallet,
        color: Colors.green,
        onTap: () => Navigator.pushNamed(context, '/fees', arguments: {'studentId': sId}),
      ));
    }

    // Parent dashboard: plus riche
    if (isParent) {
      items.add(_ModernMenuCard(
        title: 'Mes Enfants',
        subtitle: 'Suivi & Bulletins',
        icon: FontAwesomeIcons.peopleRoof,
        color: Colors.pink,
        onTap: () => Navigator.pushNamed(context, '/children', arguments: {'children': cleanProfile['students']}),
      ));

      items.add(_RoleStatCard(
        title: 'Frais & Absences',
        subtitle: 'Prochaine échéance / Absences',
        icon: FontAwesomeIcons.moneyBillWave,
        color: Colors.amber,
        onTap: () => Navigator.pushNamed(context, '/fees', arguments: {'forParent': true}),
        count: _countPendingFeesForParent(cleanProfile),
        secondaryCount: _countRecentAbsencesForParent(cleanProfile),
      ));

      items.add(_ModernMenuCard(
        title: 'Messages',
        subtitle: 'Contacter les professeurs',
        icon: FontAwesomeIcons.comments,
        color: Colors.indigo,
        onTap: () => Navigator.pushNamed(context, '/messages', arguments: {'forParent': true}),
      ));
    }

    // Enseignant: dashboard enrichi
    if (isTeacher) {
      items.add(_ModernMenuCard(
        title: 'Mes Classes',
        subtitle: 'Gestion & Appel',
        icon: FontAwesomeIcons.chalkboardUser,
        color: Colors.cyan,
        onTap: () => Navigator.pushNamed(context, '/teacher_classes', arguments: {'teacher': cleanProfile}),
      ));

      items.add(_QuickActionsCard(
        onTakeAttendance: () => Navigator.pushNamed(context, '/attendance', arguments: {'teacher': cleanProfile}),
        onAddGrade: () => Navigator.pushNamed(context, '/grade_add', arguments: {'teacher': cleanProfile}),
        onAnnouncement: () => Navigator.pushNamed(context, '/announcement_create', arguments: {'teacher': cleanProfile}),
      ));

      items.add(_RoleStatCard(
        title: 'Aujourd\'hui',
        subtitle: 'Cours & RDV',
        icon: FontAwesomeIcons.clock,
        color: Colors.deepPurple,
        onTap: () => Navigator.pushNamed(context, '/timetable', arguments: {'teacher': cleanProfile}),
        count: _countTodayLessonsForTeacher(cleanProfile),
        secondaryCount: _countPendingMarksForTeacher(cleanProfile),
      ));

      items.add(_ModernMenuCard(
        title: 'Annuaire',
        subtitle: 'Tous les professeurs',
        icon: FontAwesomeIcons.addressBook,
        color: Colors.green,
        onTap: () => Navigator.pushNamed(context, '/staff_directory'),
      ));

      items.add(_ModernMenuCard(
        title: 'Messages',
        subtitle: 'Parents & Équipe',
        icon: FontAwesomeIcons.envelope,
        color: Colors.orange,
        onTap: () => Navigator.pushNamed(context, '/messages', arguments: {'forTeacher': true}),
      ));
    }

    return items;
  }

  // ---------- Petits helpers de comptage (Placeholders rapides) ----------
  int _countPendingFeesForParent(Map<String, dynamic> parent) {
    try {
      final students = parent['students'] as List?;
      if (students == null) return 0;
      int sum = 0;
      for (var s in students) {
        if (s is Map && s.containsKey('pending_fees')) sum += (s['pending_fees'] as int?) ?? 0;
      }
      return sum;
    } catch (_) { return 0; }
  }

  int _countRecentAbsencesForParent(Map<String, dynamic> parent) {
    try {
      final students = parent['students'] as List?;
      if (students == null) return 0;
      int sum = 0;
      for (var s in students) {
        if (s is Map && s.containsKey('recent_absences')) sum += (s['recent_absences'] as int?) ?? 0;
      }
      return sum;
    } catch (_) { return 0; }
  }

  int _countTodayLessonsForTeacher(Map<String, dynamic> teacher) {
    try {
      final classes = teacher['classes'] as List?;
      if (classes == null) return 0;
      int sum = 0;
      for (var c in classes) {
        if (c is Map && c.containsKey('today_count')) sum += (c['today_count'] as int?) ?? 0;
      }
      return sum;
    } catch (_) { return 0; }
  }

  int _countPendingMarksForTeacher(Map<String, dynamic> teacher) {
    try {
      return (teacher['pending_marks'] as int?) ?? 0;
    } catch (_) { return 0; }
  }

  // Vue Invité / Login (Guest Landing)
  Widget _buildGuestLanding() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Icone Hero
            Container(
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.school_rounded, size: 80, color: Colors.indigo),
            ),
            const SizedBox(height: 40),
            Text(
              "Bienvenue sur SchoolConnect",
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              "La plateforme tout-en-un pour la réussite scolaire. Connectez-vous pour accéder à vos données.",
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 50),

            // Bouton Login Moderne
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: () => Navigator.pushNamed(context, '/login'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  elevation: 10,
                  shadowColor: Colors.indigo.withOpacity(0.4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text("Se Connecter", style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.pushNamed(context, '/register'),
              child: Text("Créer un compte", style: GoogleFonts.poppins(color: Colors.indigo, fontWeight: FontWeight.w600)),
            )
          ],
        ),
      ),
    );
  }
}

// ---------- Widget Carte Moderne (Le Design "Rêvé") ----------

class _ModernMenuCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ModernMenuCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 130),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 15,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            // keep layout stable even with different subtitle lengths
            children: [
              // Icone dans un "Squircle" coloré
              Container(
                width: 50, height: 50,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: FaIcon(icon, color: color, size: 22),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 6),
              // subtitle flexible, clipped if too long
              Expanded(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey.shade500,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Small card showing two small stats (count + secondary)
class _RoleStatCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final int count;
  final int secondaryCount;

  const _RoleStatCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.count = 0,
    this.secondaryCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 130),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 12, offset: const Offset(0,6))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                  child: FaIcon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(count.toString(), style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text('${secondaryCount.toString()} recent', style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey)),
                  ],
                )
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Quick actions card for teachers
class _QuickActionsCard extends StatelessWidget {
  final VoidCallback onTakeAttendance;
  final VoidCallback onAddGrade;
  final VoidCallback onAnnouncement;

  const _QuickActionsCard({required this.onTakeAttendance, required this.onAddGrade, required this.onAnnouncement});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 150),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 12, offset: const Offset(0,6))]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.cyan.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                child: const FaIcon(FontAwesomeIcons.bolt, size: 18, color: Colors.cyan),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Actions rapides', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('Présences, notes, annonces', style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              )
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onTakeAttendance,
                  icon: const Icon(Icons.how_to_reg, size: 16),
                  label: Text('Présence', style: GoogleFonts.poppins(fontSize: 13)),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.cyan, elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onAddGrade,
                  icon: const Icon(Icons.edit_note, size: 16),
                  label: Text('Notes', style: GoogleFonts.poppins(fontSize: 13)),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.deepPurple, elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onAnnouncement,
              icon: const Icon(Icons.campaign, size: 16, color: Colors.indigo),
              label: Text('Publier annonce', style: GoogleFonts.poppins(fontSize: 13, color: Colors.indigo)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12), 
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: Colors.indigo.shade300),
              ),
            )
          )
        ],
      ),
    );
  }
}
