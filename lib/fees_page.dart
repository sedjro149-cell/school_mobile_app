// lib/pages/fees_page.dart
// Refonte complète UI/UX - Fees & Payments
import 'dart:convert';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';

class FeesPage extends StatefulWidget {
  const FeesPage({Key? key}) : super(key: key);

  @override
  State<FeesPage> createState() => _FeesPageState();
}

class _FeesPageState extends State<FeesPage> with TickerProviderStateMixin {
  final String baseApi = "${ApiConfig.apiUrl}";
  bool isLoading = true;
  String? error;
  List<Map<String, dynamic>> fees = [];
  List<Map<String, dynamic>> payments = [];
  List<Map<String, dynamic>> children = [];
  String? selectedStudentId;
  String search = '';
  int tabIndex = 0;
  late TabController _tabController;

  // Totals
  double totalExpected = 0.0;
  double totalPaid = 0.0;
  double totalRemaining = 0.0;

  // visual animation
  late AnimationController _animController;

  @override
  void initState() { 
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _animController = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchAll();
      _animController.forward();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _animController.dispose();
    super.dispose();
  }

  // ----------------- Auth helpers (conservés) -----------------
  Future<Map<String, String>> _authHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access');
    final headers = <String, String>{'Accept': 'application/json'};
    if (token != null && token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  Future<bool> _tryRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    final refresh = prefs.getString('refresh');
    if (refresh == null) return false;

    final List<String> tryPaths = [
      "$baseApi/token/refresh/",
      "$baseApi/auth/token/refresh/",
    ];

    for (final path in tryPaths) {
      try {
        final r = await http.post(Uri.parse(path),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'refresh': refresh}));
        if (r.statusCode == 200) {
          final Map<String, dynamic> body = jsonDecode(r.body) as Map<String, dynamic>;
          final newAccess = body['access'] ?? body['access_token'] ?? body['token'];
          if (newAccess != null) {
            await prefs.setString('access', newAccess.toString());
            if (body.containsKey('refresh')) await prefs.setString('refresh', body['refresh'].toString());
            return true;
          }
        }
      } catch (_) {}
    }
    return false;
  }

  Future<http.Response> _getWithAuth(String url) async {
    final h = await _authHeaders();
    final resp = await http.get(Uri.parse(url), headers: h);
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return resp;
      final h2 = await _authHeaders();
      return await http.get(Uri.parse(url), headers: h2);
    }
    return resp;
  }

  Future<http.Response> _postWithAuth(String url, Map<String, dynamic> body) async {
    final headers = await _authHeaders();
    headers['Content-Type'] = 'application/json';
    final r = await http.post(Uri.parse(url), headers: headers, body: jsonEncode(body));
    if (r.statusCode == 401 || r.statusCode == 403) {
      final refreshed = await _tryRefreshToken();
      if (!refreshed) return r;
      final h2 = await _authHeaders();
      h2['Content-Type'] = 'application/json';
      return await http.post(Uri.parse(url), headers: h2, body: jsonEncode(body));
    }
    return r;
  }

  Future<void> _handleAuthFailure() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access');
    await prefs.remove('refresh');
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (r) => false);
  }

  // ----------------- Fetch data -----------------
  Future<void> _fetchAll() async {
    if (!mounted) return;
    setState(() {
      isLoading = true;
      error = null;
    });

    try {
      final meResp = await _getWithAuth("$baseApi/core/me/");
      if (meResp.statusCode == 401 || meResp.statusCode == 403) {
        await _handleAuthFailure();
        return;
      }
      Map<String, dynamic>? me;
      if (meResp.statusCode == 200) me = (jsonDecode(meResp.body) as Map).cast<String, dynamic>();

      // children extraction
      if (me != null && me.containsKey('students')) {
        final List stu = me['students'] is List ? (me['students'] as List) : [];
        children = stu.map<Map<String, dynamic>>((e) {
          if (e is Map) return Map<String, dynamic>.from(e);
          return {'id': e.toString()};
        }).toList();
        if (selectedStudentId == null && children.isNotEmpty) selectedStudentId = _extractId(children.first);
      } else {
        children = [];
        if (me != null && me.containsKey('id') && (me.containsKey('school_class') || me.containsKey('parent') == false)) {
          selectedStudentId = me['id']?.toString();
        }
      }

      // fees
      String feesUrl = "$baseApi/fees/fees/";
      if (selectedStudentId != null) feesUrl += "?student=${Uri.encodeQueryComponent(selectedStudentId!)}";
      final feesResp = await _getWithAuth(feesUrl);
      if (feesResp.statusCode == 401 || feesResp.statusCode == 403) {
        await _handleAuthFailure();
        return;
      }
      List<Map<String, dynamic>> fetchedFees = [];
      if (feesResp.statusCode == 200) {
        final body = jsonDecode(feesResp.body);
        if (body is List) fetchedFees = body.map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
        else if (body is Map && body.containsKey('results')) fetchedFees = (body['results'] as List).map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
      }

      // payments
      String paymentsUrl = "$baseApi/fees/payments/";
      if (selectedStudentId != null) paymentsUrl += "?student=${Uri.encodeQueryComponent(selectedStudentId!)}";
      final payResp = await _getWithAuth(paymentsUrl);
      List<Map<String, dynamic>> fetchedPayments = [];
      if (payResp.statusCode == 200) {
        final body = jsonDecode(payResp.body);
        if (body is List) fetchedPayments = body.map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
        else if (body is Map && body.containsKey('results')) fetchedPayments = (body['results'] as List).map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
      }

      setState(() {
        fees = fetchedFees;
        payments = fetchedPayments;
        _recomputeTotals();
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = "Erreur réseau / API: $e";
        isLoading = false;
      });
    }
  }

  // ----------------- Helpers UI / Data -----------------
  Map<String, dynamic> _asMap(dynamic maybe) {
    if (maybe == null) return <String, dynamic>{};
    if (maybe is Map) {
      try {
        return Map<String, dynamic>.from(maybe);
      } catch (_) {
        final out = <String, dynamic>{};
        maybe.forEach((k, v) => out[k.toString()] = v);
        return out;
      }
    }
    return <String, dynamic>{};
  }

  String _extractId(Map<String, dynamic> m) {
    return (m['id'] ?? m['student_id'] ?? m['user']?['id'])?.toString() ?? '';
  }

  String _studentNameFrom(dynamic maybeStudent) {
    if (maybeStudent == null) return '— Élève';
    if (maybeStudent is String || maybeStudent is num) {
      final id = maybeStudent.toString();
      final found = children.firstWhere((c) {
        final cid = _extractId(c);
        return cid == id;
      }, orElse: () => {});
      if (found.isNotEmpty) {
        return _studentNameFrom(found);
      }
      return id;
    }
    if (maybeStudent is Map) {
      final m = _asMap(maybeStudent);
      final full = (m['full_name'] ?? m['fullName'] ?? m['name'])?.toString();
      if (full != null && full.trim().isNotEmpty) return full.trim();
      final f = (m['first_name'] ?? m['firstname'] ?? m['user']?['first_name'])?.toString() ?? '';
      final l = (m['last_name'] ?? m['lastname'] ?? m['user']?['last_name'])?.toString() ?? '';
      final combo = [f, l].where((s) => s.trim().isNotEmpty).join(' ').trim();
      if (combo.isNotEmpty) return combo;
      final uname = (m['username'] ?? m['user']?['username'])?.toString();
      if (uname != null && uname.isNotEmpty) return uname;
      final id = _extractId(m);
      if (id.isNotEmpty) return id;
    }
    return '— Élève';
  }

  String _studentLabelFromFee(Map<String, dynamic> fee) {
    final student = _asMap(fee['student'] ?? fee['student_info'] ?? fee['student_detail']);
    final full = _studentNameFrom(student.isNotEmpty ? student : fee['student']);
    return full;
  }

  String _dateStr(dynamic raw) {
    if (raw == null) return '-';
    try {
      final s = raw.toString();
      if (s.isEmpty) return '-';
      return s.split('T').first;
    } catch (_) {
      return raw.toString();
    }
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    final s = v.toString().replaceAll(',', '.').replaceAll(' ', '');
    return double.tryParse(s) ?? 0.0;
  }

  String _formatCurrency(double v) {
    final rounded = v.round();
    final s = rounded.abs().toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = s.length - 1; i >= 0; i--) {
      buffer.write(s[i]);
      count++;
      if (count % 3 == 0 && i != 0) buffer.write(' ');
    }
    final out = buffer.toString().split('').reversed.join();
    return (v < 0 ? '-' : '') + out + ' FCFA';
  }

  double feePaidAmount(dynamic feeId) {
    if (feeId == null) return 0.0;
    final fidStr = feeId.toString();
    double sum = 0.0;
    for (final p in payments) {
      dynamic pf = p['fee'];
      if (pf == null && p['fee_detail'] != null && p['fee_detail'] is Map) pf = p['fee_detail']['id'];
      if (pf != null && pf.toString() == fidStr) sum += _toDouble(p['amount']);
    }
    return sum;
  }

  void _recomputeTotals() {
    double exp = 0.0;
    for (final f in fees) exp += _toDouble(f['amount']);
    double paid = 0.0;
    for (final p in payments) paid += _toDouble(p['amount']);
    final remain = max(0.0, exp - paid);
    totalExpected = exp;
    totalPaid = paid;
    totalRemaining = remain;
  }

  // ----------------- Payment dialog (UX-friendly) -----------------
  Future<void> _showCreatePaymentDialog(Map<String, dynamic> fee) async {
    final feeId = fee['id'];
    final suggestedVal = _toDouble(fee['amount']) > 0 ? _toDouble(fee['amount']).toStringAsFixed(0) : '';
    final amountCtrl = TextEditingController(text: suggestedVal);
    final methodCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    bool sending = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(builder: (ctx2, setStateSheet) {
        return GestureDetector(
          onTap: () => FocusScope.of(ctx2).unfocus(),
          child: DraggableScrollableSheet(
            initialChildSize: 0.66,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder: (context, sc) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 12)],
              ),
              child: ListView(
                controller: sc,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)))),
                  const SizedBox(height: 12),
                  Text("Enregistrer un paiement", style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(fee['fee_type_name'] ?? fee['fee_type']?.toString() ?? '-', style: GoogleFonts.poppins(color: Colors.black54)),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: "Montant", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: methodCtrl,
                    decoration: InputDecoration(labelText: "Méthode (ex: Mobile Money)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: refCtrl,
                    decoration: InputDecoration(labelText: "Référence (optionnel)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: noteCtrl,
                    minLines: 1,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: "Note (optionnel)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    "Le paiement sera enregistré et marqué « En attente d'approbation » jusqu'à validation par l'administration. Tu devras avoir une page sécurisée pour le flow réel (ex: intégration MoMo/Orange/Stripe).",
                    style: GoogleFonts.poppins(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 20),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: sending ? null : () => Navigator.of(ctx2).pop(),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        child: Text("Annuler", style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: sending
                            ? null
                            : () async {
                                final amtRaw = amountCtrl.text.trim();
                                final amt = _toDouble(amtRaw);
                                if (amt <= 0) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Montant invalide", style: GoogleFonts.poppins())));
                                  return;
                                }
                                setStateSheet(() => sending = true);
                                final payload = {
                                  "fee": feeId,
                                  "amount": amt,
                                  "method": methodCtrl.text.trim(),
                                  "reference": refCtrl.text.trim(),
                                  "note": noteCtrl.text.trim(),
                                };
                                final resp = await _postWithAuth("$baseApi/fees/payments/", payload);
                                setStateSheet(() => sending = false);
                                if (resp.statusCode == 201 || resp.statusCode == 200) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Paiement enregistré — en attente d'approbation", style: GoogleFonts.poppins())));
                                  Navigator.of(ctx2).pop();
                                  await _fetchAll();
                                } else if (resp.statusCode == 401 || resp.statusCode == 403) {
                                  await _handleAuthFailure();
                                } else {
                                  String m = "Erreur ${resp.statusCode}";
                                  try {
                                    final dec = jsonDecode(resp.body);
                                    if (dec is Map && dec['detail'] != null) m = dec['detail'];
                                  } catch (_) {}
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m, style: GoogleFonts.poppins())));
                                }
                              },
                        style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), backgroundColor: Colors.teal),
                        child: sending ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text("Enregistrer", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Future<void> _showPaymentsForFee(Map<String, dynamic> fee) async {
    final fid = fee['id']?.toString();
    if (fid == null) return;
    try {
      final resp = await _getWithAuth("$baseApi/fees/payments/?fee=${Uri.encodeQueryComponent(fid)}");
      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body);
        List<Map<String, dynamic>> list = [];
        if (body is List) list = body.map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();
        else if (body is Map && body.containsKey('results')) list = (body['results'] as List).map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{}).toList();

        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text("Paiements (${list.length})", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
            content: SizedBox(
              width: double.maxFinite,
              child: list.isEmpty
                  ? Text("Aucun paiement enregistré.", style: GoogleFonts.poppins())
                  : Column(mainAxisSize: MainAxisSize.min, children: list.map((p) {
                      final amount = _toDouble(p['amount']);
                      final paidAt = _dateStr(p['paid_at']);
                      final method = p['method'] ?? '';
                      final reference = p['reference'] ?? '';
                      final validated = p['validated'] == true;
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(backgroundColor: Colors.teal.shade50, child: const Icon(Icons.payments, color: Colors.teal)),
                        title: Text("${_formatCurrency(amount)}", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                        subtitle: Text("$paidAt • $method ${reference != '' ? '• $reference' : ''}", style: GoogleFonts.poppins()),
                        trailing: validated ? Icon(Icons.check_circle, color: Colors.green) : Chip(label: Text("En attente", style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: Colors.orange.shade50),
                      );
                    }).toList()),
            ),
            actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text("Fermer"))],
          ),
        );
      } else if (resp.statusCode == 401 || resp.statusCode == 403) {
        await _handleAuthFailure();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Erreur ${resp.statusCode}", style: GoogleFonts.poppins())));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Erreur: $e", style: GoogleFonts.poppins())));
    }
  }

  // ----------------- Widgets (design) -----------------
  Widget _buildHeader() {
    final percent = totalExpected <= 0 ? 0.0 : (totalPaid / totalExpected).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Colors.indigo.shade600.withOpacity(0.95), Colors.indigo.shade400.withOpacity(0.95)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12)],
      ),
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("Frais & Paiements", style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text("Suivi clair, sécurisé et compréhensible", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13)),
            ])),
            IconButton(
              onPressed: _fetchAll,
              icon: const Icon(Icons.refresh, color: Colors.white),
              tooltip: "Rafraîchir",
            )
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text("Total dû", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 6),
                Text(_formatCurrency(totalExpected), style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              ]),
            ),
            SizedBox(
              width: 110,
              height: 110,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox(
                  width: 110,
                  height: 110,
                  child: CircularProgressIndicator(value: percent, strokeWidth: 10, color: percent >= 1 ? Colors.greenAccent : Colors.tealAccent),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Text("${(percent * 100).round()}%", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w800)),
                  Text("Payé", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12)),
                ])
              ]),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _buildStudentChips() {
    if (children.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: children.map((c) {
          final id = _extractId(c);
          final name = _studentNameFrom(c);
          final isSelected = id == selectedStudentId;
          final initials = _initialsFromName(name);
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              selectedColor: Colors.indigo.shade50,
              backgroundColor: Colors.white,
              elevation: isSelected ? 6 : 2,
              shadowColor: Colors.black.withOpacity(0.08),
              labelPadding: const EdgeInsets.symmetric(horizontal: 10),
              avatar: CircleAvatar(backgroundColor: isSelected ? Colors.indigo : Colors.grey.shade200, child: Text(initials, style: GoogleFonts.poppins(color: isSelected ? Colors.white : Colors.black87, fontWeight: FontWeight.w700))),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(color: isSelected ? Colors.indigo.shade900 : Colors.black87)),
              ),
              selected: isSelected,
              onSelected: (_) async {
                setState(() => selectedStudentId = id);
                await _fetchAll();
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  String _initialsFromName(String name) {
    final parts = name.split(' ').where((p) => p.trim().isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, min(2, parts.first.length)).toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  Widget _summaryCard() {
    final percent = totalExpected <= 0 ? 0.0 : (totalPaid / totalExpected).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8),
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text("Tableau de bord", style: GoogleFonts.poppins(fontSize: 13, color: Colors.black54, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(_formatCurrency(totalExpected), style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: percent, minHeight: 8, backgroundColor: Colors.grey.shade200, color: percent >= 1 ? Colors.green : Colors.indigo),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  Chip(label: Text("Encaisse: ${_formatCurrency(totalPaid)}", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)), backgroundColor: Colors.green.shade50),
                  Chip(label: Text("Reste: ${_formatCurrency(totalRemaining)}", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)), backgroundColor: Colors.orange.shade50),
                ])
              ]),
            ),
            const SizedBox(width: 12),
            Icon(Icons.account_balance_wallet, size: 44, color: Colors.indigo),
          ]),
        ),
      ),
    );
  }

  Widget _feeCard(Map<String, dynamic> f) {
    final studentLabel = _studentLabelFromFee(f);
    final feeType = f['fee_type_name'] ?? f['fee_type']?.toString() ?? '-';
    final total = _toDouble(f['amount']);
    final paid = feePaidAmount(f['id']);
    final remaining = max(0.0, total - paid);
    final paidPct = total <= 0 ? 0.0 : (paid / total).clamp(0.0, 1.0);
    final createdAt = _dateStr(f['created_at']);
    final isPaid = (f['paid'] == true) || remaining <= 0.0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(12)),
              child: Center(child: Text(feeType.toString().isNotEmpty ? feeType.toString()[0].toUpperCase() : 'F', style: GoogleFonts.poppins(fontWeight: FontWeight.w800, color: Colors.indigo))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(feeType.toString(), style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  _statusChip(isPaid),
                ]),
                const SizedBox(height: 6),
                Text(studentLabel, style: GoogleFonts.poppins(color: Colors.black54), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            )
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 12, runSpacing: 6, children: [
                  Text("Montant: ${_formatCurrency(total)}", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                  Text("Déjà: ${_formatCurrency(paid)}", style: GoogleFonts.poppins(color: Colors.green.shade700)),
                  if (remaining > 0) Text("Reste: ${_formatCurrency(remaining)}", style: GoogleFonts.poppins(color: Colors.orange.shade700)),
                ]),
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: paidPct, minHeight: 8, backgroundColor: Colors.grey.shade200, color: paidPct >= 1 ? Colors.green : Colors.indigo)),
              ]),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(createdAt, style: GoogleFonts.poppins(color: Colors.black45)),
              const SizedBox(height: 8),
              Row(children: [
                if (!isPaid)
                  ElevatedButton.icon(
                    onPressed: () => _showCreatePaymentDialog(f),
                    icon: const Icon(Icons.payment, size: 16),
                    label: Text("Payer", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _showPaymentsForFee(f),
                  icon: const Icon(Icons.receipt_long, size: 16),
                  label: Text("Voir", style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ])
            ]),
          ])
        ]),
      ),
    );
  }

  Widget _statusChip(bool paid) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: paid ? Colors.green.shade50 : Colors.orange.shade50, borderRadius: BorderRadius.circular(20)),
      child: Text(paid ? "PAYÉ" : "IMPAYÉ", style: GoogleFonts.poppins(color: paid ? Colors.green.shade800 : Colors.orange.shade800, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }

  Widget _paymentRow(Map<String, dynamic> p) {
    final fee = _asMap(p['fee_detail'] ?? p['fee'] ?? {});
    final student = _asMap(p['student'] ?? p['fee']?['student'] ?? {});
    final amount = _toDouble(p['amount']);
    final paidAt = _dateStr(p['paid_at']);
    final validated = p['validated'] == true;
    final studentName = _studentNameFrom(student.isNotEmpty ? student : p['student']);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          CircleAvatar(backgroundColor: Colors.teal.shade50, child: const Icon(Icons.payments, color: Colors.teal)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("${fee['fee_type_name'] ?? fee['fee_type']?.toString() ?? '-'} • $studentName", style: GoogleFonts.poppins(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text("${p['method'] ?? ''}${(p['method'] != null && p['reference'] != null && p['reference'] != '') ? ' • ' : ''}${p['reference'] ?? ''}", style: GoogleFonts.poppins(fontSize: 12, color: Colors.black54)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_formatCurrency(amount), style: GoogleFonts.poppins(fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            validated ? Row(children: [Icon(Icons.check_circle, color: Colors.green, size: 16), const SizedBox(width: 6), Text("Validé", style: GoogleFonts.poppins(color: Colors.green.shade700))]) : Chip(label: Text("En attente", style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: Colors.orange.shade50),
            const SizedBox(height: 6),
            Text(paidAt, style: GoogleFonts.poppins(fontSize: 11, color: Colors.black45)),
          ]),
        ]),
      ),
    );
  }

  // ----------------- Build -----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      body: Column(children: [
        _buildHeader(),
        // top controls
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Row(children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Rechercher (type, montant, référence, élève...)', filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                  onChanged: (v) => setState(() => search = v),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 6)]),
                child: IconButton(
                  onPressed: _fetchAll,
                  icon: const Icon(Icons.filter_list_outlined),
                ),
              )
            ]),
          ),
        ),

        // student chips
        _buildStudentChips(),

        // tabs
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: TabBar(
            controller: _tabController,
            onTap: (i) => setState(() => tabIndex = i),
            indicatorColor: Colors.indigo,
            labelColor: Colors.indigo,
            unselectedLabelColor: Colors.black54,
            tabs: [
              Tab(child: Text("Frais", style: GoogleFonts.poppins(fontWeight: FontWeight.w700))),
              Tab(child: Text("Paiements", style: GoogleFonts.poppins(fontWeight: FontWeight.w700))),
            ],
          ),
        ),

        // content
        Expanded(
          child: isLoading
              ? const Center(child: CircularProgressIndicator())
              : error != null
                  ? Center(child: Text(error!, style: GoogleFonts.poppins(color: Colors.red)))
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      child: tabIndex == 0 ? _buildFeesView() : _buildPaymentsView(),
                    ),
        ),
      ]),
    );
  }

  Widget _buildFeesView() {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final bool twoCols = width > 900;
      final filteredFees = fees.where((f) {
        if (search.trim().isEmpty) return true;
        final q = search.toLowerCase();
        final feeType = (f['fee_type_name'] ?? f['fee_type']?.toString() ?? '').toString().toLowerCase();
        final amount = (f['amount']?.toString() ?? '').toLowerCase();
        final student = _studentLabelFromFee(f).toLowerCase();
        return feeType.contains(q) || amount.contains(q) || student.contains(q);
      }).toList();

      if (twoCols) {
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _summaryCard()),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate((ctx, i) => _feeCard(filteredFees[i]), childCount: filteredFees.length),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.9),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        );
      } else {
        return RefreshIndicator(
          onRefresh: _fetchAll,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 20),
            physics: const BouncingScrollPhysics(),
            children: [
              _summaryCard(),
              const SizedBox(height: 8),
              ...filteredFees.map((f) => _feeCard(f)).toList(),
              const SizedBox(height: 32),
            ],
          ),
        );
      }
    });
  }

  Widget _buildPaymentsView() {
    final filtered = payments.where((p) {
      if (search.trim().isEmpty) return true;
      final q = search.toLowerCase();
      final method = (p['method'] ?? '').toString().toLowerCase();
      final ref = (p['reference'] ?? '').toString().toLowerCase();
      final student = _studentNameFrom(p['student'] ?? p['fee']?['student'] ?? {}).toLowerCase();
      return method.contains(q) || ref.contains(q) || student.contains(q);
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchAll,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 20),
        itemCount: filtered.length,
        itemBuilder: (ctx, i) => _paymentRow(filtered[i]),
      ),
    );
  }
}
