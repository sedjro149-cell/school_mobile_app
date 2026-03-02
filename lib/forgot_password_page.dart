// lib/core/page/forgot_password_page.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'config.dart'; // Adapte "ton_nom_app"


class ForgotPasswordPage extends StatelessWidget {
  const ForgotPasswordPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mot de passe oublié')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Mot de passe oublié', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Text(
                'Entrez votre email pour recevoir un lien de réinitialisation.',
                style: GoogleFonts.poppins(color: Colors.grey[700]),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextField(
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () {
                  // Placeholder: implémenter l'appel API de reset ici
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Lien de réinitialisation envoyé (placeholder)')),
                  );
                },
                child: const Text('Envoyer le lien'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
