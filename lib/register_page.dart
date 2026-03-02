import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'config.dart'; // Adapte "ton_nom_app"


class RegisterPage extends StatelessWidget {
  const RegisterPage({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext c) {
    return Scaffold(appBar: AppBar(title: const Text('Inscription')), body: Center(child: Text('Page d\'inscription (placeholder)', style: GoogleFonts.poppins())));
  }
}
