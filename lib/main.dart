import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = 'https://ghrutmazeuygkfmzjwtf.supabase.co';
const supabasePublishableKey = 'sb_publishable_UDVIAsB2DsrYDwWuyvXXwg_W7pnm_sb';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
  runApp(const GainFamilyApp());
}

class GainFamilyApp extends StatelessWidget {
  const GainFamilyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Gain Family',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFFF4F6FA),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF101B35), primary: const Color(0xFF101B35), secondary: const Color(0xFFF2BD55)),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF101B35), foregroundColor: Colors.white),
    ),
    home: const AuthGate(),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      initialData: AuthState(AuthChangeEvent.initialSession, client.auth.currentSession),
      builder: (context, snapshot) {
        if (client.auth.currentSession != null) return const GainHomePage();
        return const LoginPage();
      },
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final email = _email.text.trim().toLowerCase();
    final emailParts = email.split('@');
    final validEmail = emailParts.length == 2 &&
        emailParts.first.isNotEmpty &&
        emailParts.last.contains('.') &&
        !email.contains(' ');
    final phone = _register ? _normalizePhone(_phone.text) : null;
    if (!validEmail || _password.text.length < 6 ||
        (_register && (phone == null || !RegExp(r'^\\+[1-9][0-9]{7,14}
    setState(() { _busy = true; _error = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        final response = await Supabase.instance.client.functions.invoke(
          'gain-family-register',
          body: {'email': email, 'password': _password.text, 'phone_e164': phone},
        );
        if (response.status < 200 || response.status >= 300) {
          final body = response.data;
          final message = body is Map ? body['error']?.toString() : null;
          throw Exception(message ?? 'Pendaftaran gagal. Periksa data dan coba kembali.');
        }
        // The server creates the account with email_confirm=true. Sign in immediately.
        await auth.signInWithPassword(email: email, password: _password.text);
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() {
          if (message.contains('already registered') || message.contains('user already') || message.contains('email_exists')) {
            _error = 'Email sudah terdaftar. Silakan masuk atau pulihkan password.';
          } else if (message.contains('phone_already_used') || message.contains('duplicate key') || message.contains('users_phone_key')) {
            _error = 'Nomor HP sudah terdaftar. Gunakan nomor HP lain.';
          } else if (message.contains('rate limit') || message.contains('too many')) {
            _pendingEmail = email;
            _error = 'Terlalu banyak permintaan. Tunggu sebentar sebelum mencoba lagi.';
          } else {
            _error = e.message;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() { _email.dispose(); _password.dispose(); _phone.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _BrandMark(),
        const SizedBox(height: 18),
        const Text('GAIN FAMILY', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Color(0xFF101B35))),
        const Text('FOREX SIGNALS • XAUUSD', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, letterSpacing: 2, color: Color(0xFF788397))),
        const SizedBox(height: 34),
        Text(_register ? 'Buat akun' : 'Masuk ke akun', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder())),
        if (_register) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'No. Handphone',
              hintText: '08xxxxxxxxxx',
              prefixIcon: Icon(Icons.phone_android_outlined),
              border: OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF101B35), padding: const EdgeInsets.symmetric(vertical: 15)),
          child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(_register ? 'DAFTAR' : 'MASUK'),
        ),
        TextButton(onPressed: _busy ? null : () => setState(() { _register = !_register; _error = null; }), child: Text(_register ? 'Sudah punya akun? Masuk' : 'Belum punya akun? Daftar')),
        const SizedBox(height: 16),
        const Text('Jangan pernah berikan password trading Exness kepada siapa pun. Gain Family tidak melakukan transaksi pada akun trading Anda.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF788397), fontSize: 11, height: 1.5)),
      ]),
    ))),
  );
}


String? _normalizePhone(String input) {
  var digits = input.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.startsWith('+')) {
    digits = '+${digits.substring(1).replaceAll('+', '')}';
  } else {
    digits = digits.replaceAll('+', '');
    if (digits.startsWith('0')) {
      digits = '+62${digits.substring(1)}';
    } else if (digits.startsWith('62')) {
      digits = '+$digits';
    } else if (digits.startsWith('8')) {
      digits = '+62$digits';
    } else {
      return null;
    }
  }
  return RegExp(r'^\\+[1-9][0-9]{7,14}
  const GainHomePage({super.key});
  @override
  State<GainHomePage> createState() => _GainHomePageState();
}

class _GainHomePageState extends State<GainHomePage> {
  int _index = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _payload = {};
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_loading) _refresh();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('gain-family-api');
      if (response.status < 200 || response.status >= 300) throw Exception('Server mengembalikan status ${response.status}');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (mounted) setState(() { _payload = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'Belum dapat mengambil data server. Tarik untuk mencoba kembali.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _SignalsPage(payload: _payload, loading: _loading, error: _error, onRefresh: _refresh),
      _HistoryPage(payload: _payload, loading: _loading),
      _AccountPage(payload: _payload, onRefresh: _refresh),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          _BrandMark(),
          SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GAIN FAMILY', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            Text('FOREX SIGNALS', style: TextStyle(fontSize: 9, letterSpacing: 2, color: Color(0xFFD5DCEB))),
          ]),
        ]),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), tooltip: 'Perbarui'),
          IconButton(onPressed: () async => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout_rounded), tooltip: 'Keluar'),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart_rounded), label: 'Sinyal'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Riwayat'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'Akun'),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) => Container(
    width: 42, height: 42,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFFF7D98C), Color(0xFFE6A936)])),
    child: const Icon(Icons.candlestick_chart_rounded, color: Color(0xFF17213A), size: 26),
  );
}

