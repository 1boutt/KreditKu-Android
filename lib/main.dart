import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const supabaseUrl = 'https://ghrutmazeuygkfmzjwtf.supabase.co';
const supabasePublishableKey = 'sb_publishable_UDVIAsB2DsrYDwWuyvXXwg_W7pnm_sb';
const supabaseAnonJwt = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImdocnV0bWF6ZXV5Z2tmbXpqd3RmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwMjI0MzgsImV4cCI6MjExMTU5ODQzOH0.SSmbgyeFav_LA8xGKkwaUvZkggMPHOyL1puAjECo1iM';

final ValueNotifier<String> _appLanguage = ValueNotifier<String>('IND');
String _tx(String id) {
 if (_appLanguage.value == 'IND') return id;
 const en = <String,String>{'Sinyal':'Signals','Riwayat':'History','Akun':'Account','Perbarui':'Refresh','Keluar':'Sign out','PUSAT SINYAL':'SIGNAL CENTER','STATISTIK SINYAL LIVE':'LIVE SIGNAL STATISTICS','TOTAL SINYAL':'TOTAL SIGNALS','PROFIT (PIP)':'PROFIT (PIPS)','LOSS (PIP)':'LOSS (PIPS)','NETT PROFIT (PIP)':'NET PROFIT (PIPS)','PROFIT HARGA (%)':'PRICE PROFIT (%)','Riwayat sinyal GFC':'GFC signal history','Akun Gain Family':'Gain Family Account','Email aplikasi':'App email','No. Handphone':'Phone number','Status akses':'Access status','Status akses sinyal':'Free signal access status','Rentang saldo akun':'Account balance range','Laporan terakhir':'Last report','Masa trial berakhir':'Trial ends','Langganan berakhir':'Subscription ends','Belum memiliki akun Exness? Daftar melalui salah satu tautan resmi Gain Family berikut. Untuk akses sinyal secara gratis.':'Don’t have an Exness account? Register using one of the official Gain Family links below. For free signal access.','Daftar Exness (Web)':'Register Exness (Web)','Daftar Exness (Mobile)':'Register Exness (Mobile)','Verifikasi sinyal gratis':'Verify free signals','Email akun Exness':'Exness account email','Perbarui status akun':'Refresh account status','Ketuk setiap sinyal untuk membuka rincian.':'Tap any signal to view details.','Lihat seluruh riwayat sinyal':'View all signal history','Belum ada riwayat sinyal pada periode ini.':'No signal history for this period.','Minggu ini':'This week','Bulan ini':'This month','Pilih periode':'Choose period','BROKER':'BROKER','METODE':'METHOD','Sinyal XAUUSD':'XAUUSD Signals','LEVEL HARGA':'PRICE LEVELS','INFORMASI SINYAL':'SIGNAL INFORMATION','Entry referensi':'Reference entry','Stop Loss':'Stop Loss','Waktu candle sinyal':'Signal candle time','Entry eksekusi forward test':'Forward-test execution entry','Waktu entry eksekusi':'Execution entry time','Harga keluar':'Exit price','Alasan keluar':'Exit reason','Hasil evaluasi (R)':'Evaluation result (R)','TP1 tercapai':'TP1 reached','TP2 tercapai':'TP2 reached','TP3 tercapai':'TP3 reached','CANDLE PEMBENTUK SINYAL':'SIGNAL-FORMING CANDLE','KONFIRMASI GFC H1':'GFC H1 CONFIRMATION','Close H1 hari sebelumnya':'Previous day H1 close','Open H1 pertama':'First H1 open','Close H1 pertama':'First H1 close','Close H1 kedua':'Second H1 close','Open H1 ketiga / Entry':'Third H1 open / Entry','Ukuran pip':'Pip size','Target TP':'TP targets','Sinyal dibuat':'Signal created','Sinyal diperbarui':'Signal updated','Sinyal ditutup':'Signal closed','Timeframe':'Timeframe','Hasil pip':'Pip result','Waktu dibuat':'Created at','Waktu diperbarui':'Updated at','Waktu ditutup':'Closed at','Entry':'Entry','Status':'Status','Metode':'Method','Setup zona':'Zone setup','Risiko harga':'Price risk','Konfluensi H1/H4':'H1/H4 confluence','Versi mesin':'Engine version','BELUM ADA':'NOT AVAILABLE','AKTIF':'ACTIVE','TP1 TERCAPAI':'TP1 REACHED','TP2 TERCAPAI':'TP2 REACHED','TP3 SELESAI':'TP3 COMPLETED','STOP LOSS':'STOP LOSS','DIBATALKAN':'CANCELLED','DITUTUP':'CLOSED'};
 return en[id] ?? id;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
  runApp(const GainFamilyApp());
}

