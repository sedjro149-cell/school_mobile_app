// lib/main.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/auth_service.dart';
import 'config.dart';

// Tes imports de pages
import 'login_page.dart';
import 'home_page.dart';
import 'profile_page.dart';
import 'notes_page.dart';
import 'report_card_page.dart';
import 'timetable_page.dart';
import 'subjects_page.dart';
import 'class_info_page.dart';
import 'child_details_page.dart';
import 'fees_page.dart';
import 'teacher_classes_page.dart';
import 'register_page.dart';
import 'forgot_password_page.dart';
import 'notifications_page.dart';
import 'announcement_list_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final auth = AuthService();
  runApp(SchoolApp(auth: auth));
}

class SchoolApp extends StatelessWidget {
  final AuthService auth;
  const SchoolApp({Key? key, required this.auth}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'School App',
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        textTheme: GoogleFonts.poppinsTextTheme(Theme.of(context).textTheme),
      ),
      initialRoute: '/login',
      onGenerateRoute: (settings) {
        final args = settings.arguments as Map<String, dynamic>? ?? {};

        switch (settings.name) {
          case '/announcements':
            return MaterialPageRoute(
              builder: (_) => AnnouncementListPage(apiUrl: args['apiUrl'] ?? ApiConfig.apiUrl),
            );
          case '/login':
            return MaterialPageRoute(builder: (_) => LoginPage(auth: auth));
          case '/home':
            return MaterialPageRoute(builder: (_) => const HomePage());
          case '/profile':
            return MaterialPageRoute(builder: (_) => const ProfilePage());
          case '/notes':
            return MaterialPageRoute(builder: (_) => const NotesPage());
          case '/report_card':
            return MaterialPageRoute(
              builder: (_) => ReportCardPage(
                apiUrl: args['apiUrl'] ?? ApiConfig.apiUrl,
                studentId: args['studentId'] ?? '',
              ),
            );
          case '/timetable':
            return MaterialPageRoute(
              builder: (_) => TimetablePage(
                studentId: args['studentId'] ?? '',
                apiUrl: args['apiUrl'] ?? ApiConfig.apiUrl,
              ),
            );
          case '/subjects':
            return MaterialPageRoute(builder: (_) => const SubjectsPage());
          case '/class_info':
            return MaterialPageRoute(builder: (_) => const ClassInfoPage());
          case '/children':
            return MaterialPageRoute(builder: (_) => const ChildDetailsPage());
          case '/fees':
            return MaterialPageRoute(builder: (_) => const FeesPage());
          case '/teacher_classes':
            return MaterialPageRoute(builder: (_) => const TeacherClassesPage());
          case '/register':
            return MaterialPageRoute(builder: (_) => const RegisterPage());
          case '/forgot':
            return MaterialPageRoute(builder: (_) => const ForgotPasswordPage());
          case '/notifications':
            return MaterialPageRoute(builder: (_) => const NotificationsPage());
          default:
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: Center(child: Text('404'))),
            );
        }
      },
    );
  }
}