class _SignalsPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  const _SignalsPage({required this.payload, required this.loading, required this.error, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final signals = (payload['signals'] as List? ?? []);
    final worker = Map<String, dynamic>.from(payload['worker'] as Map? ?? {});
    final allowed = payload['access_allowed'] == true;
    final state = member['access_state']?.toString() ?? 'pending';
    return RefreshIndicator(onRefresh: () async => onRefresh(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(colors: [Color(0xFF101B35), Color(0xFF24385F)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('PUSAT SINYAL', style: TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 11)),
            const SizedBox(height: 10),
            const Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('Gold / US Dollar • Exness', style: TextStyle(color: Color(0xFFD5DCEB))),
            const SizedBox(height: 14),
            Row(children: [
              Icon(worker['connection_state'] == 'connected' ? Icons.cloud_done : Icons.cloud_off, color: const Color(0xFFF2BD55), size: 17),
              const SizedBox(width: 7),
              Expanded(child: Text(_workerLabel(worker['connection_state']?.toString()), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12))),
            ]),
            const SizedBox(height: 5),
            Text('Tick terakhir: ${_dateTime(worker['last_tick_at'])}', style: const TextStyle(color: Color(0xFFD5DCEB), fontSize: 10)),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: const [
          Expanded(child: _InfoTile(label: 'BROKER', value: 'Exness')),
          SizedBox(width: 10),
          Expanded(child: _InfoTile(label: 'METODE', value: 'BBMA Oma Ally')),
        ]),
        const SizedBox(height: 20),
        if (error != null) _Notice(text: error!, icon: Icons.warning_amber_rounded),
        if (!loading && payload.isNotEmpty && !allowed)
          const _Notice(text: 'Masa akses Anda berakhir. Hubungi pengelola Gain Family untuk verifikasi IB, saldo, atau langganan.', icon: Icons.lock_outline),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Sinyal aktif', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          TextButton(onPressed: onRefresh, child: const Text('Perbarui')),
        ]),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator()))
        else if (!allowed) const _EmptyCard(message: 'Sinyal terkunci sampai akses anggota aktif.')
        else if (signals.isEmpty) const _EmptyCard(message: 'Belum ada sinyal aktif dari server. Aplikasi tidak menampilkan sinyal contoh atau harga simulasi.')
        else ...signals.map((item) => _SignalCard(data: Map<String, dynamic>.from(item as Map))),
        const SizedBox(height: 18),
        const Text('Timeframe analisis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(children: [
          Expanded(child: _TimeframeChip(value: 'H4', description: 'Arah utama')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'H1', description: 'Konfirmasi')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'M15', description: 'Area entry')),
        ]),
        const SizedBox(height: 18),
        const Text('Sinyal adalah informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.', style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45)),
        Text('Status akses: $state', style: const TextStyle(color: Color(0xFF9AA5B8), fontSize: 10)),
      ],
    ));
  }
}

String _workerLabel(String? state) {
  switch (state) {
    case 'connected': return 'Data pasar terhubung';
    case 'connecting': return 'Menghubungkan data pasar';
    case 'error': return 'Koneksi data pasar bermasalah';
    case 'disconnected': return 'Data pasar terputus';
    default: return 'Server sinyal belum dikonfigurasi';
  }
}

class _SignalCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SignalCard({required this.data});
  @override
  Widget build(BuildContext context) {
    final buy = data['direction'] == 'BUY';
    final color = buy ? const Color(0xFF16845B) : const Color(0xFFC44848);
    final tp = (data['take_profits'] as List? ?? []).join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)), child: Text(data['direction']?.toString() ?? '-', style: TextStyle(color: color, fontWeight: FontWeight.w900))),
          const SizedBox(width: 8),
          Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontWeight: FontWeight.w900)),
          const Spacer(),
          Text(data['timeframe']?.toString() ?? '-', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFF3D8), borderRadius: BorderRadius.circular(7)), child: const Text('LIVE EKSPERIMENTAL', style: TextStyle(color: Color(0xFF8A5B0A), fontWeight: FontWeight.w900, fontSize: 9))),
          Text(data['strategy_code']?.toString() ?? 'BBMA', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700, fontSize: 11)),
        ]),
        const SizedBox(height: 10),
        _PriceLine(label: 'Entry', value: data['entry_price']),
        _PriceLine(label: 'Stop Loss', value: data['stop_loss']),
        _PriceLine(label: 'TP1 • TP2 • TP3', value: tp.isEmpty ? '-' : tp),
        const SizedBox(height: 8),
        Text('Dibuat: ${_dateTime(data['generated_at'])}', style: const TextStyle(fontSize: 10, color: Color(0xFF8A93A3))),
        Text('Status: ${data['status'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Color(0xFF6D778A))),
      ]),
    );
  }
}

class _PriceLine extends StatelessWidget {
  final String label;
  final dynamic value;
  const _PriceLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))), Text(value?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))]),
  );
}

class _HistoryPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  const _HistoryPage({required this.payload, required this.loading});
  @override
  Widget build(BuildContext context) {
    final rows = (payload['history'] as List? ?? []);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Riwayat sinyal', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      if (loading) const Center(child: CircularProgressIndicator())
      else if (rows.isEmpty) const _EmptyCard(message: 'Riwayat sinyal akan tampil setelah server menghasilkan dan menutup sinyal.'),
      ...rows.map((item) {
        final row = Map<String, dynamic>.from(item as Map);
        return ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text('${row['symbol']} • ${row['direction']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${row['timeframe']} • ${row['status']}'),
          trailing: Text(row['entry_price']?.toString() ?? '-'),
        );
      }),
    ]);
  }
}

class _AccountPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final VoidCallback onRefresh;
  const _AccountPage({required this.payload, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Akun Gain Family', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      _AccountRow(title: 'Email', value: email, icon: Icons.email_outlined),
      _AccountRow(title: 'No. Handphone', value: Supabase.instance.client.auth.currentUser?.phone ?? '-', icon: Icons.phone_android_outlined),
      _AccountRow(title: 'Status keanggotaan', value: member['access_state']?.toString() ?? 'Belum diperiksa', icon: Icons.verified_user_outlined),
      _AccountRow(title: 'Afiliasi Exness', value: member['ib_verified'] == true ? 'Terverifikasi' : 'Belum diverifikasi', icon: Icons.link_rounded),
      _AccountRow(title: 'Saldo trading', value: member['balance_usd'] == null ? 'Belum diperiksa' : 'USD ${member['balance_usd']}', icon: Icons.account_balance_wallet_outlined),
      _AccountRow(title: 'Masa trial berakhir', value: _date(member['trial_ends_at']), icon: Icons.hourglass_bottom),
      _AccountRow(title: 'Langganan berakhir', value: _date(member['subscription_expires_at']), icon: Icons.workspace_premium_outlined),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.sync), label: const Text('Perbarui status akun')),
      const SizedBox(height: 12),
      const Text('Pemeriksaan IB, saldo akun trading minimum USD 10, masa uji coba 7 hari, dan langganan dilakukan di server. Jangan masukkan password trading Exness ke aplikasi.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5)),
    ]);
  }
}