class GainFamilyApp extends StatelessWidget {
  const GainFamilyApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(valueListenable: _appLanguage, builder: (context, language, _) => MaterialApp(
    title: 'Gain Family',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFFF4F6FA),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF101B35), primary: const Color(0xFF101B35), secondary: const Color(0xFFF2BD55)),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF101B35), foregroundColor: Colors.white),
    ),
    home: const AuthGate(),
  ));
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
        (_register && phone == null)) {
      setState(() => _error = _register
          ? 'Periksa email, nomor HP (contoh 081234567890), dan password minimal 6 karakter.'
          : 'Periksa alamat email dan gunakan password minimal 6 karakter.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        final response = await Supabase.instance.client.functions.invoke(
          'gain-family-register',
          body: {'email': email, 'password': _password.text, 'phone_e164': phone},
          headers: {'Authorization': 'Bearer $supabaseAnonJwt'},
        );
        if (response.status < 200 || response.status >= 300) {
          final body = response.data;
          final message = body is Map ? body['error']?.toString() : null;
          throw Exception(message ?? 'Pendaftaran gagal. Periksa data dan coba kembali.');
        }
      }
      await auth.signInWithPassword(email: email, password: _password.text);
    } on FunctionException catch (e) {
      if (mounted) {
        final details = e.details;
        final message = details is Map ? details['error']?.toString() : null;
        setState(() => _error = message ?? 'Pendaftaran gagal (HTTP ${e.status}). Coba kembali.');
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() {
          if (message.contains('already registered') ||
              message.contains('user already') ||
              message.contains('email_exists')) {
            _error = 'Email sudah terdaftar. Silakan masuk atau pulihkan password.';
          } else if (message.contains('phone_already_used') ||
              message.contains('duplicate key') ||
              message.contains('users_phone_key')) {
            _error = 'Nomor HP sudah terdaftar. Gunakan nomor HP lain.';
          } else if (message.contains('rate limit') || message.contains('too many')) {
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
  void dispose() {
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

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
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(digits) ? digits : null;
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
      if (mounted && !_loading) _refresh(showLoading: false);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool showLoading = true}) async {
    if (showLoading) setState(() { _loading = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'gain-family-api',
        method: HttpMethod.get,
      );
      if (response.status < 200 || response.status >= 300) throw Exception('Server mengembalikan status ${response.status}');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (mounted) setState(() { _payload = data; _loading = false; _error = null; });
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
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), tooltip: _tx('Perbarui')),
          PopupMenuButton<String>(tooltip: 'Language / Bahasa', icon: const Icon(Icons.translate_rounded), onSelected: (value) => _appLanguage.value = value, itemBuilder: (context) => const [PopupMenuItem(value: 'IND', child: Text('🇮🇩 IND')), PopupMenuItem(value: 'ENG', child: Text('🇬🇧 ENG'))]),
          IconButton(onPressed: () async => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout_rounded), tooltip: _tx('Keluar')),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.show_chart_rounded), label: _tx('Sinyal')),
          NavigationDestination(icon: const Icon(Icons.history_rounded), label: _tx('Riwayat')),
          NavigationDestination(icon: const Icon(Icons.person_outline_rounded), label: _tx('Akun')),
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
    // Halaman Sinyal hanya menampilkan posisi yang masih aktif.
    // Semua status terminal tetap tersedia pada payload history.
    final signals = (payload['signals'] as List? ?? []).where((item) {
      final status = (item is Map ? item['status'] : null)?.toString().trim().toLowerCase();
      return status == 'active' || status == 'open' || status == 'pending' || status == 'running';
    }).toList();
    final worker = Map<String, dynamic>.from(payload['worker'] as Map? ?? {});
    final config = Map<String, dynamic>.from(payload['config'] as Map? ?? {});
    final allowed = payload['access_allowed'] == true;
    final state = member['access_state']?.toString() ?? 'pending';
    return Column(children: [
      Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [Color(0xFF101B35), Color(0xFF24385F)])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_tx('PUSAT SINYAL'), style: const TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.1, fontSize: 9)),
          const SizedBox(height: 10),
          const Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
          const Text('Gold / US Dollar', style: TextStyle(color: Color(0xFFD5DCEB))),
          const SizedBox(height: 14),
          Row(children: [
            Icon(_workerIsLive(worker, config) ? Icons.cloud_done : Icons.cloud_off, color: const Color(0xFFF2BD55), size: 17),
            const SizedBox(width: 7),
            Expanded(child: Text(_workerLabel(worker['connection_state']?.toString(), worker['last_tick_at'], config), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12))),
          ]),
          const SizedBox(height: 5),
          Text('Harga terakhir: ${_price(worker['last_mid'])}  •  Bid ${_price(worker['last_bid'])} / Ask ${_price(worker['last_ask'])}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          Text('Tick terakhir: ${_dateTime(worker['last_tick_at'])}', style: const TextStyle(color: Color(0xFFD5DCEB), fontSize: 10)),
        ]),
      ),
      Expanded(child: RefreshIndicator(onRefresh: () async => onRefresh(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        _MarketChartCard(config: Map<String, dynamic>.from(payload['config'] as Map? ?? {})),
        const SizedBox(height: 14),
        const SizedBox(height: 20),
        if (error != null) _Notice(text: error!, icon: Icons.warning_amber_rounded),
        if (!loading && payload.isNotEmpty && !allowed)
          _Notice(text: _accessMessage(member), icon: Icons.lock_outline),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(_tx('Sinyal XAUUSD'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          TextButton(onPressed: onRefresh, child: const Text('Perbarui')),
        ]),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator()))
        else if (signals.isEmpty) const _EmptyCard(message: 'Data sinyal belum tersedia. Perbarui kembali setelah data harga dimuat.')
        else ...signals.map((item) => _SignalCard(data: Map<String, dynamic>.from(item as Map))),
        const SizedBox(height: 18),
        Text(_tx('Timeframe sinyal'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(children: [
          Expanded(child: _TimeframeChip(value: 'H1', description: 'GFC')),
        ]),
        const SizedBox(height: 18),
        const Text('Sinyal adalah informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.', style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45)),
        Text('Status akses: $state', style: const TextStyle(color: Color(0xFF9AA5B8), fontSize: 10)),
      ],
    ))),
    ]);
  }
}

String _accessMessage(Map<String, dynamic> member) {
  switch (member['access_state']?.toString()) {
    case 'ib_required': return 'Akses sinyal terkunci. Hubungkan email akun Exness yang berada di bawah IB Gain Family melalui menu Akun.';
    case 'balance_check_pending': return 'Afiliasi IB ditemukan. Akses sinyal menunggu laporan saldo Exness.';
    case 'balance_required': return 'Afiliasi IB terdeteksi, tetapi rentang saldo akun belum mencapai minimal USD 50 untuk akses tanpa batas.';
    case 'expired': return 'Masa trial atau langganan telah berakhir. Periksa status akun Anda.';
    case 'blocked': return 'Akses akun sedang dibatasi. Hubungi pengelola Gain Family.';
    default: return 'Akses sinyal terkunci sampai afiliasi IB dan saldo akun Exness berhasil diverifikasi.';
  }
}

bool _workerIsLive(Map<String, dynamic> worker, Map<String, dynamic> config) {
  final state = worker['connection_state']?.toString().toLowerCase();
  final rawTick = worker['last_tick_at']?.toString();
  final tick = rawTick == null ? null : DateTime.tryParse(rawTick)?.toUtc();
  if (state != 'connected' || tick == null) return false;
  final age = DateTime.now().toUtc().difference(tick).inSeconds;
  final maxAge = int.tryParse(config['feed_live_max_age_seconds']?.toString() ?? '') ?? 90;
  return age >= 0 && age <= maxAge;
}

String _workerLabel(String? state, dynamic rawTick, Map<String, dynamic> config) {
  final tick = rawTick == null ? null : DateTime.tryParse(rawTick.toString())?.toUtc();
  if (state == 'connected' && tick != null) {
    final age = DateTime.now().toUtc().difference(tick).inSeconds;
    final maxAge = int.tryParse(config['feed_live_max_age_seconds']?.toString() ?? '') ?? 90;
    if (age >= 0 && age <= maxAge) return 'FEED XAUUSD LIVE • data terbaru';
    return 'FEED TIDAK LIVE • menunggu tick terbaru';
  }
  if (state == 'connected' || state == 'disconnected') return 'FEED TIDAK LIVE • menunggu tick terbaru';
  return 'SERVER DATA PASAR BELUM TERHUBUNG';
}

String _price(dynamic value) {
  if (value == null) return '-';
  final number = value is num ? value.toDouble() : double.tryParse(value.toString());
  return number == null ? '-' : number.toStringAsFixed(3);
}


