import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart'; // Pour formater la date

// --- Modèle de Données ---
// Basé sur le modèle Django: id, title, content, image, author_name, created_at

class Announcement {
  final int id;
  final String title;
  final String content;
  final String? image; // L'URL de l'image (peut être null)
  final String authorName;
  final DateTime createdAt;

  Announcement({
    required this.id,
    required this.title,
    required this.content,
    this.image,
    required this.authorName,
    required this.createdAt,
  });

  factory Announcement.fromJson(Map<String, dynamic> json) {
    // Nettoyage de l'URL d'image (si c'est une chaîne vide)
    String? imageUrl = json['image'] as String?;
    if (imageUrl != null && imageUrl.isEmpty) {
      imageUrl = null;
    }

    // protection si created_at est null ou mal formaté
    DateTime created;
    final createdRaw = json['created_at'];
    if (createdRaw == null) {
      created = DateTime.now();
    } else {
      try {
        created = DateTime.parse(createdRaw.toString());
      } catch (_) {
        created = DateTime.now();
      }
    }

    return Announcement(
      id: (json['id'] is int) ? json['id'] as int : int.tryParse(json['id']?.toString() ?? '') ?? 0,
      title: json['title']?.toString() ?? 'Sans titre',
      content: json['content']?.toString() ?? 'Aucun contenu.',
      image: imageUrl,
      // Le backend doit retourner le nom complet de l'auteur (e.g., 'author_name' du serializer)
      authorName: json['author_name']?.toString() ?? 'Administration',
      createdAt: created,
    );
  }
}

// --- Page Principale ---

class AnnouncementListPage extends StatefulWidget {
  final String apiUrl;

  const AnnouncementListPage({Key? key, required this.apiUrl}) : super(key: key);

  @override
  State<AnnouncementListPage> createState() => _AnnouncementListPageState();
}

class _AnnouncementListPageState extends State<AnnouncementListPage> {
  bool isLoading = false;
  String? error;
  List<Announcement> announcements = [];
  final DateFormat _dateFormat = DateFormat('dd/MM/yyyy à HH:mm');

  @override
  void initState() {
    super.initState();
    _fetchAnnouncements();
  }

  // --- Logique API ---
  Future<void> _fetchAnnouncements() async {
    setState(() {
      isLoading = true;
      error = null;
      announcements = [];
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('access');

      // Point de terminaison : /academics/announcements/
      final uri = Uri.parse("${widget.apiUrl}/academics/announcements/");

      final response = await http.get(uri, headers: {
        'Content-Type': 'application/json',
        'Authorization': token != null && token.isNotEmpty ? 'Bearer $token' : '',
      });

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body) as List<dynamic>;

        setState(() {
          // Tri par date de création, du plus récent au plus ancien
          announcements = data
              .map((d) => Announcement.fromJson(d as Map<String, dynamic>))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          isLoading = false;
        });
      } else if (response.statusCode == 401) {
        setState(() {
          error = "Session expirée. Veuillez vous reconnecter.";
          isLoading = false;
        });
      } else {
        setState(() {
          error = "Erreur ${response.statusCode}: Impossible de récupérer les annonces.";
          isLoading = false;
        });
      }
    } catch (e) {
      // Pour une meilleure gestion des erreurs de connexion (e.g., pas d'internet)
      if (e is http.ClientException || e is FormatException) {
        error = "Problème de connexion ou réponse invalide du serveur.";
      } else {
        error = "Erreur inattendue : ${e.toString()}";
      }
      setState(() {
        isLoading = false;
      });
    }
  }

  // --- Widgets UI ---
  Widget _buildAnnouncementCard(Announcement announcement) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 4,
      shadowColor: Colors.blueGrey.shade50,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Image de l'annonce (Affichage conditionnel)
          if (announcement.image != null)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              child: Image.network(
                announcement.image!,
                fit: BoxFit.cover,
                height: 200,
                width: double.infinity,
                errorBuilder: (context, errorObj, stackTrace) => Container(
                  height: 150,
                  color: Colors.grey.shade200,
                  alignment: Alignment.center,
                  child: Text("Erreur de chargement de l'image 🖼️",
                      style: GoogleFonts.poppins(color: Colors.grey.shade500, fontSize: 12)),
                ),
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    height: 200,
                    color: Colors.grey.shade100,
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(),
                  );
                },
              ),
            ),

          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  announcement.title,
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.bold, fontSize: 18, color: Colors.indigo.shade700),
                ),
                const SizedBox(height: 8),
                Text(
                  announcement.content,
                  style: GoogleFonts.poppins(fontSize: 14, color: Colors.blueGrey[700]),
                ),
                const SizedBox(height: 16),

                // Footer (Auteur et Date)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "Par ${announcement.authorName}",
                      style: GoogleFonts.poppins(
                          fontSize: 12, fontStyle: FontStyle.italic, color: Colors.blueGrey[500]),
                    ),
                    Text(
                      _dateFormat.format(announcement.createdAt),
                      style: GoogleFonts.poppins(fontSize: 12, color: Colors.blueGrey[500]),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text("Mur des Annonces",
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: Colors.indigo.shade800)),
        backgroundColor: Colors.white,
        elevation: 1,
        centerTitle: true,
        iconTheme: IconThemeData(color: Colors.indigo.shade800),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator(color: Colors.indigo))
          : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text("🚨 $error",
                        textAlign: TextAlign.center, style: GoogleFonts.poppins(color: Colors.red)),
                  ),
                )
              : announcements.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.campaign, size: 60, color: Colors.grey.shade300),
                          const SizedBox(height: 10),
                          Text("Aucune annonce publiée pour le moment.",
                              style: GoogleFonts.poppins(color: Colors.grey.shade600)),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _fetchAnnouncements,
                      color: Colors.indigo,
                      child: ListView.builder(
                        padding: const EdgeInsets.only(top: 10, bottom: 40),
                        itemCount: announcements.length,
                        itemBuilder: (context, index) {
                          return _buildAnnouncementCard(announcements[index]);
                        },
                      ),
                    ),
    );
  }
}