String _dateTime(dynamic value) {
  if (value == null) return '-';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
}

String _date(dynamic value) {
  if (value == null) return 'Belum aktif';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

class _InfoTile extends StatelessWidget {
  final String label, value;
  const _InfoTile({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495), fontWeight: FontWeight.w800, letterSpacing: 1)),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
    ]),
  );
}

class _TimeframeChip extends StatelessWidget {
  final String value, description;
  const _TimeframeChip({required this.value, required this.description});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF17213A))),
      const SizedBox(height: 3),
      Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
    ]),
  );
}

class _EmptyCard extends StatelessWidget {
  final String message;
  const _EmptyCard({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      const Icon(Icons.sensors_off_rounded, size: 36, color: Color(0xFF9AA5B8)),
      const SizedBox(height: 10),
      const Text('Belum tersedia', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF6D778A), height: 1.45, fontSize: 12)),
    ]),
  );
}

class _Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  const _Notice({required this.text, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFFF5DF), borderRadius: BorderRadius.circular(12)),
    child: Row(children: [Icon(icon, color: const Color(0xFF9A6A1B)), const SizedBox(width: 8), Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.4)))]),
  );
}

class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String title, value;
  const _AccountRow({required this.icon, required this.title, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFFB78127)),
      const SizedBox(width: 12),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))),
    ]),
  );
}
).hasMatch(phone)))) {
      setState(() => _error = _register
          ? 'Periksa email, nomor HP (contoh 081234567890), dan password minimal 6 karakter.'
          : 'Periksa alamat email dan gunakan password minimal 6 karakter.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        final result = await auth.signUp(email: email, password: _password.text);
        if (result.user?.identities?.isEmpty ?? false) {
          if (mounted) setState(() {
            _register = false;
            _pendingEmail = null;
            _error = 'Email ini sudah terdaftar. Silakan masuk menggunakan password akun tersebut atau pulihkan password.';
          });
        } else if (result.session == null && result.user != null && mounted) {
          setState(() {
            _pendingEmail = email;
            _error = 'Pendaftaran diterima. Buka email verifikasi, lalu kembali ke aplikasi dan masuk.';
          });
        } else if (result.user == null && mounted) {
          setState(() => _error = 'Server belum mengembalikan data akun. Silakan coba kembali.');
        }
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() {
          if (message.contains('email not confirmed')) {
            _pendingEmail = email;
            _error = 'Email belum diverifikasi. Periksa kotak masuk/spam atau kirim ulang verifikasi.';
          } else if (message.contains('already registered') || message.contains('user already')) {
            _error = 'Email sudah terdaftar. Silakan masuk atau pulihkan password.';
          } else if (message.contains('rate limit') || message.contains('too many')) {
            _pendingEmail = email;
            _error = 'Terlalu banyak permintaan. Tunggu sebentar sebelum mencoba lagi.';
          } else {
            _error = e.message;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Tidak dapat menghubungi server. Periksa koneksi internet dan coba kembali.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendConfirmation() async {
    final email = _pendingEmail;
    if (email == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await Supabase.instance.client.auth.resend(type: OtpType.signup, email: email);
      if (mounted) setState(() => _error = 'Permintaan verifikasi dikirim ulang. Periksa kotak masuk dan folder spam.');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal mengirim ulang email. Periksa koneksi dan coba lagi nanti.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() { _email.dispose(); _password.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _BrandMark(),
        const SizedBox(height: 18),
        const Text('GAIN FAMILY', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Color(0xFF101B35))),
        const Text('FOREX SIGNALS • XAUUSD', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, letterSpacing: 2, color: Color(0xFF788397))),
        const SizedBox(height: 34),
        Text(_register ? 'Buat akun' : 'Masuk ke akun', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF101B35), padding: const EdgeInsets.symmetric(vertical: 15)),
          child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(_register ? 'DAFTAR' : 'MASUK'),
        ),
        TextButton(onPressed: _busy ? null : () => setState(() { _register = !_register; _error = null; }), child: Text(_register ? 'Sudah punya akun? Masuk' : 'Belum punya akun? Daftar')),
        if (_pendingEmail != null)
          TextButton.icon(
            onPressed: _busy ? null : _resendConfirmation,
            icon: const Icon(Icons.mark_email_unread_outlined),
            label: const Text('Kirim ulang verifikasi email'),
          ),
        const SizedBox(height: 16),
        const Text('Jangan pernah berikan password trading Exness kepada siapa pun. Gain Family tidak melakukan transaksi pada akun trading Anda.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF788397), fontSize: 11, height: 1.5)),
      ]),
    ))),
  );
}

class GainHomePage extends StatefulWidget {
  const GainHomePage({super.key});
  @override
  State<GainHomePage> createState() => _GainHomePageState();
}

class _GainHomePageState extends State<GainHomePage> {
  int _index = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _payload = {};
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_loading) _refresh();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('gain-family-api');
      if (response.status < 200 || response.status >= 300) throw Exception('Server mengembalikan status ${response.status}');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (mounted) setState(() { _payload = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'Belum dapat mengambil data server. Tarik untuk mencoba kembali.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _SignalsPage(payload: _payload, loading: _loading, error: _error, onRefresh: _refresh),
      _HistoryPage(payload: _payload, loading: _loading),
      _AccountPage(payload: _payload, onRefresh: _refresh),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          _BrandMark(),
          SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GAIN FAMILY', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            Text('FOREX SIGNALS', style: TextStyle(fontSize: 9, letterSpacing: 2, color: Color(0xFFD5DCEB))),
          ]),
        ]),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), tooltip: 'Perbarui'),
          IconButton(onPressed: () async => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout_rounded), tooltip: 'Keluar'),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart_rounded), label: 'Sinyal'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Riwayat'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'Akun'),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) => Container(
    width: 42, height: 42,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFFF7D98C), Color(0xFFE6A936)])),
    child: const Icon(Icons.candlestick_chart_rounded, color: Color(0xFF17213A), size: 26),
  );
}