class _MarketChartCard extends StatefulWidget {
  final Map<String, dynamic> config;
  const _MarketChartCard({required this.config});
  @override
  State<_MarketChartCard> createState() => _MarketChartCardState();
}
class _MarketChartCardState extends State<_MarketChartCard> {
  List<String> get _timeframes => (widget.config['chart_timeframes'] as List? ?? ['M1','M5','M15','M30','H1','H4','D1']).map((e) => e.toString()).where((e) => ['M1','M5','M15','M30','H1','H4','D1'].contains(e)).toList();
  static const Map<String, int> _secondsByTimeframe = {'M1':60,'M5':300,'M15':900,'M30':1800,'H1':3600,'H4':14400,'D1':86400};
  String _timeframe = 'M15';
  List<Map<String, dynamic>> _candles = [];
  bool _loading = true, _streamConnected = false, _disposed = false;
  String? _error, _updatedAt;
  Timer? _timer;
  WebSocket? _socket;
  int _retrySeconds = 2;
  double _zoom = 1, _pan = 0;

  @override
  void initState() {
    super.initState();
    _load();
    final refreshSeconds = (int.tryParse(widget.config['chart_refresh_seconds']?.toString() ?? '') ?? 60).clamp(30, 120).toInt();
    _timer = Timer.periodic(Duration(seconds: refreshSeconds), (_) => _load(silent: true));
    _connectLiveStream();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _socket?.close();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return;
    if (!silent && mounted) setState(() { _loading = true; _error = null; });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse('$supabaseUrl/functions/v1/gain-family-market-candles?timeframe=$_timeframe&limit=300');
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.headers.set('apikey', supabasePublishableKey);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 20));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(response.statusCode == 401 ? 'Sesi login berakhir. Silakan masuk kembali.' :
          'Data candle Exness belum tersedia (HTTP ' + response.statusCode.toString() + ').');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      final rows = (data['candles'] as List? ?? []).map((item) => Map<String, dynamic>.from(item as Map)).toList();
      if (!mounted) return;
      if (rows.isNotEmpty && _candles.isNotEmpty) {
        final live = _candles.last;
        final liveStart = int.tryParse(live['start'].toString()) ?? 0;
        final historyStart = int.tryParse(rows.last['start'].toString()) ?? 0;
        if (liveStart >= historyStart) {
          if (liveStart == historyStart) {
            rows[rows.length - 1] = {
              ...rows.last,
              'high': (double.tryParse(rows.last['high'].toString()) ?? 0) > (double.tryParse(live['high'].toString()) ?? 0) ? rows.last['high'] : live['high'],
              'low': (double.tryParse(rows.last['low'].toString()) ?? 0) < (double.tryParse(live['low'].toString()) ?? 0) ? rows.last['low'] : live['low'],
              'close': live['close'],
              'ticks': live['ticks'] ?? rows.last['ticks'] ?? 0,
            };
          } else {
            rows.add(live);
          }
        }
      }
      setState(() {
        _candles = rows.length > 300 ? rows.sublist(rows.length - 300) : rows;
        _updatedAt = data['updated_at']?.toString();
        _error = rows.isEmpty ? 'Belum ada candle dari Exness untuk timeframe ini.' : null;
        _loading = false;
        if (!silent) _pan = 0;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _connectLiveStream() async {
    while (!_disposed) {
      WebSocket? connection;
      try {
        final token = Supabase.instance.client.auth.currentSession?.accessToken;
        if (token == null) {
          await Future.delayed(const Duration(seconds: 5));
          continue;
        }
        final streamUri = Uri.parse(supabaseUrl.replaceFirst('https://', 'wss://') + '/functions/v1/gain-family-market-stream');
        connection = await WebSocket.connect(
          streamUri.toString(),
          headers: {
            HttpHeaders.authorizationHeader: 'Bearer $token',
            'apikey': supabasePublishableKey,
          },
        ).timeout(const Duration(seconds: 20));
        if (_disposed) {
          await connection.close();
          break;
        }
        _socket = connection;
        _retrySeconds = 2;
        if (mounted) setState(() => _streamConnected = true);
        await for (final message in connection) {
          if (_disposed) break;
          _applyLiveTick(message);
        }
      } catch (_) {
        // The REST candle history remains available while the live stream reconnects.
      } finally {
        if (identical(_socket, connection)) _socket = null;
        try { await connection?.close(); } catch (_) {}
        if (mounted && !_disposed) setState(() => _streamConnected = false);
      }
      if (!_disposed) {
        await Future.delayed(Duration(seconds: _retrySeconds));
        _retrySeconds = (_retrySeconds * 2).clamp(2, 30).toInt();
      }
    }
  }

  void _applyLiveTick(dynamic raw) {
    try {
      final message = jsonDecode(raw.toString());
      if (message is! Map || message['type'] != 'tick') return;
      final bid = double.tryParse(message['bid'].toString());
      final ask = double.tryParse(message['ask'].toString());
      final mid = double.tryParse(message['mid']?.toString() ?? '');
      final price = mid ?? (bid != null && ask != null ? (bid + ask) / 2 : null);
      if (price == null || !price.isFinite || price <= 0) return;

      final rawTime = message['timestamp']?.toString();
      final parsedTime = rawTime == null ? null : DateTime.tryParse(rawTime);
      final tickTime = (parsedTime ?? DateTime.now()).toUtc();
      final seconds = _secondsByTimeframe[_timeframe] ?? 900;
      final tickEpoch = tickTime.millisecondsSinceEpoch ~/ 1000;
      final candleStart = (tickEpoch ~/ seconds) * seconds;
      final candles = _candles.map((c) => Map<String, dynamic>.from(c)).toList();

      if (candles.isEmpty) {
        candles.add({'start': candleStart, 'open': price, 'high': price, 'low': price, 'close': price, 'ticks': 1});
      } else {
        final last = candles.last;
        final lastStart = int.tryParse(last['start'].toString()) ?? 0;
        if (candleStart < lastStart) return;
        if (candleStart == lastStart) {
          final high = double.tryParse(last['high'].toString()) ?? price;
          final low = double.tryParse(last['low'].toString()) ?? price;
          last['high'] = high > price ? high : price;
          last['low'] = low < price ? low : price;
          last['close'] = price;
          last['ticks'] = (int.tryParse(last['ticks']?.toString() ?? '') ?? 0) + 1;
        } else {
          candles.add({'start': candleStart, 'open': price, 'high': price, 'low': price, 'close': price, 'ticks': 1});
        }
      }
      if (candles.length > 300) candles.removeRange(0, candles.length - 300);
      if (mounted) setState(() {
        _candles = candles;
        _updatedAt = tickTime.toIso8601String();
        _error = null;
      });
    } catch (_) {
      // Ignore acknowledgements, keep-alives, and malformed frames.
    }
  }

  void _changeTimeframe(String value) {
    if (_timeframe == value) return;
    setState(() { _timeframe = value; _candles = []; _loading = true; _error = null; _zoom = 1; _pan = 0; });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final last = _candles.isEmpty ? null : _candles.last;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('CHART XAUUSD', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: .7))),
          Icon(Icons.circle, color: _streamConnected ? const Color(0xFF16845B) : const Color(0xFFB78127), size: 8),
          const SizedBox(width: 5),
          Text(_streamConnected ? 'LIVE' : 'EXNESS', style: TextStyle(fontSize: 10, color: _streamConnected ? const Color(0xFF16845B) : const Color(0xFFB78127), fontWeight: FontWeight.w900)),
          IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh, size: 19), tooltip: 'Perbarui chart'),
        ]),
        if (last != null) Text('Harga terakhir ' + _price(last['close']) + ' • ' + _timeframe,
          style: const TextStyle(fontSize: 12, color: Color(0xFF526078), fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: _timeframes.map((tf) =>
          Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
            label: Text(tf), selected: _timeframe == tf, onSelected: (_) => _changeTimeframe(tf),
            visualDensity: VisualDensity.compact,
            labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: _timeframe == tf ? Colors.white : const Color(0xFF34415A)),
            selectedColor: const Color(0xFF172746), backgroundColor: const Color(0xFFF0F3F8), side: BorderSide.none,
          ))).toList())),
        const SizedBox(height: 8),
        SizedBox(height: 270, width: double.infinity,
          child: _loading && _candles.isEmpty ? const Center(child: CircularProgressIndicator()) :
          _candles.isEmpty ? Center(child: Text(_error ?? 'Data chart belum tersedia.', textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF7A8495), fontSize: 12))) :
          GestureDetector(onScaleUpdate: (details) {
            setState(() { _zoom = (_zoom / details.scale.clamp(.85, 1.15)).clamp(.65, 3.5);
              _pan = (_pan - details.focalPointDelta.dx).clamp(-900, 900); });
          }, child: CustomPaint(painter: _CandleChartPainter(candles: _candles, zoom: _zoom, pan: _pan), child: const SizedBox.expand()))),
        if (_error != null && _candles.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5),
          child: Text(_error!, style: const TextStyle(color: Color(0xFFB06B20), fontSize: 10))),
        const SizedBox(height: 5),
        Row(children: [
          const Expanded(child: Text('Geser chart untuk melihat histori • Cubit untuk zoom', style: TextStyle(fontSize: 10, color: Color(0xFF7A8495)))),
          Text(_dateTime(_updatedAt), style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
        ]),
        const Text('Live tick Exness Trading API • TF tinggi dapat diagregasi dari TF lebih rendah.', style: TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
      ]),
    );
  }
}
class _CandleChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> candles;
  final double zoom, pan;
  _CandleChartPainter({required this.candles, required this.zoom, required this.pan});
  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty || size.width <= 0 || size.height <= 0) return;
    const left = 5.0, right = 58.0, top = 12.0, bottom = 24.0;
    final chartWidth = size.width - left - right, chartHeight = size.height - top - bottom;
    if (chartWidth <= 0 || chartHeight <= 0) return;
    final values = <double>[];
    for (final c in candles) { for (final key in ['high', 'low']) {
      final value = double.tryParse(c[key].toString()); if (value != null && value.isFinite) values.add(value);
    }}
    if (values.isEmpty) return;
    var minValue = values.reduce((a, b) => a < b ? a : b), maxValue = values.reduce((a, b) => a > b ? a : b);
    final spread = (maxValue - minValue).abs(), pad = spread == 0 ? maxValue.abs() * .001 : spread * .08;
    minValue -= pad; maxValue += pad;
    final range = (maxValue - minValue).abs();
    final visible = (candles.length / zoom).round().clamp(20, candles.length);
    final maxStart = candles.length - visible, start = (maxStart - (pan / chartWidth * visible).round()).clamp(0, maxStart);
    final shown = candles.sublist(start, start + visible), slot = chartWidth / visible;
    double y(double value) => top + (maxValue - value) / range * chartHeight;
    final grid = Paint()..color = const Color(0xFFE9EDF3)..strokeWidth = 1;
    const labelStyle = TextStyle(color: Color(0xFF7A8495), fontSize: 9);
    for (var i = 0; i <= 4; i++) {
      final yy = top + chartHeight * i / 4;
      canvas.drawLine(Offset(left, yy), Offset(left + chartWidth, yy), grid);
      final tp = TextPainter(text: TextSpan(text: (maxValue - range * i / 4).toStringAsFixed(2), style: labelStyle), textDirection: TextDirection.ltr)..layout(maxWidth: right - 4);
      tp.paint(canvas, Offset(left + chartWidth + 4, yy - 6));
    }
    for (var i = 0; i < shown.length; i++) {
      final c = shown[i], o = double.tryParse(c['open'].toString()), h = double.tryParse(c['high'].toString());
      final l = double.tryParse(c['low'].toString()), cl = double.tryParse(c['close'].toString());
      if (o == null || h == null || l == null || cl == null) continue;
      final x = left + (i + .5) * slot, up = cl >= o, color = up ? const Color(0xFF16845B) : const Color(0xFFC44848);
      canvas.drawLine(Offset(x, y(h)), Offset(x, y(l)), Paint()..color = color..strokeWidth = 1.2);
      final bodyTop = y(o < cl ? cl : o), bodyBottom = y(o > cl ? o : cl);
      final bodyHeight = (bodyBottom - bodyTop).abs().clamp(1.2, chartHeight);
      canvas.drawRect(Rect.fromCenter(center: Offset(x, (bodyTop + bodyBottom) / 2),
        width: (slot * .68).clamp(1.0, 12.0), height: bodyHeight), Paint()..color = color);
    }
    final close = double.tryParse(shown.last['close'].toString());
    if (close != null) {
      final yy = y(close);
      canvas.drawLine(Offset(left, yy), Offset(left + chartWidth, yy), Paint()..color = const Color(0xFFB78127)..strokeWidth = 1);
      final tp = TextPainter(text: TextSpan(text: close.toStringAsFixed(2), style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)..layout(maxWidth: right - 6);
      canvas.drawRect(Rect.fromLTWH(left + chartWidth + 2, yy - 8, right - 4, 16), Paint()..color = const Color(0xFFB78127));
      tp.paint(canvas, Offset(left + chartWidth + 4, yy - 6));
    }
  }
  @override
  bool shouldRepaint(covariant _CandleChartPainter oldDelegate) =>
      oldDelegate.candles != candles || oldDelegate.zoom != zoom || oldDelegate.pan != pan;
}

