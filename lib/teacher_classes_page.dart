import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'config.dart'; // Adapte "ton_nom_app"


class TeacherClassesPage extends StatelessWidget {
  const TeacherClassesPage({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext c) {
    final args = ModalRoute.of(c)?.settings.arguments;
    return Scaffold(appBar: AppBar(title: const Text('Mes Classes')), body: Center(child: Text('Mes classes — args: ${args ?? "none"}', style: GoogleFonts.poppins())));
  }
}