class _SignalsPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  const _SignalsPage({required this.payload, required this.loading, required this.error, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final signals = (payload['signals'] as List? ?? []);
    final worker = Map<String, dynamic>.from(payload['worker'] as Map? ?? {});
    final allowed = payload['access_allowed'] == true;
    final state = member['access_state']?.toString() ?? 'pending';
    return RefreshIndicator(onRefresh: () async => onRefresh(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(colors: [Color(0xFF101B35), Color(0xFF24385F)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('PUSAT SINYAL', style: TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 11)),
            const SizedBox(height: 10),
            const Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('Gold / US Dollar • Exness', style: TextStyle(color: Color(0xFFD5DCEB))),
            const SizedBox(height: 14),
            Row(children: [
              Icon(worker['connection_state'] == 'connected' ? Icons.cloud_done : Icons.cloud_off, color: const Color(0xFFF2BD55), size: 17),
              const SizedBox(width: 7),
              Expanded(child: Text(_workerLabel(worker['connection_state']?.toString()), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12))),
            ]),
            const SizedBox(height: 5),
            Text('Tick terakhir: ${_dateTime(worker['last_tick_at'])}', style: const TextStyle(color: Color(0xFFD5DCEB), fontSize: 10)),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: const [
          Expanded(child: _InfoTile(label: 'BROKER', value: 'Exness')),
          SizedBox(width: 10),
          Expanded(child: _InfoTile(label: 'METODE', value: 'BBMA Oma Ally')),
        ]),
        const SizedBox(height: 20),
        if (error != null) _Notice(text: error!, icon: Icons.warning_amber_rounded),
        if (!loading && payload.isNotEmpty && !allowed)
          const _Notice(text: 'Masa akses Anda berakhir. Hubungi pengelola Gain Family untuk verifikasi IB, saldo, atau langganan.', icon: Icons.lock_outline),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Sinyal aktif', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          TextButton(onPressed: onRefresh, child: const Text('Perbarui')),
        ]),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator()))
        else if (!allowed) const _EmptyCard(message: 'Sinyal terkunci sampai akses anggota aktif.')
        else if (signals.isEmpty) const _EmptyCard(message: 'Belum ada sinyal aktif dari server. Aplikasi tidak menampilkan sinyal contoh atau harga simulasi.')
        else ...signals.map((item) => _SignalCard(data: Map<String, dynamic>.from(item as Map))),
        const SizedBox(height: 18),
        const Text('Timeframe analisis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(children: [
          Expanded(child: _TimeframeChip(value: 'H4', description: 'Arah utama')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'H1', description: 'Konfirmasi')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'M15', description: 'Area entry')),
        ]),
        const SizedBox(height: 18),
        const Text('Sinyal adalah informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.', style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45)),
        Text('Status akses: $state', style: const TextStyle(color: Color(0xFF9AA5B8), fontSize: 10)),
      ],
    ));
  }
}

String _workerLabel(String? state) {
  switch (state) {
    case 'connected': return 'Data pasar terhubung';
    case 'connecting': return 'Menghubungkan data pasar';
    case 'error': return 'Koneksi data pasar bermasalah';
    case 'disconnected': return 'Data pasar terputus';
    default: return 'Server sinyal belum dikonfigurasi';
  }
}

class _SignalCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SignalCard({required this.data});
  @override
  Widget build(BuildContext context) {
    final buy = data['direction'] == 'BUY';
    final color = buy ? const Color(0xFF16845B) : const Color(0xFFC44848);
    final tp = (data['take_profits'] as List? ?? []).join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)), child: Text(data['direction']?.toString() ?? '-', style: TextStyle(color: color, fontWeight: FontWeight.w900))),
          const SizedBox(width: 8),
          Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontWeight: FontWeight.w900)),
          const Spacer(),
          Text(data['timeframe']?.toString() ?? '-', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFF3D8), borderRadius: BorderRadius.circular(7)), child: const Text('LIVE EKSPERIMENTAL', style: TextStyle(color: Color(0xFF8A5B0A), fontWeight: FontWeight.w900, fontSize: 9))),
          Text(data['strategy_code']?.toString() ?? 'BBMA', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700, fontSize: 11)),
        ]),
        const SizedBox(height: 10),
        _PriceLine(label: 'Entry', value: data['entry_price']),
        _PriceLine(label: 'Stop Loss', value: data['stop_loss']),
        _PriceLine(label: 'TP1 • TP2 • TP3', value: tp.isEmpty ? '-' : tp),
        const SizedBox(height: 8),
        Text('Dibuat: ${_dateTime(data['generated_at'])}', style: const TextStyle(fontSize: 10, color: Color(0xFF8A93A3))),
        Text('Status: ${data['status'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Color(0xFF6D778A))),
      ]),
    );
  }
}

class _PriceLine extends StatelessWidget {
  final String label;
  final dynamic value;
  const _PriceLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))), Text(value?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))]),
  );
}

class _HistoryPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  const _HistoryPage({required this.payload, required this.loading});
  @override
  Widget build(BuildContext context) {
    final rows = (payload['history'] as List? ?? []);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Riwayat sinyal', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      if (loading) const Center(child: CircularProgressIndicator())
      else if (rows.isEmpty) const _EmptyCard(message: 'Riwayat sinyal akan tampil setelah server menghasilkan dan menutup sinyal.'),
      ...rows.map((item) {
        final row = Map<String, dynamic>.from(item as Map);
        return ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text('${row['symbol']} • ${row['direction']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${row['timeframe']} • ${row['status']}'),
          trailing: Text(row['entry_price']?.toString() ?? '-'),
        );
      }),
    ]);
  }
}

class _AccountPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final VoidCallback onRefresh;
  const _AccountPage({required this.payload, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Akun Gain Family', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      _AccountRow(title: 'Email', value: email, icon: Icons.email_outlined),
      _AccountRow(title: 'Status keanggotaan', value: member['access_state']?.toString() ?? 'Belum diperiksa', icon: Icons.verified_user_outlined),
      _AccountRow(title: 'Afiliasi Exness', value: member['ib_verified'] == true ? 'Terverifikasi' : 'Belum diverifikasi', icon: Icons.link_rounded),
      _AccountRow(title: 'Saldo trading', value: member['balance_usd'] == null ? 'Belum diperiksa' : 'USD ${member['balance_usd']}', icon: Icons.account_balance_wallet_outlined),
      _AccountRow(title: 'Masa trial berakhir', value: _date(member['trial_ends_at']), icon: Icons.hourglass_bottom),
      _AccountRow(title: 'Langganan berakhir', value: _date(member['subscription_expires_at']), icon: Icons.workspace_premium_outlined),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.sync), label: const Text('Perbarui status akun')),
      const SizedBox(height: 12),
      const Text('Pemeriksaan IB, saldo akun trading minimum USD 10, masa uji coba 7 hari, dan langganan dilakukan di server. Jangan masukkan password trading Exness ke aplikasi.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5)),
    ]);
  }
}