class _SignalCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SignalCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final buy = data['direction'] == 'BUY';
    final color = buy ? const Color(0xFF16845B) : const Color(0xFFC44848);
    final targets = data['take_profits'] as List? ?? [];
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showSignalDetails(context, data),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)), child: Text(data['direction']?.toString() ?? '-', style: TextStyle(color: color, fontWeight: FontWeight.w900))),
              const SizedBox(width: 8),
              Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontWeight: FontWeight.w900)),
              const Spacer(),
              Text(data['timeframe']?.toString() ?? '-', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _SignalBadge(label: _signalStatus(data['status']), color: _signalStatusColor(data['status'])),
              
              Text(_strategyLabel(data['strategy_code']), style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700, fontSize: 11)),
            ]),
            const SizedBox(height: 10),
            _PriceLine(label: 'Entry', value: _price(data['entry_price'])),
            _PriceLine(label: 'Stop Loss', value: _price(data['stop_loss'])),
            for (var i = 0; i < targets.length; i++) _PriceLine(label: 'TP${i + 1}', value: targets[i] is Map ? _price(targets[i]['price']) : _price(targets[i])),
            const SizedBox(height: 8),
            Text('Dibuat: ${_dateTime(data['generated_at'])}', style: const TextStyle(fontSize: 10, color: Color(0xFF8A93A3))),
            const Align(alignment: Alignment.centerRight, child: Text('Ketuk untuk rincian lengkap  ›', style: TextStyle(color: Color(0xFF8A93A3), fontSize: 10))),
          ]),
        ),
      ),
    );
  }
}

