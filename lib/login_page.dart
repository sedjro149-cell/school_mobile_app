// lib/pages/login_page.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../config.dart';
import '../core/auth_service.dart';

class LoginPage extends StatefulWidget {
  final AuthService auth;
  const LoginPage({Key? key, required this.auth}) : super(key: key);

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _loading = false;
  bool _obscure = true;
  bool _remember = true;
  String? _error;

  late final AnimationController _animController;
  Timer? _debounceTimer;

  static const String _kRememberKey = 'login_remember_username';
  static const String _kSavedUsername = 'login_saved_username';

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _loadSavedUsername();

    // debug: montrer quelle baseUrl est utilisée au démarrage
    debugPrint('>>> ApiConfig.apiUrl (on init): ${ApiConfig.apiUrl}');

    // small delay to run the intro animation
    Future.delayed(const Duration(milliseconds: 80), () => _animController.forward());
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _animController.dispose();
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _loadSavedUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rem = prefs.getBool(_kRememberKey) ?? true;
      final saved = prefs.getString(_kSavedUsername) ?? '';
      if (mounted) {
        setState(() {
          _remember = rem;
          if (saved.isNotEmpty) _username.text = saved;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveRememberPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kRememberKey, _remember);
      if (_remember) {
        await prefs.setString(_kSavedUsername, _username.text.trim());
      } else {
        await prefs.remove(_kSavedUsername);
      }
    } catch (_) {}
  }

  void _setLoading(bool v) => setState(() {
        _loading = v;
        _error = null;
      });

  void _setError(String? e) => setState(() {
        _error = e;
      });

  Future<void> _submit() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 150), () async {
      final u = _username.text.trim();
      final p = _password.text;

      _setLoading(true);
      try {
        // debug: log utile pour vérifier l'URL + l'utilisateur tenté
        debugPrint('>>> Attempt login -> apiUrl: ${ApiConfig.apiUrl} username: $u');

        await widget.auth.login(username: u, password: p);
        await _saveRememberPreference();

        if (!mounted) return;
        Navigator.of(context).pushReplacementNamed('/home');
      } catch (err) {
        String message = 'Erreur lors de la connexion.';
        final emsg = err?.toString() ?? '';
        final lem = emsg.toLowerCase();
        if (emsg.contains('401') || lem.contains('invalid') || lem.contains('wrong') || lem.contains('credentials')) {
          message = 'Identifiants invalides.';
        } else if (lem.contains('connect') || lem.contains('socket') || lem.contains('network') || lem.contains('timeout')) {
          message = 'Impossible de contacter le serveur.';
        } else if (emsg.contains('Exception')) {
          message = emsg.replaceFirst('Exception: ', '');
        } else {
          message = emsg;
        }
        debugPrint('>>> Login error: $emsg');
        _setError(message);
      } finally {
        if (mounted) _setLoading(false);
      }
    });
  }

  Widget _hero(BuildContext context, double height) {
    final hero = Stack(
      children: [
        Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              colors: [Color(0xFFf4f9ff), Color(0xFFeef8ff)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 18, offset: const Offset(0, 8))],
          ),
        ),
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(18.0),
              child: SizedBox(
                width: height * 0.9,
                height: height * 0.9,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Icon(
                    Icons.school_rounded,
                    color: Colors.blue.shade100,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bienvenue', style: GoogleFonts.poppins(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.blue.shade900)),
                  const SizedBox(height: 6),
                  Text('Connectez-vous pour accéder aux notes et infos.', style: GoogleFonts.poppins(fontSize: 13, color: Colors.black54)),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return hero.animate(controller: _animController).fadeIn(duration: 600.ms).slideY(begin: 0.18, duration: 600.ms);
  }

  InputDecoration _inputDecoration(String label, {Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      suffixIcon: suffix,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final width = mq.size.width;
    final isWide = width > 800;
    final cardPadding = EdgeInsets.symmetric(horizontal: isWide ? 48 : 20, vertical: isWide ? 36 : 22);

    return Scaffold(
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFf6e6ff), Color(0xFFfbe7e6), Color(0xFFe6f6ff)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(vertical: 28, horizontal: isWide ? 36 : 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(flex: 5, child: _hero(context, 360)),
                          const SizedBox(width: 28),
                          Expanded(flex: 4, child: _buildForm(cardPadding)),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: 220, child: _hero(context, 220)),
                          const SizedBox(height: 18),
                          _buildForm(cardPadding),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(EdgeInsetsGeometry padding) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      child: Container(
        key: ValueKey(_loading.toString() + (_error ?? '')),
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Se connecter', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800))),
                    if (!_loading) IconButton(onPressed: () => _loadSavedUsername(), icon: const Icon(Icons.refresh)),
                  ],
                ),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerLeft, child: Text('Accédez aux informations de votre école', style: GoogleFonts.poppins(color: Colors.black54, fontSize: 12))),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _username,
                  focusNode: _usernameFocus,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  decoration: _inputDecoration('Nom d\'utilisateur'),
                  style: GoogleFonts.poppins(),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Nom d’utilisateur requis';
                    return null;
                  },
                  onFieldSubmitted: (_) => FocusScope.of(context).requestFocus(_passwordFocus),
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _password,
                  focusNode: _passwordFocus,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  decoration: _inputDecoration(
                    'Mot de passe',
                    suffix: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscure = !_obscure),
                      tooltip: _obscure ? 'Afficher' : 'Masquer',
                    ),
                  ),
                  style: GoogleFonts.poppins(),
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Mot de passe requis';
                    if (v.length < 4) return 'Trop court';
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Checkbox(
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v ?? true),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _remember = !_remember),
                        child: Text(
                          'Se souvenir de moi',
                          style: GoogleFonts.poppins(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pushNamed(context, '/forgot'),
                      child: Text('Oublié ?', style: GoogleFonts.poppins(fontSize: 13)),
                    ),
                  ],
                ),

                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, style: GoogleFonts.poppins(color: Colors.red.shade700))),
                  ]),
                ],

                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _loading ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: _loading
                            ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                                const SizedBox(width: 12),
                                Text('Connexion...', style: GoogleFonts.poppins()),
                              ])
                            : Text('Se connecter', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Pas encore de compte ?', style: GoogleFonts.poppins(fontSize: 13)),
                    TextButton(onPressed: () => Navigator.pushNamed(context, '/register'), child: Text('Inscription', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.04, duration: 450.ms);
  }
}