String _dateTime(dynamic value) {
  if (value == null) return '-';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
}

String _date(dynamic value) {
  if (value == null) return 'Belum aktif';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

class _InfoTile extends StatelessWidget {
  final String label, value;
  const _InfoTile({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495), fontWeight: FontWeight.w800, letterSpacing: 1)),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
    ]),
  );
}

class _TimeframeChip extends StatelessWidget {
  final String value, description;
  const _TimeframeChip({required this.value, required this.description});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF17213A))),
      const SizedBox(height: 3),
      Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
    ]),
  );
}

class _EmptyCard extends StatelessWidget {
  final String message;
  const _EmptyCard({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      const Icon(Icons.sensors_off_rounded, size: 36, color: Color(0xFF9AA5B8)),
      const SizedBox(height: 10),
      const Text('Belum tersedia', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF6D778A), height: 1.45, fontSize: 12)),
    ]),
  );
}

class _Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  const _Notice({required this.text, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFFF5DF), borderRadius: BorderRadius.circular(12)),
    child: Row(children: [Icon(icon, color: const Color(0xFF9A6A1B)), const SizedBox(width: 8), Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.4)))]),
  );
}

class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String title, value;
  const _AccountRow({required this.icon, required this.title, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFFB78127)),
      const SizedBox(width: 12),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))),
    ]),
  );
}
).hasMatch(digits) ? digits : null;
}

class GainHomePage extends StatefulWidget {
  const GainHomePage({super.key});
  @override
  State<GainHomePage> createState() => _GainHomePageState();
}

class _GainHomePageState extends State<GainHomePage> {
  int _index = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _payload = {};
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_loading) _refresh();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('gain-family-api');
      if (response.status < 200 || response.status >= 300) throw Exception('Server mengembalikan status ${response.status}');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (mounted) setState(() { _payload = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'Belum dapat mengambil data server. Tarik untuk mencoba kembali.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _SignalsPage(payload: _payload, loading: _loading, error: _error, onRefresh: _refresh),
      _HistoryPage(payload: _payload, loading: _loading),
      _AccountPage(payload: _payload, onRefresh: _refresh),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          _BrandMark(),
          SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GAIN FAMILY', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            Text('FOREX SIGNALS', style: TextStyle(fontSize: 9, letterSpacing: 2, color: Color(0xFFD5DCEB))),
          ]),
        ]),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), tooltip: 'Perbarui'),
          IconButton(onPressed: () async => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout_rounded), tooltip: 'Keluar'),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart_rounded), label: 'Sinyal'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Riwayat'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'Akun'),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) => Container(
    width: 42, height: 42,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFFF7D98C), Color(0xFFE6A936)])),
    child: const Icon(Icons.candlestick_chart_rounded, color: Color(0xFF17213A), size: 26),
  );
}

class _SignalsPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  const _SignalsPage({required this.payload, required this.loading, required this.error, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final signals = (payload['signals'] as List? ?? []);
    final worker = Map<String, dynamic>.from(payload['worker'] as Map? ?? {});
    final allowed = payload['access_allowed'] == true;
    final state = member['access_state']?.toString() ?? 'pending';
    return RefreshIndicator(onRefresh: () async => onRefresh(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(colors: [Color(0xFF101B35), Color(0xFF24385F)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('PUSAT SINYAL', style: TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 11)),
            const SizedBox(height: 10),
            const Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('Gold / US Dollar • Exness', style: TextStyle(color: Color(0xFFD5DCEB))),
            const SizedBox(height: 14),
            Row(children: [
              Icon(worker['connection_state'] == 'connected' ? Icons.cloud_done : Icons.cloud_off, color: const Color(0xFFF2BD55), size: 17),
              const SizedBox(width: 7),
              Expanded(child: Text(_workerLabel(worker['connection_state']?.toString()), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12))),
            ]),
            const SizedBox(height: 5),
            Text('Tick terakhir: ${_dateTime(worker['last_tick_at'])}', style: const TextStyle(color: Color(0xFFD5DCEB), fontSize: 10)),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: const [
          Expanded(child: _InfoTile(label: 'BROKER', value: 'Exness')),
          SizedBox(width: 10),
          Expanded(child: _InfoTile(label: 'METODE', value: 'BBMA Oma Ally')),
        ]),
        const SizedBox(height: 20),
        if (error != null) _Notice(text: error!, icon: Icons.warning_amber_rounded),
        if (!loading && payload.isNotEmpty && !allowed)
          const _Notice(text: 'Masa akses Anda berakhir. Hubungi pengelola Gain Family untuk verifikasi IB, saldo, atau langganan.', icon: Icons.lock_outline),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Sinyal aktif', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          TextButton(onPressed: onRefresh, child: const Text('Perbarui')),
        ]),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator()))
        else if (!allowed) const _EmptyCard(message: 'Sinyal terkunci sampai akses anggota aktif.')
        else if (signals.isEmpty) const _EmptyCard(message: 'Belum ada sinyal aktif dari server. Aplikasi tidak menampilkan sinyal contoh atau harga simulasi.')
        else ...signals.map((item) => _SignalCard(data: Map<String, dynamic>.from(item as Map))),
        const SizedBox(height: 18),
        const Text('Timeframe analisis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(children: [
          Expanded(child: _TimeframeChip(value: 'H4', description: 'Arah utama')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'H1', description: 'Konfirmasi')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'M15', description: 'Area entry')),
        ]),
        const SizedBox(height: 18),
        const Text('Sinyal adalah informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.', style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45)),
        Text('Status akses: $state', style: const TextStyle(color: Color(0xFF9AA5B8), fontSize: 10)),
      ],
    ));
  }
}