class _SignalBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _SignalBadge({required this.label, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(7)),
    child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 10)),
  );
}

String _strategyLabel(dynamic value) {
  if (value?.toString() == 'GFC_V1') return 'GFC (Gain Family Candle)';
  return 'GFC (Gain Family Candle)';
}

String _signalStatus(dynamic value) {
  switch (value?.toString().toLowerCase()) {
    case 'active': return 'AKTIF';
    case 'tp1': return 'TP1 TERCAPAI';
    case 'tp2': return 'TP2 TERCAPAI';
    case 'tp3': return 'TP3 SELESAI';
    case 'sl': return 'STOP LOSS';
    case 'cancelled': return 'DIBATALKAN';
    case 'closed': return 'DITUTUP';
    default: return value?.toString().toUpperCase() ?? 'TIDAK DIKETAHUI';
  }
}

Color _signalStatusColor(dynamic value) {
  switch (value?.toString().toLowerCase()) {
    case 'tp1':
    case 'tp2':
    case 'tp3': return const Color(0xFF16845B);
    case 'sl': return const Color(0xFFC44848);
    case 'cancelled': return const Color(0xFF8A93A3);
    default: return const Color(0xFFB78127);
  }
}

void _showSignalDetails(BuildContext context, Map<String, dynamic> data) {
  final rationale = Map<String, dynamic>.from(data['rationale_internal'] as Map? ?? {});
  final targets = (data['take_profits'] as List? ?? []);
  final signalBarAt = rationale['signal_bar_at'];
  final isHistorical = rationale['is_historical'] == true;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: .78,
      minChildSize: .55,
      maxChildSize: .95,
      expand: false,
      builder: (context, controller) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: ListView(controller: controller, children: [
          Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DCE6), borderRadius: BorderRadius.circular(5)))),
          const SizedBox(height: 16),
          Row(children: [
            Text(data['symbol']?.toString() ?? 'XAUUSD', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const Spacer(),
            _SignalBadge(label: _signalStatus(data['status']), color: _signalStatusColor(data['status'])),
          ]),
          const SizedBox(height: 6),
          Text('${data['direction'] ?? '-'} • ${data['timeframe'] ?? '-'} • ${_strategyLabel(data['strategy_code'])} • ${isHistorical ? 'BACKTEST' : 'LIVE'}', style: const TextStyle(color: Color(0xFF6D778A), fontWeight: FontWeight.w700)),
          const SizedBox(height: 18),
          const Text('LEVEL HARGA', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFB78127), letterSpacing: 1)),
          _PriceLine(label: 'Entry referensi', value: data['entry_price']),
          _PriceLine(label: 'Stop Loss', value: data['stop_loss']),
          for (var i = 0; i < targets.length; i++) _PriceLine(label: 'Take Profit ${i+1}${targets[i] is Map && targets[i]['r_multiple'] != null ? ' (${targets[i]['r_multiple']}R)' : ''}', value: targets[i] is Map ? targets[i]['price'] : targets[i]),
          const Divider(height: 26),
          const Text('INFORMASI SINYAL', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFB78127), letterSpacing: 1)),
          _PriceLine(label: 'Status', value: _signalStatus(data['status'])),
          _PriceLine(label: 'Metode', value: _strategyLabel(data['strategy_code'])),
          _PriceLine(label: 'Setup zona', value: rationale['setup']),
          _PriceLine(label: 'Risiko harga', value: rationale['risk_distance']),
          _PriceLine(label: 'Konfluensi H1/H4', value: rationale['higher_timeframe_confluence']),
          _PriceLine(label: 'Versi mesin', value: rationale['engine_version'] ?? rationale['backtest_version']),
          _PriceLine(label: 'Waktu candle sinyal', value: _dateTime(signalBarAt ?? data['generated_at'])),
          _PriceLine(label: 'Entry eksekusi forward test', value: data['execution_entry_price']),
          _PriceLine(label: 'Waktu entry eksekusi', value: _dateTime(data['execution_entry_at'])),
          _PriceLine(label: 'Harga keluar', value: data['exit_price']),
          _PriceLine(label: 'Alasan keluar', value: data['exit_reason']),
          _PriceLine(label: 'Hasil evaluasi (R)', value: data['realized_r']),
          _PriceLine(label: 'TP1 tercapai', value: data['tp1_hit'] == true ? 'Ya' : 'Belum'),
          _PriceLine(label: 'TP2 tercapai', value: data['tp2_hit'] == true ? 'Ya' : 'Belum'),
          _PriceLine(label: 'TP3 tercapai', value: data['tp3_hit'] == true ? 'Ya' : 'Belum'),
          const Divider(height: 26),
          const Text('CANDLE PEMBENTUK SINYAL', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFB78127), letterSpacing: 1)),
          _PriceLine(label: 'Open', value: (rationale['signal_bar'] as Map?)?['open']),
          _PriceLine(label: 'High', value: (rationale['signal_bar'] as Map?)?['high']),
          _PriceLine(label: 'Low', value: (rationale['signal_bar'] as Map?)?['low']),
          _PriceLine(label: 'Close', value: (rationale['signal_bar'] as Map?)?['close']),
          const Divider(height: 26),
          const Text('KONFIRMASI GFC H1', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFB78127), letterSpacing: 1)),
          _PriceLine(label: 'Close H1 hari sebelumnya', value: rationale['previous_day_close']),
          _PriceLine(label: 'Open H1 pertama', value: (rationale['first_h1'] as Map?)?['open']),
          _PriceLine(label: 'Close H1 pertama', value: (rationale['first_h1'] as Map?)?['close']),
          _PriceLine(label: 'Close H1 kedua', value: (rationale['second_h1'] as Map?)?['close']),
          _PriceLine(label: 'Open H1 ketiga / Entry', value: rationale['third_h1_open']),
          _PriceLine(label: 'Ukuran pip', value: rationale['pip_size']),
          _PriceLine(label: 'Target TP', value: '20 / 40 / 60 pip'),
          _PriceLine(label: 'Sinyal dibuat', value: _dateTime(data['generated_at'])),
          _PriceLine(label: 'Sinyal diperbarui', value: _dateTime(data['updated_at'])),
          _PriceLine(label: 'Sinyal ditutup', value: _dateTime(data['closed_at'])),
          const SizedBox(height: 12),
          const Text('Level dan hasil dihitung dari data candle harga yang tersimpan. Nilai ini bukan harga eksekusi real-time. Informasi analisis ini bukan jaminan keuntungan.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 11, height: 1.5)),
        ]),
      ),
    ),
  );
}

