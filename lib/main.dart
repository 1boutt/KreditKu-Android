import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = 'https://ghrutmazeuygkfmzjwtf.supabase.co';
const supabaseAnonKey = 'sb_publishable_UDVIAsB2DsrYDwWuyvXXwg_W7pnm_sb';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  runApp(const KreditKuApp());
}

final supabase = Supabase.instance.client;

class KreditKuApp extends StatelessWidget {
  const KreditKuApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'KreditKu',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF145DA0)), useMaterial3: true),
    home: const AuthGate(),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: supabase.auth.onAuthStateChange,
    builder: (context, snapshot) => supabase.auth.currentSession == null ? const LoginPage() : const HomeRouter(),
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;
  Future<void> login() async {
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } on AuthException catch (e) { setState(() => error = e.message); }
    catch (e) { setState(() => error = 'Tidak dapat masuk. Periksa koneksi internet.'); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> register() async {
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.signUp(email: email.text.trim(), password: password.text);
      if (mounted) setState(() => error = 'Pendaftaran dikirim. Periksa email untuk verifikasi bila diminta.');
    } on AuthException catch (e) { setState(() => error = e.message); }
    catch (_) { setState(() => error = 'Pendaftaran gagal. Coba kembali.'); }
    if (mounted) setState(() => busy = false);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Icon(Icons.phone_android, size: 64, color: Color(0xFF145DA0)),
      const SizedBox(height: 12),
      const Text('KreditKu', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
      const Text('Solusi cicilan handphone', textAlign: TextAlign.center),
      const SizedBox(height: 28),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Kata sandi', border: OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 18),
      FilledButton(onPressed: busy ? null : login, child: Text(busy ? 'Memproses...' : 'Masuk')),
      TextButton(onPressed: busy ? null : register, child: const Text('Daftar sebagai pelanggan')),
      const SizedBox(height: 8),
      const Text('Akses Admin hanya untuk akun yang telah diberi peran admin oleh sistem.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
    ])))),
  );
  @override
  void dispose() { email.dispose(); password.dispose(); super.dispose(); }
}

class HomeRouter extends StatefulWidget {
  const HomeRouter({super.key});
  @override
  State<HomeRouter> createState() => _HomeRouterState();
}
class _HomeRouterState extends State<HomeRouter> {
  String? role;
  String? failure;
  @override
  void initState() { super.initState(); loadRole(); }
  Future<void> loadRole() async {
    try {
      final user = supabase.auth.currentUser!;
      final row = await supabase.from('profiles').select('role').eq('id', user.id).maybeSingle();
      if (!mounted) return;
      setState(() => role = row?['role']?.toString() ?? 'customer');
    } catch (_) { if (mounted) setState(() { role = 'customer'; failure = 'Profil belum dapat dimuat. Beberapa fitur mungkin belum tersedia.'; }); }
  }
  @override
  Widget build(BuildContext context) {
    if (role == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return role == 'admin' ? AdminPage(warning: failure) : CustomerPage(warning: failure);
  }
}

class CustomerPage extends StatelessWidget {
  final String? warning;
  const CustomerPage({super.key, this.warning});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('KreditKu - Pelanggan'), actions: [IconButton(onPressed: () => supabase.auth.signOut(), icon: const Icon(Icons.logout))]),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Text('Selamat datang di KreditKu', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (warning != null) Text(warning!, style: const TextStyle(color: Colors.orange)),
      const Card(child: ListTile(leading: Icon(Icons.phone_iphone), title: Text('Pilihan handphone'), subtitle: Text('Katalog produk akan ditampilkan setelah data produk tersedia.'))),
      const Card(child: ListTile(leading: Icon(Icons.assignment), title: Text('Pengajuan cicilan'), subtitle: Text('Pengajuan dan unggah dokumen akan diaktifkan pada tahap berikutnya.'))),
      const Card(child: ListTile(leading: Icon(Icons.payments), title: Text('Cicilan & pembayaran'), subtitle: Text('Lihat tagihan dan riwayat pembayaran setelah kontrak disetujui.'))),
    ]),
  );
}

class AdminPage extends StatelessWidget {
  final String? warning;
  const AdminPage({super.key, this.warning});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('KreditKu - Admin'), actions: [IconButton(onPressed: () => supabase.auth.signOut(), icon: const Icon(Icons.logout))]),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Text('Dashboard Admin', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (warning != null) Text(warning!, style: const TextStyle(color: Colors.orange)),
      const Card(child: ListTile(leading: Icon(Icons.inventory_2), title: Text('Produk HP'), subtitle: Text('Pengelolaan katalog akan diselesaikan pada tahap berikutnya.'))),
      const Card(child: ListTile(leading: Icon(Icons.fact_check), title: Text('Verifikasi pengajuan'), subtitle: Text('Pemeriksaan dan persetujuan manual pengajuan.'))),
      const Card(child: ListTile(leading: Icon(Icons.receipt_long), title: Text('Kontrak & cicilan'), subtitle: Text('Pengelolaan kontrak, jatuh tempo, dan tagihan.'))),
      const Card(child: ListTile(leading: Icon(Icons.account_balance_wallet), title: Text('Pembayaran'), subtitle: Text('Pembayaran hanya dinyatakan lunas setelah diverifikasi admin.'))),
    ]),
  );
}