String _workerLabel(String? state) {
  switch (state) {
    case 'connected': return 'Data pasar terhubung';
    case 'connecting': return 'Menghubungkan data pasar';
    case 'error': return 'Koneksi data pasar bermasalah';
    case 'disconnected': return 'Data pasar terputus';
    default: return 'Server sinyal belum dikonfigurasi';
  }
}

class _SignalCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SignalCard({required this.data});
  @override
  Widget build(BuildContext context) {
    final buy = data['direction'] == 'BUY';
    final color = buy ? const Color(0xFF16845B) : const Color(0xFFC44848);
    final tp = (data['take_profits'] as List? ?? []).join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)), child: Text(data['direction']?.toString() ?? '-', style: TextStyle(color: color, fontWeight: FontWeight.w900))),
          const SizedBox(width: 8),
          Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontWeight: FontWeight.w900)),
          const Spacer(),
          Text(data['timeframe']?.toString() ?? '-', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFF3D8), borderRadius: BorderRadius.circular(7)), child: const Text('LIVE EKSPERIMENTAL', style: TextStyle(color: Color(0xFF8A5B0A), fontWeight: FontWeight.w900, fontSize: 9))),
          Text(data['strategy_code']?.toString() ?? 'BBMA', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700, fontSize: 11)),
        ]),
        const SizedBox(height: 10),
        _PriceLine(label: 'Entry', value: data['entry_price']),
        _PriceLine(label: 'Stop Loss', value: data['stop_loss']),
        _PriceLine(label: 'TP1 • TP2 • TP3', value: tp.isEmpty ? '-' : tp),
        const SizedBox(height: 8),
        Text('Dibuat: ${_dateTime(data['generated_at'])}', style: const TextStyle(fontSize: 10, color: Color(0xFF8A93A3))),
        Text('Status: ${data['status'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Color(0xFF6D778A))),
      ]),
    );
  }
}

class _PriceLine extends StatelessWidget {
  final String label;
  final dynamic value;
  const _PriceLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))), Text(value?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))]),
  );
}

class _HistoryPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  const _HistoryPage({required this.payload, required this.loading});
  @override
  Widget build(BuildContext context) {
    final rows = (payload['history'] as List? ?? []);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Riwayat sinyal', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      if (loading) const Center(child: CircularProgressIndicator())
      else if (rows.isEmpty) const _EmptyCard(message: 'Riwayat sinyal akan tampil setelah server menghasilkan dan menutup sinyal.'),
      ...rows.map((item) {
        final row = Map<String, dynamic>.from(item as Map);
        return ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text('${row['symbol']} • ${row['direction']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${row['timeframe']} • ${row['status']}'),
          trailing: Text(row['entry_price']?.toString() ?? '-'),
        );
      }),
    ]);
  }
}

class _AccountPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final VoidCallback onRefresh;
  const _AccountPage({required this.payload, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Akun Gain Family', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      _AccountRow(title: 'Email', value: email, icon: Icons.email_outlined),
      _AccountRow(title: 'No. Handphone', value: Supabase.instance.client.auth.currentUser?.phone ?? '-', icon: Icons.phone_android_outlined),
      _AccountRow(title: 'Status keanggotaan', value: member['access_state']?.toString() ?? 'Belum diperiksa', icon: Icons.verified_user_outlined),
      _AccountRow(title: 'Afiliasi Exness', value: member['ib_verified'] == true ? 'Terverifikasi' : 'Belum diverifikasi', icon: Icons.link_rounded),
      _AccountRow(title: 'Saldo trading', value: member['balance_usd'] == null ? 'Belum diperiksa' : 'USD ${member['balance_usd']}', icon: Icons.account_balance_wallet_outlined),
      _AccountRow(title: 'Masa trial berakhir', value: _date(member['trial_ends_at']), icon: Icons.hourglass_bottom),
      _AccountRow(title: 'Langganan berakhir', value: _date(member['subscription_expires_at']), icon: Icons.workspace_premium_outlined),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.sync), label: const Text('Perbarui status akun')),
      const SizedBox(height: 12),
      const Text('Pemeriksaan IB, saldo akun trading minimum USD 10, masa uji coba 7 hari, dan langganan dilakukan di server. Jangan masukkan password trading Exness ke aplikasi.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5)),
    ]);
  }
}

String _dateTime(dynamic value) {
  if (value == null) return '-';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
}

String _date(dynamic value) {
  if (value == null) return 'Belum aktif';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

class _InfoTile extends StatelessWidget {
  final String label, value;
  const _InfoTile({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495), fontWeight: FontWeight.w800, letterSpacing: 1)),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
    ]),
  );
}

class _TimeframeChip extends StatelessWidget {
  final String value, description;
  const _TimeframeChip({required this.value, required this.description});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF17213A))),
      const SizedBox(height: 3),
      Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
    ]),
  );
}

class _EmptyCard extends StatelessWidget {
  final String message;
  const _EmptyCard({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      const Icon(Icons.sensors_off_rounded, size: 36, color: Color(0xFF9AA5B8)),
      const SizedBox(height: 10),
      const Text('Belum tersedia', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF6D778A), height: 1.45, fontSize: 12)),
    ]),
  );
}

class _Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  const _Notice({required this.text, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFFF5DF), borderRadius: BorderRadius.circular(12)),
    child: Row(children: [Icon(icon, color: const Color(0xFF9A6A1B)), const SizedBox(width: 8), Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.4)))]),
  );
}