class _PriceLine extends StatelessWidget {
  final String label;
  final dynamic value;
  const _PriceLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(_tx(label), style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12))), Text(value?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))]),
  );
}

class _PerformancePanel extends StatelessWidget {
  final Map<String, dynamic> stats;
  const _PerformancePanel({required this.stats});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_tx('STATISTIK SINYAL LIVE'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 9, color: Color(0xFF6D778A), letterSpacing: .6)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: _InfoTile(label: _tx('TOTAL SINYAL'), value: '${stats['total'] ?? 0}', valueColor: const Color(0xFF24385F), compact: true)),
        const SizedBox(width: 7),
        Expanded(child: _InfoTile(label: _tx('BUY'), value: '${stats['buy_total'] ?? 0}', valueColor: const Color(0xFF16845B), compact: true)),
        const SizedBox(width: 7),
        Expanded(child: _InfoTile(label: _tx('SELL'), value: '${stats['sell_total'] ?? 0}', valueColor: const Color(0xFFC44848), compact: true)),
      ]),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(child: _InfoTile(label: _tx('PROFIT (PIP)'), value: '${stats['profit_pips'] ?? 0}', valueColor: const Color(0xFF16845B), compact: true)),
        const SizedBox(width: 7),
        Expanded(child: _InfoTile(label: _tx('LOSS (PIP)'), value: '${stats['loss_pips'] ?? 0}', valueColor: const Color(0xFFC44848), compact: true)),
        const SizedBox(width: 7),
        Expanded(child: _InfoTile(label: _tx('NETT PROFIT (PIP)'), value: '${stats['net_profit_pips'] ?? 0}', valueColor: const Color(0xFF16845B), compact: true)),
      ]),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(child: _InfoTile(label: _tx('PROFIT HARGA (%)'), value: '${stats['profit_percent'] ?? 0}%', valueColor: const Color(0xFF16845B), compact: true)),
        const SizedBox(width: 7),
        Expanded(child: _InfoTile(label: _tx('PROFIT FACTOR'), value: '${stats['profit_factor'] ?? 0}', valueColor: const Color(0xFFB78127), compact: true)),
      ]),
    ]),
  );
}

class _HistoryPage extends StatefulWidget {
  final Map<String, dynamic> payload;
  final bool loading;
  const _HistoryPage({required this.payload, required this.loading});
  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  String _period = 'Semua';
  DateTimeRange? _range;

  List<dynamic> _filteredRows(List<dynamic> rows) {
    final now = DateTime.now();
    return rows.where((item) {
      final row = Map<String, dynamic>.from(item as Map);
      final raw = row['generated_at']?.toString();
      final date = raw == null ? null : DateTime.tryParse(raw)?.toLocal();
      if (date == null) return false;
      if (_period == 'Rentang' && _range != null) {
        final start = DateTime(_range!.start.year, _range!.start.month, _range!.start.day);
        final end = DateTime(_range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59);
        return !date.isBefore(start) && !date.isAfter(end);
      }
      if (_period == 'Minggu ini') {
        final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - DateTime.monday));
        return !date.isBefore(start) && !date.isAfter(now);
      }
      if (_period == 'Bulan ini') {
        final start = DateTime(now.year, now.month, 1);
        return !date.isBefore(start) && !date.isAfter(now);
      }
      return true;
    }).toList();
  }

  void _togglePeriod(String period) {
    setState(() {
      if (_period == period) {
        _period = 'Semua';
        _range = null;
      } else {
        _period = period;
      }
    });
  }

  Future<void> _chooseRange() async {
    final now = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _range,
      helpText: 'PILIH PERIODE RIWAYAT',
      saveText: 'TERAPKAN',
    );
    if (!mounted) return;
    if (selected == null) {
      if (_period == 'Rentang') setState(() { _period = 'Semua'; _range = null; });
      return;
    }
    setState(() { _range = selected; _period = 'Rentang'; });
  }

  String _resultPips(Map<String, dynamic> row) {
    final status = row['status']?.toString().toLowerCase();
    final rationale = Map<String, dynamic>.from(row['rationale_internal'] as Map? ?? {});
    final pipSize = double.tryParse((rationale['pip_size'] ?? row['pip_size'] ?? 0.01).toString()) ?? 0.01;
    final entry = double.tryParse((row['entry_price'] ?? '').toString());
    if (pipSize <= 0 || entry == null) return '';
    if (status == 'sl') {
      final stop = double.tryParse((row['stop_loss'] ?? '').toString());
      return stop == null ? '' : '-${((entry - stop).abs() / pipSize).round()} pip';
    }
    final index = status == 'tp1' ? 0 : status == 'tp2' ? 1 : status == 'tp3' ? 2 : -1;
    if (index < 0) return '';
    final targets = row['take_profits'] as List? ?? [];
    if (index >= targets.length) return '';
    final target = targets[index];
    final price = double.tryParse((target is Map ? target['price'] : target).toString());
    return price == null ? '' : '+${((price - entry).abs() / pipSize).round()} pip';
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows(widget.payload['history'] as List? ?? []);
    final stats = Map<String, dynamic>.from(widget.payload['performance'] as Map? ?? {});
    final rangeLabel = _range == null ? 'Pilih periode' : '${_date(_range!.start.toIso8601String())} – ${_date(_range!.end.toIso8601String())}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_tx('Riwayat sinyal GFC'), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
          const Text('GFC • Gain Family Candle • XAUUSD H1', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12)),
          const SizedBox(height: 14),
          _PerformancePanel(stats: stats),
          const SizedBox(height: 12),
        ]),
      ),
      Expanded(child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      children: [
        Wrap(spacing: 7, runSpacing: 7, children: [
          ChoiceChip(label: Text(rangeLabel), selected: _period == 'Rentang', onSelected: (_) { if (_period == 'Rentang') { setState(() { _period = 'Semua'; _range = null; }); } else { _chooseRange(); } }),
          ChoiceChip(label: const Text('Minggu ini'), selected: _period == 'Minggu ini', onSelected: (_) => _togglePeriod('Minggu ini')),
          ChoiceChip(label: const Text('Bulan ini'), selected: _period == 'Bulan ini', onSelected: (_) => _togglePeriod('Bulan ini')),
        ]),
        const SizedBox(height: 12),
        Text('${_tx('Lihat seluruh riwayat sinyal')} (${rows.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
        Text(_tx('Ketuk setiap sinyal untuk membuka rincian.'), style: const TextStyle(fontSize: 10, color: Color(0xFF7A8495))),
        const SizedBox(height: 8),
        if (rows.isEmpty && !widget.loading) _EmptyCard(message: _tx('Belum ada riwayat sinyal pada periode ini.'))
        else ...rows.map((item) {
          final row = Map<String, dynamic>.from(item as Map);
          final rationale = Map<String, dynamic>.from(row['rationale_internal'] as Map? ?? {});
          final first = Map<String, dynamic>.from(rationale['first_h1'] as Map? ?? {});
          final second = Map<String, dynamic>.from(rationale['second_h1'] as Map? ?? {});
          final targets = row['take_profits'] as List? ?? [];
          final result = _resultPips(row);
          return Container(
            margin: const EdgeInsets.only(bottom: 7),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE4E8F0))),
            child: ExpansionTile(
              dense: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              title: Text('${row['symbol'] ?? 'XAUUSD'} • ${row['direction'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              subtitle: Text('H1 • GFC • ${_dateTime(row['generated_at'])}', style: const TextStyle(fontSize: 10)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  Text(_tx(_signalStatus(row['status'])), style: TextStyle(color: _signalStatusColor(row['status']), fontSize: 9, fontWeight: FontWeight.w900)),
                  if (result.isNotEmpty) Text(result, style: TextStyle(color: _signalStatusColor(row['status']), fontSize: 10, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(width: 5),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFF8A93A3), size: 20),
              ]),
              children: [
                _PriceLine(label: 'Timeframe', value: row['timeframe']),
                _PriceLine(label: 'Metode', value: 'GFC (Gain Family Candle)'),
                _PriceLine(label: 'Status', value: _signalStatus(row['status'])),
                if (result.isNotEmpty) _PriceLine(label: 'Hasil pip', value: result),
                _PriceLine(label: 'Entry', value: _price(row['entry_price'])),
                _PriceLine(label: 'Stop Loss', value: _price(row['stop_loss'])),
                for (var i = 0; i < targets.length; i++) _PriceLine(label: 'TP${i + 1}', value: targets[i] is Map ? _price(targets[i]['price']) : _price(targets[i])),
                _PriceLine(label: 'Waktu dibuat', value: _dateTime(row['generated_at'])),
                _PriceLine(label: 'Waktu diperbarui', value: _dateTime(row['updated_at'])),
                _PriceLine(label: 'Waktu ditutup', value: _dateTime(row['closed_at'])),
                _PriceLine(label: 'Harga keluar', value: _price(row['exit_price'])),
                _PriceLine(label: 'Alasan keluar', value: row['exit_reason'] ?? row['outcome']),
                _PriceLine(label: 'TP1 / TP2 / TP3 tercapai', value: '${row['tp1_hit']} / ${row['tp2_hit']} / ${row['tp3_hit']}'),
                _PriceLine(label: 'Candle pertama Open / Close', value: '${first['open'] ?? '-'} / ${first['close'] ?? '-'}'),
                _PriceLine(label: 'Waktu candle pertama', value: _dateTime(first['at'])),
                _PriceLine(label: 'Candle kedua Open / Close', value: '${second['open'] ?? '-'} / ${second['close'] ?? '-'}'),
                _PriceLine(label: 'Waktu candle kedua', value: _dateTime(second['at'])),
                _PriceLine(label: 'Penutupan hari sebelumnya', value: _price(rationale['previous_day_close'])),
                _PriceLine(label: 'Waktu candle sinyal', value: _dateTime(rationale['signal_bar_at'])),
              ],
            ),
          );
        }),
      ],
    )),
    ]);
  }
}