class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String title, value;
  const _AccountRow({required this.icon, required this.title, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFFB78127)),
      const SizedBox(width: 12),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))),
    ]),
  );
}
).hasMatch(phone)))) {
      setState(() => _error = _register
          ? 'Periksa email, nomor HP (contoh 081234567890), dan password minimal 6 karakter.'
          : 'Periksa alamat email dan gunakan password minimal 6 karakter.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        final result = await auth.signUp(email: email, password: _password.text);
        if (result.user?.identities?.isEmpty ?? false) {
          if (mounted) setState(() {
            _register = false;
            _pendingEmail = null;
            _error = 'Email ini sudah terdaftar. Silakan masuk menggunakan password akun tersebut atau pulihkan password.';
          });
        } else if (result.session == null && result.user != null && mounted) {
          setState(() {
            _pendingEmail = email;
            _error = 'Pendaftaran diterima. Buka email verifikasi, lalu kembali ke aplikasi dan masuk.';
          });
        } else if (result.user == null && mounted) {
          setState(() => _error = 'Server belum mengembalikan data akun. Silakan coba kembali.');
        }
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() {
          if (message.contains('email not confirmed')) {
            _pendingEmail = email;
            _error = 'Email belum diverifikasi. Periksa kotak masuk/spam atau kirim ulang verifikasi.';
          } else if (message.contains('already registered') || message.contains('user already')) {
            _error = 'Email sudah terdaftar. Silakan masuk atau pulihkan password.';
          } else if (message.contains('rate limit') || message.contains('too many')) {
            _pendingEmail = email;
            _error = 'Terlalu banyak permintaan. Tunggu sebentar sebelum mencoba lagi.';
          } else {
            _error = e.message;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Tidak dapat menghubungi server. Periksa koneksi internet dan coba kembali.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendConfirmation() async {
    final email = _pendingEmail;
    if (email == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await Supabase.instance.client.auth.resend(type: OtpType.signup, email: email);
      if (mounted) setState(() => _error = 'Permintaan verifikasi dikirim ulang. Periksa kotak masuk dan folder spam.');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal mengirim ulang email. Periksa koneksi dan coba lagi nanti.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() { _email.dispose(); _password.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _BrandMark(),
        const SizedBox(height: 18),
        const Text('GAIN FAMILY', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Color(0xFF101B35))),
        const Text('FOREX SIGNALS • XAUUSD', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, letterSpacing: 2, color: Color(0xFF788397))),
        const SizedBox(height: 34),
        Text(_register ? 'Buat akun' : 'Masuk ke akun', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF101B35), padding: const EdgeInsets.symmetric(vertical: 15)),
          child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(_register ? 'DAFTAR' : 'MASUK'),
        ),
        TextButton(onPressed: _busy ? null : () => setState(() { _register = !_register; _error = null; }), child: Text(_register ? 'Sudah punya akun? Masuk' : 'Belum punya akun? Daftar')),
        if (_pendingEmail != null)
          TextButton.icon(
            onPressed: _busy ? null : _resendConfirmation,
            icon: const Icon(Icons.mark_email_unread_outlined),
            label: const Text('Kirim ulang verifikasi email'),
          ),
        const SizedBox(height: 16),
        const Text('Jangan pernah berikan password trading Exness kepada siapa pun. Gain Family tidak melakukan transaksi pada akun trading Anda.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF788397), fontSize: 11, height: 1.5)),
      ]),
    ))),
  );
}

class GainHomePage extends StatefulWidget {
  const GainHomePage({super.key});
  @override
  State<GainHomePage> createState() => _GainHomePageState();
}

class _GainHomePageState extends State<GainHomePage> {
  int _index = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _payload = {};
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_loading) _refresh();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('gain-family-api');
      if (response.status < 200 || response.status >= 300) throw Exception('Server mengembalikan status ${response.status}');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (mounted) setState(() { _payload = data; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'Belum dapat mengambil data server. Tarik untuk mencoba kembali.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _SignalsPage(payload: _payload, loading: _loading, error: _error, onRefresh: _refresh),
      _HistoryPage(payload: _payload, loading: _loading),
      _AccountPage(payload: _payload, onRefresh: _refresh),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          _BrandMark(),
          SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GAIN FAMILY', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            Text('FOREX SIGNALS', style: TextStyle(fontSize: 9, letterSpacing: 2, color: Color(0xFFD5DCEB))),
          ]),
        ]),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), tooltip: 'Perbarui'),
          IconButton(onPressed: () async => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout_rounded), tooltip: 'Keluar'),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart_rounded), label: 'Sinyal'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Riwayat'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'Akun'),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override
  Widget build(BuildContext context) => Container(
    width: 42, height: 42,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFFF7D98C), Color(0xFFE6A936)])),
    child: const Icon(Icons.candlestick_chart_rounded, color: Color(0xFF17213A), size: 26),
  );
}

class _SignalsPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  const _SignalsPage({required this.payload, required this.loading, required this.error, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final signals = (payload['signals'] as List? ?? []);
    final worker = Map<String, dynamic>.from(payload['worker'] as Map? ?? {});
    final allowed = payload['access_allowed'] == true;
    final state = member['access_state']?.toString() ?? 'pending';
    return RefreshIndicator(onRefresh: () async => onRefresh(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(colors: [Color(0xFF101B35), Color(0xFF24385F)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('PUSAT SINYAL', style: TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 11)),
            const SizedBox(height: 10),
            const Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('Gold / US Dollar • Exness', style: TextStyle(color: Color(0xFFD5DCEB))),
            const SizedBox(height: 14),
            Row(children: [
              Icon(worker['connection_state'] == 'connected' ? Icons.cloud_done : Icons.cloud_off, color: const Color(0xFFF2BD55), size: 17),
              const SizedBox(width: 7),
              Expanded(child: Text(_workerLabel(worker['connection_state']?.toString()), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12))),
            ]),
            const SizedBox(height: 5),
            Text('Tick terakhir: ${_dateTime(worker['last_tick_at'])}', style: const TextStyle(color: Color(0xFFD5DCEB), fontSize: 10)),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: const [
          Expanded(child: _InfoTile(label: 'BROKER', value: 'Exness')),
          SizedBox(width: 10),
          Expanded(child: _InfoTile(label: 'METODE', value: 'BBMA Oma Ally')),
        ]),
        const SizedBox(height: 20),
        if (error != null) _Notice(text: error!, icon: Icons.warning_amber_rounded),
        if (!loading && payload.isNotEmpty && !allowed)
          const _Notice(text: 'Masa akses Anda berakhir. Hubungi pengelola Gain Family untuk verifikasi IB, saldo, atau langganan.', icon: Icons.lock_outline),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Sinyal aktif', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          TextButton(onPressed: onRefresh, child: const Text('Perbarui')),
        ]),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator()))
        else if (!allowed) const _EmptyCard(message: 'Sinyal terkunci sampai akses anggota aktif.')
        else if (signals.isEmpty) const _EmptyCard(message: 'Belum ada sinyal aktif dari server. Aplikasi tidak menampilkan sinyal contoh atau harga simulasi.')
        else ...signals.map((item) => _SignalCard(data: Map<String, dynamic>.from(item as Map))),
        const SizedBox(height: 18),
        const Text('Timeframe analisis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(children: [
          Expanded(child: _TimeframeChip(value: 'H4', description: 'Arah utama')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'H1', description: 'Konfirmasi')),
          SizedBox(width: 8),
          Expanded(child: _TimeframeChip(value: 'M15', description: 'Area entry')),
        ]),
        const SizedBox(height: 18),
        const Text('Sinyal adalah informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.', style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45)),
        Text('Status akses: $state', style: const TextStyle(color: Color(0xFF9AA5B8), fontSize: 10)),
      ],
    ));
  }
}