class _AccountPage extends StatefulWidget {
  final Map<String, dynamic> payload;
  final VoidCallback onRefresh;
  const _AccountPage({required this.payload, required this.onRefresh});
  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  final _brokerEmail = TextEditingController();
  String _selectedBroker = 'exness';
  String? _signupBroker;
  bool _consent = false;
  bool _emailInitialized = false;
  bool _busy = false;
  String? _message;
  Color _messageColor = const Color(0xFF6D778A);

  @override
  void dispose() {
    _brokerEmail.dispose();
    super.dispose();
  }

  String _balanceBand(dynamic value) {
    switch (value?.toString()) {
      case '1': return 'USD 0–10 • minimum belum dapat dipastikan';
      case '2': return 'USD 10–50';
      case '3': return 'USD 50–250';
      case '4': return 'USD 250–1.000';
      case '5': return 'USD 1.000–5.000';
      case '6': return 'Di atas USD 5.000';
      default: return 'Belum ada laporan saldo';
    }
  }

  String _ibStatus(dynamic value) {
    switch (value?.toString()) {
      case 'verified': return 'Terverifikasi sinyal gratis';
      case 'below_threshold': return 'Terverifikasi sinyal gratis';
      case 'pending_report': return 'Terverifikasi sinyal gratis';
      case 'not_affiliated': return 'Belum terhubung ke IB Gain Family';
      default: return 'Belum diverifikasi';
    }
  }