String _workerLabel(String? state) {
  switch (state) {
    case 'connected': return 'Data pasar terhubung';
    case 'connecting': return 'Menghubungkan data pasar';
    case 'error': return 'Koneksi data pasar bermasalah';
    case 'disconnected': return 'Data pasar terputus';
    default: return 'Server sinyal belum dikonfigurasi';
  }
}

class _SignalCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SignalCard({required this.data});
  @override
  Widget build(BuildContext context) {
    final buy = data['direction'] == 'BUY';
    final color = buy ? const Color(0xFF16845B) : const Color(0xFFC44848);
    final tp = (data['take_profits'] as List? ?? []).join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)), child: Text(data['direction']?.toString() ?? '-', style: TextStyle(color: color, fontWeight: FontWeight.w900))),
          const SizedBox(width: 8),
          Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontWeight: FontWeight.w900)),
          const Spacer(),
          Text(data['timeframe']?.toString() ?? '-', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFF3D8), borderRadius: BorderRadius.circular(7)), child: const Text('LIVE EKSPERIMENTAL', style: TextStyle(color: Color(0xFF8A5B0A), fontWeight: FontWeight.w900, fontSize: 9))),
          Text(data['strategy_code']?.toString() ?? 'BBMA', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700, fontSize: 11)),
        ]),
        const SizedBox(height: 10),
        _PriceLine(label: 'Entry', value: data['entry_price']),
        _PriceLine(label: 'Stop Loss', value: data['stop_loss']),
        _PriceLine(label: 'TP1 • TP2 • TP3', value: tp.isEmpty ? '-' : tp),
        const SizedBox(height: 8),
        Text('Dibuat: ${_dateTime(data['generated_at'])}', style: const TextStyle(fontSize: 10, color: Color(0xFF8A93A3))),
        Text('Status: ${data['status'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Color(0xFF6D778A))),
      ]),
    );
  }
}

class _PriceLine extends StatelessWidget {
  final String label;
  final dynamic value;
  const _PriceLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))), Text(value?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))]),
  );
}

class _HistoryPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  const _HistoryPage({required this.payload, required this.loading});
  @override
  Widget build(BuildContext context) {
    final rows = (payload['history'] as List? ?? []);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Riwayat sinyal', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      if (loading) const Center(child: CircularProgressIndicator())
      else if (rows.isEmpty) const _EmptyCard(message: 'Riwayat sinyal akan tampil setelah server menghasilkan dan menutup sinyal.'),
      ...rows.map((item) {
        final row = Map<String, dynamic>.from(item as Map);
        return ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text('${row['symbol']} • ${row['direction']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${row['timeframe']} • ${row['status']}'),
          trailing: Text(row['entry_price']?.toString() ?? '-'),
        );
      }),
    ]);
  }
}

class _AccountPage extends StatelessWidget {
  final Map<String, dynamic> payload;
  final VoidCallback onRefresh;
  const _AccountPage({required this.payload, required this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(payload['member'] as Map? ?? {});
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Akun Gain Family', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      _AccountRow(title: 'Email', value: email, icon: Icons.email_outlined),
      _AccountRow(title: 'Status keanggotaan', value: member['access_state']?.toString() ?? 'Belum diperiksa', icon: Icons.verified_user_outlined),
      _AccountRow(title: 'Afiliasi Exness', value: member['ib_verified'] == true ? 'Terverifikasi' : 'Belum diverifikasi', icon: Icons.link_rounded),
      _AccountRow(title: 'Saldo trading', value: member['balance_usd'] == null ? 'Belum diperiksa' : 'USD ${member['balance_usd']}', icon: Icons.account_balance_wallet_outlined),
      _AccountRow(title: 'Masa trial berakhir', value: _date(member['trial_ends_at']), icon: Icons.hourglass_bottom),
      _AccountRow(title: 'Langganan berakhir', value: _date(member['subscription_expires_at']), icon: Icons.workspace_premium_outlined),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.sync), label: const Text('Perbarui status akun')),
      const SizedBox(height: 12),
      const Text('Pemeriksaan IB, saldo akun trading minimum USD 10, masa uji coba 7 hari, dan langganan dilakukan di server. Jangan masukkan password trading Exness ke aplikasi.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5)),
    ]);
  }
}

String _dateTime(dynamic value) {
  if (value == null) return '-';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
}

String _date(dynamic value) {
  if (value == null) return 'Belum aktif';
  final parsed = DateTime.tryParse(value.toString())?.toLocal();
  if (parsed == null) return '-';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

class _InfoTile extends StatelessWidget {
  final String label, value;
  const _InfoTile({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495), fontWeight: FontWeight.w800, letterSpacing: 1)),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
    ]),
  );
}

class _TimeframeChip extends StatelessWidget {
  final String value, description;
  const _TimeframeChip({required this.value, required this.description});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF17213A))),
      const SizedBox(height: 3),
      Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
    ]),
  );
}

class _EmptyCard extends StatelessWidget {
  final String message;
  const _EmptyCard({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(children: [
      const Icon(Icons.sensors_off_rounded, size: 36, color: Color(0xFF9AA5B8)),
      const SizedBox(height: 10),
      const Text('Belum tersedia', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF6D778A), height: 1.45, fontSize: 12)),
    ]),
  );
}

class _Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  const _Notice({required this.text, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFFF5DF), borderRadius: BorderRadius.circular(12)),
    child: Row(children: [Icon(icon, color: const Color(0xFF9A6A1B)), const SizedBox(width: 8), Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.4)))]),
  );
}

class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String title, value;
  const _AccountRow({required this.icon, required this.title, required this.value});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFFB78127)),
      const SizedBox(width: 12),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))),
    ]),
  );
}