  Future<void> _verifyExness() async {
    final email = _brokerEmail.text.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() {
        _message = 'Masukkan email yang terdaftar pada akun ${_selectedBroker == 'exness' ? 'Exness' : 'RoboForex'}.';
        _messageColor = Colors.red;
      });
      return;
    }
    if (!_consent) {
      setState(() {
        _message = 'Persetujuan pemeriksaan akun wajib dicentang.';
        _messageColor = Colors.red;
      });
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'gain-family-api',
        method: HttpMethod.post,
        body: {'action': 'verify_exness', 'email': email, 'consent': true},
      );
      final body = response.data;
      if (response.status < 200 || response.status >= 300) {
        final message = body is Map ? body['error']?.toString() : null;
        throw Exception(message ?? 'Verifikasi akun Exness gagal.');
      }
      final result = Map<String, dynamic>.from(body as Map);
      final verification = Map<String, dynamic>.from(result['verification'] as Map? ?? {});
      final status = verification['status']?.toString();
      setState(() {
        _message = verification['message']?.toString() ??
          (status == 'verified' ? 'Akun memenuhi persyaratan.' : _ibStatus(status));
        _messageColor = status == 'verified'
          ? const Color(0xFF16845B)
          : const Color(0xFF9A6A1B);
      });
      widget.onRefresh();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageColor = Colors.red;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(widget.payload['member'] as Map? ?? {});
    final config = Map<String, dynamic>.from(widget.payload['config'] as Map? ?? {});
    final email = Supabase.instance.client.auth.currentUser?.email ?? '-';
    final status = member['exness_verification_status'];
    final savedExnessEmail = member['exness_email']?.toString();
    final emailLocked = member['exness_email_locked'] == true ||
        (member['ib_verified'] == true && savedExnessEmail != null && savedExnessEmail.isNotEmpty);
    if (!_emailInitialized && savedExnessEmail != null && savedExnessEmail.isNotEmpty) {
      _brokerEmail.text = savedExnessEmail;
      _emailInitialized = true;
    }
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text(_tx('Akun Gain Family'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      _AccountRow(title: _tx('Email aplikasi'), value: email, icon: Icons.email_outlined),
      _AccountRow(title: _tx('No. Handphone'), value: Supabase.instance.client.auth.currentUser?.phone ?? '-', icon: Icons.phone_android_outlined),
      _AccountRow(title: _tx('Status akses'), value: status?.toString() == 'verified' ? 'Unlimited' : (member['access_state']?.toString() == 'active' ? 'Unlimited' : member['access_state']?.toString() ?? 'Belum diperiksa'), icon: Icons.verified_user_outlined),
      _AccountRow(title: _tx('Status akses sinyal'), value: _ibStatus(status), icon: Icons.link_rounded),
      _AccountRow(title: _tx('Rentang saldo akun'), value: _balanceBand(member['exness_balance_band']), icon: Icons.account_balance_wallet_outlined),
      _AccountRow(title: _tx('Laporan terakhir'), value: _dateTime(member['exness_report_checked_at']), icon: Icons.update_rounded),
      _AccountRow(title: _tx('Masa trial berakhir'), value: _date(member['trial_ends_at']), icon: Icons.hourglass_bottom),
      _AccountRow(title: _tx('Langganan berakhir'), value: status?.toString() == 'verified' ? 'Unlimited' : _date(member['subscription_expires_at']), icon: Icons.workspace_premium_outlined),
      const SizedBox(height: 14),
      Text(_tx('Daftar Untuk sinyal gratis'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      const Text('Belum memiliki akun sinyal gratis? Daftar pada salah satu tautan di bawah untuk akses sinyal gratis gain family.', style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.45)),
      const SizedBox(height: 10),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        leading: const Icon(Icons.language_rounded, color: Color(0xFFB78127)),
        title: const Text('Pilih broker untuk daftar', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        subtitle: const Text('Ketuk untuk memilih broker', style: TextStyle(fontSize: 11)),
        children: [
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'exness',
            groupValue: _signupBroker,
            onChanged: (value) => setState(() => _signupBroker = value),
            title: const Text('Exness'),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'roboforex',
            groupValue: _signupBroker,
            onChanged: (value) => setState(() => _signupBroker = value),
            title: const Text('RoboForex'),
          ),
        ],
      ),
      if (_signupBroker != null) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            final raw = _signupBroker == 'exness'
                ? config['exness_web_signup_url']?.toString() ?? ''
                : 'https://rinfinity.com/a/ctpub';
            final link = Uri.tryParse(raw);
            if (link != null && link.hasScheme) launchUrl(link, mode: LaunchMode.externalApplication);
          },
          icon: const Icon(Icons.open_in_new_rounded),
          label: Text(_signupBroker == 'exness' ? 'Daftar Exness' : 'Daftar RoboForex'),
        ),
      ],
      const SizedBox(height: 18),
      PopupMenuButton<String>(
        enabled: !_busy,
        onSelected: (value) => setState(() { _selectedBroker = value; _message = null; }),
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'exness', child: Text('Exness')),
          PopupMenuItem(value: 'roboforex', child: Text('RoboForex')),
        ],
        child: const Row(
          children: [
            Expanded(child: Text('Verifikasi sinyal gratis', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
            Icon(Icons.arrow_drop_down_rounded),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text('Broker dipilih: ${_selectedBroker == 'exness' ? 'Exness' : 'RoboForex'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6D778A))),
      const SizedBox(height: 8),
      Text(
        _selectedBroker == 'exness'
          ? 'Gunakan email yang terdaftar pada Exness. Sistem memeriksa afiliasi IB Gain Family dan rentang saldo melalui Partnership API. Tidak perlu memasukkan password Exness.'
          : 'Gunakan email yang terdaftar pada RoboForex. Pemeriksaan afiliasi RoboForex akan tersedia setelah integrasi verifikasi broker diaktifkan.',
        style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _brokerEmail,
        enabled: !_busy && (_selectedBroker != 'exness' || !emailLocked),
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: _selectedBroker == 'exness' ? 'Email akun Exness' : 'Email akun RoboForex',
          hintText: 'nama@email.com',
          prefixIcon: const Icon(Icons.alternate_email),
          suffixIcon: emailLocked && _selectedBroker == 'exness' ? const Icon(Icons.lock_outline) : null,
          helperText: _selectedBroker == 'exness' && emailLocked ? 'Email terkunci karena afiliasi IB sudah terverifikasi.' : null,
          border: const OutlineInputBorder(),
        ),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _consent,
        onChanged: _busy ? null : (value) => setState(() => _consent = value ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Saya menyetujui pemeriksaan verifikasi untuk akses sinyal gratis pada Gain Family.', style: TextStyle(fontSize: 12, height: 1.35)),
      ),
      if (_message != null) Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(_message!, style: TextStyle(color: _messageColor, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
      FilledButton.icon(
        onPressed: (_busy || emailLocked || _selectedBroker != 'exness') ? null : _verifyExness,
        icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.verified_user_outlined),
        label: Text(_busy ? 'Memeriksa akun...' : _selectedBroker == 'exness' ? (emailLocked ? 'Afiliasi IB sudah terverifikasi' : 'Verifikasi sinyal gratis') : 'Verifikasi RoboForex belum tersedia'),
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF101B35), padding: const EdgeInsets.symmetric(vertical: 14)),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: widget.onRefresh, icon: const Icon(Icons.sync), label: const Text('Perbarui status akun')),
      const SizedBox(height: 12),
      RichText(text: const TextSpan(style: TextStyle(color: Color(0xFF6D778A), fontSize: 11, height: 1.5), children: [TextSpan(text: 'Peringatan Risiko: ', style: TextStyle(fontWeight: FontWeight.w900)), TextSpan(text: 'CFD adalah instrumen keuangan yang kompleks dan memerlukan pengetahuan serta pemahaman yang mendalam. Instrumen ini dapat mengalami fluktuasi harga yang ekstrem sehingga nilainya dapat menjadi tidak bernilai. Aktivitas membeli dan menjual instrumen ini memiliki risiko inheren yang dapat mengakibatkan kerugian yang melebihi potensi keuntungan.\nTransaksi CFD dapat mengakibatkan kerugian tanpa batas yang melebihi jumlah dana yang Anda setorkan kepada broker ini. Anda disarankan untuk mempertimbangkan kondisi keuangan Anda dengan cermat sebelum melakukan investasi.')])),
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
  final Color? valueColor;
  final bool compact;
  const _InfoTile({required this.label, required this.value, this.valueColor, this.compact = false});
  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: compact ? 53 : 82),
    padding: EdgeInsets.all(compact ? 8 : 15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE4E8F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(_tx(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 7 : 10, color: const Color(0xFF7A8495), fontWeight: FontWeight.w800, letterSpacing: .3)),
      SizedBox(height: compact ? 2 : 5),
      Text(value, maxLines: 2, softWrap: true, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 12 : 17, color: valueColor ?? const Color(0xFF17213A), fontWeight: FontWeight.w900, height: 1.12)),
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
      Text(_tx('Belum tersedia'), style: const TextStyle(fontWeight: FontWeight.w800)),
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
      Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
      const SizedBox(width: 8),
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150), child: Align(alignment: Alignment.centerRight, child: Text(value, textAlign: TextAlign.end, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF6D778A), fontSize: 12)))),
    ]),
  );
}
