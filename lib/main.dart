import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const supabaseUrl = 'https://ghrutmazeuygkfmzjwtf.supabase.co';
const supabaseAnonKey = 'sb_publishable_UDVIAsB2DsrYDwWuyvXXwg_W7pnm_sb';
const emailVerificationRedirect = 'kreditku://auth-callback';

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


class KreditKuUpdateService {
  static const _releaseApi = 'https://api.github.com/repos/1boutt/KreditKu-Android/releases/latest';
  static bool _dialogShown = false;
  static bool _checking = false;
  static DateTime? _lastCheckAt;

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_dialogShown || _checking || !Platform.isAndroid || !context.mounted) return;
    final now = DateTime.now();
    if (_lastCheckAt != null && now.difference(_lastCheckAt!) < const Duration(minutes: 10)) return;
    _checking = true;
    _lastCheckAt = now;
    try {
      final response = await http.get(Uri.parse(_releaseApi), headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      }).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        debugPrint('KreditKu updater: GitHub HTTP ${response.statusCode}.');
        return;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        debugPrint('KreditKu updater: respons rilis tidak valid.');
        return;
      }
      final release = decoded;
      if (release['draft'] == true || release['prerelease'] == true) return;
      final tag = (release['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v'), '');
      final pieces = tag.split('+');
      if (pieces.length != 2 || pieces[0].isEmpty) {
        debugPrint('KreditKu updater: format tag rilis tidak valid: $tag');
        return;
      }
      final versionName = pieces[0];
      final latestBuild = int.tryParse(pieces[1]) ?? 0;
      final current = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(current.buildNumber) ?? 0;
      debugPrint('KreditKu updater: build terpasang=$currentBuild, build terbaru=$latestBuild.');
      if (latestBuild <= currentBuild || !context.mounted) return;
      final assets = (release['assets'] as List<dynamic>? ?? []);
      final apkAssets = assets.whereType<Map<String, dynamic>>().where((a) =>
        (a['name'] ?? '').toString().toLowerCase().endsWith('.apk'));
      if (apkAssets.isEmpty) {
        debugPrint('KreditKu updater: file APK tidak ditemukan pada rilis terbaru.');
        return;
      }
      final downloadUrl = apkAssets.first['browser_download_url']?.toString();
      if (downloadUrl == null || !downloadUrl.startsWith('https://')) {
        debugPrint('KreditKu updater: URL unduhan APK tidak valid.');
        return;
      }

      _dialogShown = true;
      final shouldUpdate = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pembaruan KreditKu tersedia'),
          content: Text('Versi terbaru ' + versionName + ' sudah tersedia. Perbarui aplikasi agar Anda mendapatkan versi terbaru.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Nanti')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Update Sekarang')),
          ],
        ),
      );
      if (shouldUpdate != true || !context.mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => const AlertDialog(
          content: Row(children: [
            SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
            SizedBox(width: 16),
            Expanded(child: Text('Mengunduh pembaruan KreditKu...')),
          ]),
        ),
      );
      var progressDialogOpen = true;
      try {
        final client = http.Client();
        try {
          final download = await client.get(Uri.parse(downloadUrl)).timeout(const Duration(minutes: 5));
          if (download.statusCode != 200) throw Exception('Unduhan gagal (' + download.statusCode.toString() + ').');
          final directory = await getTemporaryDirectory();
          final file = File(directory.path + '/kreditku-update-' + latestBuild.toString() + '.apk');
          await file.writeAsBytes(download.bodyBytes, flush: true);
          if (!context.mounted) return;
          Navigator.of(context, rootNavigator: true).pop();
          progressDialogOpen = false;
          final result = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
          if (result.type != ResultType.done && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('APK sudah diunduh, tetapi pemasang belum terbuka: ' + result.message)),
            );
          }
        } finally {
          client.close();
        }
      } catch (error) {
        if (context.mounted) {
          if (progressDialogOpen) Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Pembaruan gagal diunduh. Periksa internet lalu coba lagi. (' + error.toString() + ')')),
          );
        }
      }
    } catch (error, stackTrace) {
      // Non-blocking for users, but retain diagnostics for update-check failures.
      debugPrint('KreditKu updater check error: $error\n$stackTrace');
    } finally {
      _checking = false;
      _dialogShown = false;
    }
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}
class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  bool _verificationPending = false;
  bool _emailVerified = false;
  bool _recoveringPassword = false;
  bool _permissionPromptStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await KreditKuUpdateService.checkAndPrompt(context);
      if (mounted) await _requestFirstInstallPermissions();
    });
    _authSubscription = supabase.auth.onAuthStateChange.listen((state) async {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        if(mounted) setState(()=>_recoveringPassword=true);
      }
      if (_verificationPending && state.event == AuthChangeEvent.signedIn) {
        try { await supabase.auth.signOut(); } catch (_) {}
        if (mounted) setState(() => _emailVerified = true);
      }
    });
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleAuthLink);
    _checkInitialLink();
  }


  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      KreditKuUpdateService.checkAndPrompt(context);
    }
  }

  Future<void> _requestFirstInstallPermissions() async {
    if (_permissionPromptStarted) return;
    _permissionPromptStarted = true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('first_install_permissions_asked') == true || !mounted) return;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
      title: const Text('Izin untuk menggunakan KreditKu'),
      content: const Text('Lokasi membantu alamat/pengiriman, foto digunakan untuk dokumen pengajuan, dan kontak membantu memilih kontak darurat. Anda dapat menyetujui atau menolak setiap izin.'),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Lanjutkan'))],
    ));
    if (!mounted) return;
    await Permission.locationWhenInUse.request();
    await Permission.photos.request();
    await Permission.contacts.request();
    await prefs.setBool('first_install_permissions_asked', true);
  }

  Future<void> _checkInitialLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) await _handleAuthLink(uri);
    } catch (_) {}
  }

  Future<void> _handleAuthLink(Uri uri) async {
    if (uri.scheme != 'kreditku' || uri.host != 'auth-callback') return;
    if(uri.queryParameters['type']=='recovery') {
      if(mounted) setState(()=>_recoveringPassword=true);
      return;
    }
    _verificationPending = true;
    if (supabase.auth.currentSession != null) {
      try { await supabase.auth.signOut(); } catch (_) {}
      if (mounted) setState(() => _emailVerified = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSubscription?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: supabase.auth.onAuthStateChange,
    builder: (context, snapshot) => _recoveringPassword && supabase.auth.currentSession != null
      ? const ResetPasswordPage()
      : supabase.auth.currentSession == null
        ? LoginPage(successMessage: _emailVerified ? 'Email berhasil diverifikasi. Silakan login.' : null)
        : const HomeRouter(),
  );
}

Future<void> showPaymentImageDialog(BuildContext context, String path, String title) async {
  final url = supabase.storage.from('product-images').getPublicUrl(path);
  await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
    title: Text(title),
    content: SizedBox(width: double.maxFinite, height: MediaQuery.of(dialogContext).size.height * 0.58,
      child: InteractiveViewer(minScale: 0.7, maxScale: 5, child: Center(child: Image.network(url, fit: BoxFit.contain,
        errorBuilder: (context, error, stack) => const Text('Gambar tidak dapat ditampilkan.'),
        loadingBuilder: (context, child, progress) => progress == null ? child : const Center(child: CircularProgressIndicator()))))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')),
      FilledButton.icon(onPressed: () async {
        try {
          final bytes = await supabase.storage.from('product-images').download(path);
          await Gal.putImageBytes(bytes, name: 'KreditKu_image');
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gambar berhasil disimpan ke galeri.')));
        } catch (_) {
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gambar belum dapat diunduh. Periksa koneksi dan izin galeri.')));
        }
      }, icon: const Icon(Icons.download), label: const Text('Unduh gambar')),
    ],
  ));
}

class LoginPage extends StatefulWidget {
  final String? successMessage;
  const LoginPage({super.key, this.successMessage});
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final fullName = TextEditingController();
  final phone = TextEditingController();
  final referralCode = TextEditingController();
  bool busy = false, registering = false;
  String? error;
  Future<void> forgotPassword() async {
    final target=email.text.trim();
    if(target.isEmpty){setState(()=>error='Masukkan email akun Anda terlebih dahulu.');return;}
    setState(()=>busy=true);
    try {
      await supabase.auth.resetPasswordForEmail(target,redirectTo:emailVerificationRedirect);
      if(mounted) setState(()=>error='Tautan untuk mengatur ulang kata sandi telah dikirim ke email Anda. Periksa kotak masuk dan folder spam.');
    } on AuthException catch(e) { if(mounted)setState(()=>error=e.message); }
    catch(_) { if(mounted)setState(()=>error='Permintaan reset kata sandi gagal. Periksa koneksi internet.'); }
    if(mounted)setState(()=>busy=false);
  }
  Future<void> login() async {
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } on AuthException catch (e) { if (mounted) setState(() => error = e.message); }
    catch (_) { if (mounted) setState(() => error = 'Tidak dapat masuk. Periksa koneksi internet.'); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> register() async {
    if (fullName.text.trim().isEmpty || password.text.length < 6) {
      setState(() => error = 'Isi nama lengkap dan gunakan kata sandi minimal 6 karakter.');
      return;
    }
    final referral = referralCode.text.trim().toUpperCase();
    if (referral.isEmpty) {
      setState(() => error = 'Kode marketing/referral wajib diisi untuk melanjutkan pendaftaran.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final validReferral = await supabase.rpc('validate_marketing_referral_code', params: {'p_code': referral});
      if (validReferral != true) {
        if (mounted) setState(() { busy = false; error = 'Kode marketing tidak valid atau sudah tidak aktif. Periksa kembali kode dari marketing Anda.'; });
        return;
      }
      final response = await supabase.auth.signUp(
        email: email.text.trim(),
        password: password.text,
        emailRedirectTo: emailVerificationRedirect,
        data: {'full_name': fullName.text.trim(), 'phone': phone.text.trim(), 'referral_code': referral},
      );
      if (mounted && response.session == null) {
        setState(() { registering = false; error = null; });
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() => error = message.contains('already registered') || message.contains('user already')
          ? 'Email ini sudah terdaftar. Silakan masuk, atau gunakan email lain untuk akun pelanggan.'
          : e.message);
      }
    } on SocketException {
      if (mounted) setState(() => error = 'HP tidak dapat menemukan server KreditKu. Periksa jaringan internet, coba ganti Wi-Fi/data seluler, lalu coba lagi. Jika masih gagal, periksa pengaturan DNS Pribadi atau VPN.');
    } catch (e) {
      if (mounted) setState(() => error = 'Pendaftaran belum berhasil. Periksa koneksi internet lalu coba lagi. Detail: ${e.runtimeType}');
    }
    if (mounted) setState(() => busy = false);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft,end: Alignment.bottomRight,colors:[Color(0xFF092B72),Color(0xFF1769C2),Color(0xFF713CCB)])),
      child: Stack(children:[
        Positioned(right:-55,top:-45,child:Container(width:190,height:190,decoration:BoxDecoration(color:Colors.white.withOpacity(.08),shape:BoxShape.circle))),
        Positioned(left:-65,bottom:-55,child:Container(width:220,height:220,decoration:BoxDecoration(color:const Color(0xFFFFC247).withOpacity(.13),shape:BoxShape.circle))),
        Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Card(
          elevation:18,shadowColor:Colors.black38,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(28)),
          child:Padding(padding:const EdgeInsets.fromLTRB(22,26,22,22),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const KreditKuLogo(size: 76),
      const SizedBox(height: 8),
      const Text('Wujudkan Smartphone impian anda bersama kami.', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF145DA0),fontSize:15)),
      const SizedBox(height: 16),
      ClipRRect(borderRadius:BorderRadius.circular(18),child:SizedBox(height:116,width:double.infinity,child:Stack(fit:StackFit.expand,children:[
        Image.network('https://images.unsplash.com/photo-1512499617640-c74ae3a79d37?auto=format&fit=crop&w=1200&q=85',fit:BoxFit.cover,loadingBuilder:(context,child,progress)=>progress==null?child:Container(color:const Color(0xFF145DA0),child:const Center(child:CircularProgressIndicator(color:Colors.white,strokeWidth:2))),errorBuilder:(c,e,s)=>Container(color:const Color(0xFF145DA0))),
        Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,colors:[Color(0xDD082D69),Color(0x332B72C7)]))),
        const Padding(padding:EdgeInsets.all(14),child:Align(alignment:Alignment.centerLeft,child:Text('Upgrade smartphone\nimpian Anda bersama KreditKu',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:17,height:1.2)))),
      ]))),
      const SizedBox(height: 22),
      if (registering) ...[
        TextField(controller: fullName, decoration: const InputDecoration(labelText: 'Nama lengkap', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor HP', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: referralCode, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Kode marketing / referral *', hintText: 'Masukkan kode dari marketing', helperText: 'Wajib diisi agar pendaftaran dapat dilanjutkan', border: OutlineInputBorder())),
        const SizedBox(height: 12),
      ],
      TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Kata sandi minimal 6 karakter', border: OutlineInputBorder())),
      if (widget.successMessage != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.successMessage!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600))),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 18),
      FilledButton(onPressed: busy ? null : (registering ? register : login), child: Text(busy ? 'Memproses...' : registering ? 'Buat akun pelanggan' : 'Masuk')),
      if(!registering) Align(alignment:Alignment.centerRight,child:TextButton(onPressed:busy?null:forgotPassword,child:const Text('Lupa password?'))),
      TextButton(onPressed: busy ? null : () => setState(() { registering = !registering; error = null; }), child: Text(registering ? 'Sudah punya akun? Masuk' : 'Daftar sebagai pelanggan')),
      const SizedBox(height: 8),
      const Text('Harap pastikan isi seluruh data dengan benar.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 22),
      const Text('PT KREDITKU INDO DIGITAL', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 0.7, color: Color(0xFF145DA0))),
    ])))))),
      ]),
    ),
  );
  @override
  void dispose() { email.dispose(); password.dispose(); fullName.dispose(); phone.dispose(); referralCode.dispose(); super.dispose(); }
}

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key});
  @override State<ResetPasswordPage> createState()=>_ResetPasswordPageState();
}
class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final password=TextEditingController(),confirm=TextEditingController();
  bool busy=false; String? message; bool success=false;
  Future<void> save() async {
    if(password.text.length<6){setState(()=>message='Kata sandi minimal 6 karakter.');return;}
    if(password.text!=confirm.text){setState(()=>message='Konfirmasi kata sandi tidak sama.');return;}
    setState(()=>busy=true);
    try { await supabase.auth.updateUser(UserAttributes(password:password.text)); if(mounted)setState(() { message='Kata sandi berhasil diubah. Tekan tombol di bawah untuk kembali ke login.'; success=true; }); }
    on AuthException catch(e){if(mounted)setState(()=>message=e.message);}
    catch(_){if(mounted)setState(()=>message='Kata sandi belum dapat diperbarui. Coba lagi.');}
    if(mounted)setState(()=>busy=false);
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Buat kata sandi baru')),body:ListView(padding:const EdgeInsets.all(24),children:[
    const Text('Masukkan kata sandi baru untuk akun KreditKu.'),const SizedBox(height:14),
    TextField(controller:password,obscureText:true,decoration:const InputDecoration(labelText:'Kata sandi baru',border:OutlineInputBorder())),const SizedBox(height:12),
    TextField(controller:confirm,obscureText:true,decoration:const InputDecoration(labelText:'Ulangi kata sandi baru',border:OutlineInputBorder())),const SizedBox(height:14),
    if(message!=null)Text(message!,style:TextStyle(color:success?Colors.green:Colors.red)),
    const SizedBox(height:12),FilledButton(onPressed:busy||success?null:save,child:Text(busy?'Menyimpan...':success?'Berhasil':'Simpan kata sandi')),
    if(success)TextButton(onPressed:()async{await supabase.auth.signOut();},child:const Text('Kembali ke halaman masuk')),
  ]));
  @override void dispose(){password.dispose();confirm.dispose();super.dispose();}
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
      final suspended = await supabase.from('account_suspensions').select('user_id').eq('user_id',user.id).maybeSingle();
      if (!mounted) return;
      if(suspended!=null){setState(()=>role='suspended');return;}
      final row = await supabase.from('profiles').select('role').eq('id', user.id).maybeSingle();
      if (!mounted) return;
      setState(() => role = row?['role']?.toString() ?? 'customer');
    } catch (_) { if (mounted) setState(() { role = 'customer'; failure = 'Profil belum dapat dimuat. Beberapa fitur mungkin belum tersedia.'; }); }
  }
  @override
  Widget build(BuildContext context) {
    if (role == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if(role=='suspended') return Scaffold(body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.lock_outline,size:54,color:Colors.red),const SizedBox(height:12),const Text('Akun dinonaktifkan oleh Admin KreditKu.',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('Silakan hubungi Admin melalui layanan resmi KreditKu jika Anda merasa ini adalah kekeliruan.'),const SizedBox(height:16),FilledButton(onPressed:()=>supabase.auth.signOut(),child:const Text('Keluar'))]))));
    return role == 'admin' ? AdminPage(warning: failure) : CustomerPage(warning: failure);
  }
}

class CustomerPage extends StatefulWidget {
  final String? warning;
  const CustomerPage({super.key, this.warning});
  @override State<CustomerPage> createState()=>_CustomerPageState();
}
class _CustomerPageState extends State<CustomerPage> with WidgetsBindingObserver {
  int tab=0;
  late Future<List<Map<String,dynamic>>> products;
  late Future<Map<String,dynamic>?> verification;
  late Future<bool> hasOpenCredit;
  late Future<bool> hasApprovedProductApplication;
  late Future<Map<String,dynamic>?> approvedApplication;
  String selectedBrand='SEMUA';
  bool customerProductsGridView=false;
  static const brands=['SEMUA','IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'];
  RealtimeChannel? notificationChannel;
  RealtimeChannel? applicationChannel;
  RealtimeChannel? productChannel;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    products=loadProducts(); verification=loadVerification(); hasOpenCredit=loadOpenCredit(); hasApprovedProductApplication=loadApprovedProductApplication(); approvedApplication=loadActiveApprovedApplication();
    final uid=supabase.auth.currentUser!.id;
    productChannel=supabase.channel('customer-products-live-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'products',callback:(_){if(!mounted)return;setState(()=>products=loadProducts());}).subscribe();
    applicationChannel=supabase.channel('customer-applications-live-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'credit_applications',filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:uid),callback:(_){if(!mounted)return;setState(() {hasOpenCredit=loadOpenCredit();hasApprovedProductApplication=loadApprovedProductApplication();approvedApplication=loadActiveApprovedApplication();});}).subscribe();
    notificationChannel=supabase.channel('customer-floating-notifications-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'customer_notifications',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:uid),
        callback:(payload){if(!mounted)return;final row=payload.newRecord;ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior:SnackBarBehavior.floating,duration:const Duration(seconds:5),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text((row['title']??'Notifikasi KreditKu').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),Text((row['message']??'Ada pembaruan untuk akun Anda.').toString())]),action:SnackBarAction(label:'Buka',onPressed:()=>setState(()=>tab=4))));}).subscribe();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&mounted){setState(()=>products=loadProducts());}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);final ch=notificationChannel;if(ch!=null)supabase.removeChannel(ch);final ac=applicationChannel;if(ac!=null)supabase.removeChannel(ac);final pc=productChannel;if(pc!=null)supabase.removeChannel(pc);super.dispose();}
  Future<List<Map<String,dynamic>>> loadProducts() async=>List<Map<String,dynamic>>.from(await supabase.from('products').select().eq('is_active',true).gt('stock',0).order('brand'));
  Future<Map<String,dynamic>?> loadVerification() async=>await supabase.from('customer_verifications').select().eq('customer_id',supabase.auth.currentUser!.id).maybeSingle();
  Future<bool> loadApprovedProductApplication() async {
    final rows=await supabase.from('credit_applications').select('id').eq('customer_id',supabase.auth.currentUser!.id).eq('status','approved').limit(1);
    return (rows as List).isNotEmpty;
  }
  Future<Map<String,dynamic>?> loadActiveApprovedApplication() async => await supabase.from('credit_applications').select('*,down_payment_submissions(*)').eq('customer_id',supabase.auth.currentUser!.id).eq('status','approved').order('created_at',ascending:false).limit(1).maybeSingle();
  Future<bool> loadOpenCredit() async {
    final uid=supabase.auth.currentUser!.id;
    final pending=await supabase.from('credit_applications').select('id').eq('customer_id',uid).inFilter('status',['submitted','reviewing']).limit(1);
    if((pending as List).isNotEmpty)return true;
    final contracts=List<Map<String,dynamic>>.from(await supabase.from('credit_contracts').select('id,installments(amount_due,amount_paid),credit_applications(status)').eq('customer_id',uid));
    for(final contract in contracts){
      final application=contract['credit_applications'] as Map<String,dynamic>?;
      if(application?['status']=='cancelled')continue;
      final installments=List<Map<String,dynamic>>.from(contract['installments']??[]);
      if(installments.any((i)=>((i['amount_paid'] as num?)??0)<((i['amount_due'] as num?)??0)))return true;
    }
    return false;
  }
  Future<void> refresh() async{setState((){products=loadProducts();verification=loadVerification();hasOpenCredit=loadOpenCredit();hasApprovedProductApplication=loadApprovedProductApplication();approvedApplication=loadActiveApprovedApplication();});await Future.wait([products,verification,hasOpenCredit,hasApprovedProductApplication,approvedApplication]);}
  Widget _home(){
    return ListView(padding:const EdgeInsets.all(16),children:[
      const PromoBanner(),
      const SizedBox(height:16),
      const Text('Layanan KreditKu',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      const SizedBox(height:10),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,mainAxisSpacing:10,crossAxisSpacing:10,childAspectRatio:1.28,children:[
        _homeTile(Icons.assignment_outlined,'Isi Pengajuan','Verifikasi data diri',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification()))),
        _homeTile(Icons.fact_check_outlined,'Cek Status','Lihat hasil pengajuan',()=>setState(()=>tab=1)),
        _homeTile(Icons.account_balance_wallet_outlined,'Metode Pembayaran','Lihat pembayaran pengajuan',()=>setState(()=>tab=3)),
        _homeTile(Icons.account_balance_wallet_outlined,'Bayar / Cicilan','Pengajuan dan pembayaran',()=>setState(()=>tab=3)),
      ]),
      const SizedBox(height:16),
      FutureBuilder<Map<String,dynamic>?>(future:verification,builder:(context,snap){
        final row=snap.data; final status=(row?['status']??'belum').toString();
        if(status=='approved')return Card(color:Colors.green.shade50,child:const ListTile(leading:Icon(Icons.verified,color:Colors.green,size:30),title:Text('Data Anda telah terverifikasi'),subtitle:Text('Silakan pilih produk untuk melanjutkan.')));
        if(status=='pending'||status=='reviewing')return Card(child:const ListTile(leading:Icon(Icons.hourglass_top,color:Colors.orange),title:Text('Verifikasi sedang diproses'),subtitle:Text('Tim Admin sedang memeriksa data Anda.')));
        return Card(child:ListTile(leading:const Icon(Icons.info_outline),title:Text(status=='rejected'?'Data perlu diperbaiki':'Mulai pengajuan Anda'),subtitle:Text(status=='rejected'?(row?['admin_note']??'Silakan periksa kembali data Anda.').toString():'Isi pengajuan data diri agar dapat memilih produk.'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification()))));
      }),
    ]);
  }
  Widget _homeTile(IconData icon,String title,String subtitle,VoidCallback action)=>Card(clipBehavior:Clip.antiAlias,elevation:2,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),child:InkWell(borderRadius:BorderRadius.circular(18),onTap:action,child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFFEAF4FF),Color(0xFFFFFFFF)])),padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:44,height:44,decoration:BoxDecoration(color:const Color(0xFF145DA0),borderRadius:BorderRadius.circular(13)),child:Icon(icon,size:25,color:Colors.white)),const SizedBox(height:10),Text(title,style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF12345A))),Text(subtitle,style:const TextStyle(fontSize:11,color:Colors.black54))]))));
  Future<void> cancelApprovedApplication(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Batalkan pengajuan?'),content:const Text('Pengajuan akan ditandai dibatalkan oleh pelanggan. Setelah dibatalkan, Anda dapat memilih produk dan mengajukan kembali.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Ya, batalkan'))]));
    if(yes!=true)return;
    try{final sub=await supabase.from('down_payment_submissions').select('id').eq('application_id',row['id']).maybeSingle();if(sub!=null){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan tidak dapat dibatalkan karena konfirmasi pembayaran uang muka sudah dikirim.')));return;}await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'customer'}).eq('id',row['id']).eq('status','approved');if(mounted){await refresh();ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan dibatalkan. Anda sekarang dapat mengajukan produk kembali.')));}}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat dibatalkan. Silakan coba lagi.')));}
  }
  Widget _statusPage()=>FutureBuilder<Map<String,dynamic>?>(future:verification,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return const Center(child:Text('Status belum dapat dimuat. Periksa koneksi lalu coba lagi.'));
    final row=snap.data;
    if(row==null)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.assignment_outlined,size:48),const Text('Anda belum mengisi pengajuan verifikasi.'),FilledButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification())),child:const Text('Isi Pengajuan'))]));
    final status=(row['status']??'pending').toString();
    final approved=status=='approved', rejected=status=='rejected';
    return ListView(padding:const EdgeInsets.all(18),children:[
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[Icon(approved?Icons.verified:rejected?Icons.error_outline:Icons.hourglass_top,color:approved?Colors.green:rejected?Colors.red:Colors.orange,size:48),const SizedBox(height:8),Text(approved?'Data Anda telah terverifikasi dan disetujui':rejected?'Data perlu diperbaiki':'Pengajuan sedang diverifikasi',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:8),Text(approved?'Silakan pilih produk untuk melanjutkan.':(row['admin_note']??'Admin sedang melakukan pemeriksaan data.').toString(),textAlign:TextAlign.center)]))),
      ListTile(title:const Text('Nama lengkap'),subtitle:Text(row['full_name'].toString())),
      ListTile(title:const Text('Nomor HP'),subtitle:Text(row['phone'].toString())),
      ListTile(title:const Text('Status'),subtitle:Text(status.toUpperCase())),
      FutureBuilder<Map<String,dynamic>?>(future:approvedApplication,builder:(context,appSnap){
        if(appSnap.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:Center(child:CircularProgressIndicator()));
        final app=appSnap.data; final submissions=List<Map<String,dynamic>>.from(app?['down_payment_submissions']??[]); final paymentSubmitted=submissions.isNotEmpty;
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(approved&&app==null)FilledButton.icon(onPressed:()=>setState(()=>tab=2),icon:const Icon(Icons.phone_android),label:const Text('Pilih Produk')),
          if(approved&&app!=null)Wrap(spacing:8,runSpacing:8,children:[
            OutlinedButton.icon(onPressed:paymentSubmitted?null:()=>cancelApprovedApplication(app),icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pengajuan')),
            FilledButton.icon(onPressed:()=>setState(()=>tab=3),icon:const Icon(Icons.payment),label:const Text('Bayar Sekarang')),
          ]),
          if(approved&&paymentSubmitted)const Padding(padding:EdgeInsets.only(top:6),child:Text('Konfirmasi uang muka sudah dikirim. Pembatalan dinonaktifkan agar pembayaran yang sedang diperiksa tidak terputus.',style:TextStyle(fontSize:12,color:Colors.black54))),
        ]);
      }),      if(rejected)OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification())),child:const Text('Perbaiki Data')),
    ]);
  });
  Widget _productsPage()=>FutureBuilder<List<Map<String,dynamic>>>(future:products,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return Center(child:TextButton(onPressed:()=>setState(()=>products=loadProducts()),child:const Text('Muat ulang katalog')));
    final rows=snap.data??[];
    final filtered=selectedBrand=='SEMUA'?rows:rows.where((p)=>(p['brand']??'').toString().toUpperCase()==selectedBrand).toList();
    return FutureBuilder<List<dynamic>>(future:Future.wait<dynamic>([verification,hasOpenCredit]),builder:(context,vs){
      if(vs.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      final v=vs.data?[0] as Map<String,dynamic>?;
      final verified=v?['status']=='approved';
      final locked=vs.data?[1] as bool? ?? false;
      return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(14),children:[
        const PromoBanner(),const SizedBox(height:12),
        Row(children:[const Expanded(child:Text('Katalog handphone',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),IconButton.filledTonal(tooltip:customerProductsGridView?'Tampilan daftar':'Tampilan dua kolom',onPressed:()=>setState(()=>customerProductsGridView=!customerProductsGridView),icon:Icon(customerProductsGridView?Icons.view_list:Icons.grid_view))]),
        Text(verified?'Lihat referensi produk dan pilih handphone yang Anda inginkan.':'Katalog dapat dilihat sebagai referensi. Pengajuan aktif setelah verifikasi awal disetujui.',style:const TextStyle(color:Colors.black54)),
        if(locked)const Card(child:ListTile(leading:Icon(Icons.lock_clock,color:Colors.orange),title:Text('Pengajuan sedang berjalan'),subtitle:Text('Pengajuan baru terbuka kembali setelah seluruh cicilan sebelumnya lunas.'))),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:selectedBrand,decoration:const InputDecoration(labelText:'Kategori merek HP',border:OutlineInputBorder()),items:brands.map((b)=>DropdownMenuItem(value:b,child:Text(b=='SEMUA'?'Semua merek':b))).toList(),onChanged:(v)=>setState(()=>selectedBrand=v??'SEMUA')),
        const SizedBox(height:10),
        if(filtered.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('Belum ada produk tersedia.',textAlign:TextAlign.center)),
        if(customerProductsGridView)
          GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:filtered.length,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:.66),itemBuilder:(context,index){
            final p=filtered[index];
            return Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Expanded(child:(p['image_path']??'').toString().isEmpty?const Icon(Icons.phone_android,size:54):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image,size:40))),
              Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${p['brand']} ${p['model']}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
                Text(money(p['cash_price']),style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.bold)),
                Text('Uang muka mulai ${money(p['down_payment'])}',style:const TextStyle(fontSize:11)),
                const SizedBox(height:5),
                SizedBox(width:double.infinity,child:FilledButton(onPressed:!verified||locked?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ApplyPage(product:p))).then((_)=>refresh()),child:Text(!verified?'Verifikasi dahulu':locked?'Cicilan berjalan':'Ajukan'))),
              ]))
            ]));
          })
        else ...filtered.map((p)=>Card(clipBehavior:Clip.antiAlias,child:Padding(padding:const EdgeInsets.all(12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          SizedBox(width:105,height:120,child:(p['image_path']??'').toString().isEmpty?const Icon(Icons.phone_android,size:52):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${p['brand']} ${p['model']}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
            Text('Harga: ${money(p['cash_price'])}'),Text('Uang muka awal: ${money(p['down_payment'])} • Bunga flat: ${p['monthly_flat_interest']}%'),
            const SizedBox(height:8),SizedBox(width:double.infinity,child:FilledButton(onPressed:!verified||locked?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ApplyPage(product:p))).then((_)=>refresh()),child:Text(!verified?'Verifikasi dahulu':locked?'Cicilan berjalan':'Pilih produk & ajukan'))),
          ]))
        ])))),
      ]));
    });
  });
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('KreditKu'),actions:[if(tab!=0)IconButton(tooltip:'Beranda',onPressed:()=>setState(()=>tab=0),icon:const Icon(Icons.home_outlined)),IconButton(tooltip:'Notifikasi',onPressed:()=>setState(()=>tab=5),icon:const Icon(Icons.notifications_outlined)),IconButton(onPressed:refresh,icon:const Icon(Icons.refresh)),IconButton(onPressed:()=>supabase.auth.signOut(),icon:const Icon(Icons.logout))]),
    body:brandedBackground(tab==0?_home():tab==1?Container(color:const Color(0xFFF4F8FD),child:_statusPage()):tab==2?_productsPage():tab==3?const CustomerHistory():tab==4?const CustomerProfile():const CustomerNotificationsPage()),
    floatingActionButton:tab==0?FloatingActionButton.extended(
      onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const LiveChatPage(isAdmin:false))),
      icon:const Icon(Icons.chat_bubble_outline),label:const Text('Chat Admin'),
    ):null,
    bottomNavigationBar:NavigationBar(
      selectedIndex: const [0,2,4,5].contains(tab) ? [0,2,4,5].indexOf(tab) : 0,
      onDestinationSelected:(index)=>setState(()=>tab=[0,2,4,5][index]),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'Beranda'),
        NavigationDestination(icon:Icon(Icons.phone_android_outlined),selectedIcon:Icon(Icons.phone_android),label:'Produk'),
        NavigationDestination(icon:Icon(Icons.person_outline),selectedIcon:Icon(Icons.person),label:'Profil'),
        NavigationDestination(icon:Icon(Icons.notifications_outlined),selectedIcon:Icon(Icons.notifications),label:'Notifikasi'),
      ],
    ),
  );
}

class PreVerificationPage extends StatefulWidget {
  const PreVerificationPage({super.key});
  @override State<PreVerificationPage> createState()=>_PreVerificationPageState();
}
class _PreVerificationPageState extends State<PreVerificationPage>{
  final name=TextEditingController(),phone=TextEditingController(),address=TextEditingController(),job=TextEditingController(),salary=TextEditingController(),emergencyName=TextEditingController(),emergencyPhone=TextEditingController();
  XFile? ktp,kk,slip;
  bool busy=false,locked=false;String? error;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{try{final p=await supabase.from('profiles').select('full_name,phone').eq('id',supabase.auth.currentUser!.id).single();name.text=(p['full_name']??'').toString();phone.text=(p['phone']??'').toString();final old=await supabase.from('customer_verifications').select().eq('customer_id',supabase.auth.currentUser!.id).maybeSingle();if(old!=null&&old['status']!='rejected'){locked=true;} if(old!=null&&old['status']=='rejected'){name.text=old['full_name']??name.text;phone.text=old['phone']??phone.text;address.text=old['residential_address']??'';job.text=old['occupation']??'';salary.text=old['monthly_salary'].toString();emergencyName.text=old['emergency_contact_name']??'';emergencyPhone.text=old['emergency_contact_phone']??'';}}catch(_){}if(mounted)setState((){});}
  Future<void> _pick(String type)async{final f=await pickApplicationPhoto(context);if(f==null)return;setState(()=>type=='ktp'?ktp=f:type=='kk'?kk=f:slip=f);}
  Future<void> _submit()async{
    if(locked){setState(()=>error='Pengajuan data diri sudah dikirim.');return;}
    if([name,phone,address,job,salary,emergencyName,emergencyPhone].any((x)=>x.text.trim().isEmpty)){setState(()=>error='Lengkapi seluruh data diri terlebih dahulu.');return;}
    final pay=double.tryParse(salary.text.replaceAll('.','').replaceAll(',',''));if(pay==null||pay<=0){setState(()=>error='Masukkan penghasilan bulanan yang valid.');return;}
    if(ktp==null||kk==null||slip==null){setState(()=>error='Foto KTP, KK, dan slip gaji wajib diunggah.');return;}
    setState(()=>busy=true);try{
      final uid=supabase.auth.currentUser!.id,stamp=DateTime.now().millisecondsSinceEpoch.toString();
      final files={'ktp':ktp!,'kk':kk!,'slip_gaji':slip!};final paths=<String,String>{};
      for(final e in files.entries){final path='$uid/preverification_${e.key}_$stamp.jpg';await supabase.storage.from('private-documents').upload(path,File(e.value.path),fileOptions:const FileOptions(contentType:'image/jpeg'));paths[e.key]=path;}
      await supabase.from('customer_verifications').upsert({'customer_id':uid,'full_name':name.text.trim(),'phone':phone.text.trim(),'residential_address':address.text.trim(),'occupation':job.text.trim(),'monthly_salary':pay,'emergency_contact_name':emergencyName.text.trim(),'emergency_contact_phone':emergencyPhone.text.trim(),'ktp_path':paths['ktp'],'family_card_path':paths['kk'],'salary_slip_path':paths['slip_gaji'],'status':'pending','admin_note':'','reviewed_by':null,'reviewed_at':null},onConflict:'customer_id');
      await supabase.from('profiles').update({'full_name':name.text.trim(),'phone':phone.text.trim()}).eq('id',uid);
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan verifikasi berhasil dikirim. Silakan cek status secara berkala.')));Navigator.pop(context);}
    }catch(e){if(mounted)setState(()=>error='Pengajuan belum berhasil dikirim. Periksa koneksi dan foto dokumen.');}
    if(mounted)setState(()=>busy=false);
  }
  @override void dispose(){for(final x in [name,phone,address,job,salary,emergencyName,emergencyPhone]){x.dispose();}super.dispose();}
  Widget _field(TextEditingController c,String label,{TextInputType type=TextInputType.text,int lines=1})=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,keyboardType:type,maxLines:lines,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  Widget _upload(String label,String type,XFile? file)=>Padding(padding:const EdgeInsets.only(bottom:9),child:OutlinedButton.icon(onPressed:busy?null:()=>_pick(type),icon:const Icon(Icons.upload_file),label:Text(file==null?'Upload $label':'$label: ${file.name}')));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Isi Pengajuan Verifikasi')),body:locked?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.lock_outline,size:54,color:Color(0xFF145DA0)),const Text('Pengajuan data diri sudah terkirim',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const Text('Menu pengajuan dikunci agar data tidak dikirim berulang. Pantau hasilnya melalui Cek Status.',textAlign:TextAlign.center),const SizedBox(height:12),FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('Kembali'))]))) : ListView(padding:const EdgeInsets.all(18),children:[
    const Text('Lengkapi data diri untuk verifikasi awal. Data alamat pengiriman, pilihan HP, uang muka, dan pembayaran diisi setelah disetujui.',style:TextStyle(color:Colors.black54)),
    const SizedBox(height:14),_field(name,'Nama lengkap'),_field(phone,'Nomor HP',type:TextInputType.phone),_field(address,'Alamat domisili',lines:2),_field(job,'Pekerjaan'),_field(salary,'Penghasilan per bulan (Rp)',type:TextInputType.number),_field(emergencyName,'Nama kontak darurat'),_field(emergencyPhone,'Nomor kontak darurat',type:TextInputType.phone),
    const Divider(height:24),const Text('Dokumen verifikasi',style:TextStyle(fontWeight:FontWeight.bold)),_upload('Foto KTP','ktp',ktp),_upload('Foto Kartu Keluarga','kk',kk),_upload('Foto slip gaji','slip',slip),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),const SizedBox(height:10),FilledButton(onPressed:busy?null:_submit,child:busy?const CircularProgressIndicator():const Text('Kirim untuk Verifikasi')),
  ]));
}
class CustomerNotificationsPage extends StatefulWidget {
  const CustomerNotificationsPage({super.key});
  @override State<CustomerNotificationsPage> createState()=>_CustomerNotificationsPageState();
}
class _CustomerNotificationsPageState extends State<CustomerNotificationsPage> {
  late Future<List<Map<String,dynamic>>> items;
  RealtimeChannel? channel;
  Future<List<Map<String,dynamic>>> load() async =>
    List<Map<String,dynamic>>.from(await supabase.from('customer_notifications').select('*')
      .eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false).limit(100));
  @override void initState(){
    super.initState();items=load();
    channel=supabase.channel('customer-notification-center-${supabase.auth.currentUser!.id}')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'customer_notifications',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:supabase.auth.currentUser!.id),
        callback:(_){if(mounted)setState(()=>items=load());}).subscribe();
  }
  @override void dispose(){final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  Future<void> openMessage(Map<String,dynamic> row) async {
    if(row['read_at']==null){
      try{await supabase.from('customer_notifications').update({'read_at':DateTime.now().toIso8601String()}).eq('id',row['id']);}catch(_){}
    }
    if(!mounted)return;
    showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text((row['title']??'Pesan KreditKu').toString()),
      content:Text((row['message']??'').toString()),
      actions:[FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Mengerti'))],
    ));
    setState(()=>items=load());
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:items,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>items=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang pesan')));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada pesan. Informasi pengajuan, pembayaran, dan pengiriman akan tampil di sini.',textAlign:TextAlign.center)));
      return RefreshIndicator(onRefresh:()async{setState(()=>items=load());await items;},child:ListView(padding:const EdgeInsets.all(12),children:[
        const Padding(padding:EdgeInsets.all(8),child:Text('Pesan dan notifikasi KreditKu',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
        ...rows.map((r)=>Card(child:ListTile(
          leading:CircleAvatar(backgroundColor:r['read_at']==null?const Color(0xFFE5F1FF):Colors.grey.shade200,
            child:Icon(r['notification_type']=='shipping'?Icons.local_shipping:r['notification_type']=='payment'?Icons.payments:Icons.notifications_active,color:const Color(0xFF145DA0))),
          title:Text((r['title']??'Notifikasi').toString(),style:TextStyle(fontWeight:r['read_at']==null?FontWeight.bold:FontWeight.normal)),
          subtitle:Text((r['message']??'').toString(),maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:r['read_at']==null?const Icon(Icons.circle,size:10,color:Color(0xFF145DA0)):const Icon(Icons.chevron_right),
          onTap:()=>openMessage(r),
        ))),
      ]));
    });
}


class CustomerContractApprovalPage extends StatefulWidget {
  final Map<String,dynamic> contract;
  const CustomerContractApprovalPage({super.key,required this.contract});
  @override State<CustomerContractApprovalPage> createState()=>_CustomerContractApprovalPageState();
}
class _CustomerContractApprovalPageState extends State<CustomerContractApprovalPage> {
  final signedName=TextEditingController();
  bool consent=false,busy=false,loading=true;
  String customerName='';
  String? error;
  bool get alreadySigned=>widget.contract['contract_status']=='signed'||widget.contract['contract_status']=='legacy';
  @override void initState(){super.initState();_loadCustomer();}
  Future<void> _loadCustomer()async{
    try{final p=await supabase.from('profiles').select('full_name').eq('id',supabase.auth.currentUser!.id).single();customerName=(p['full_name']??'').toString();}catch(_){}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> _accept()async{
    if(!consent){setState(()=>error='Centang persetujuan kontrak terlebih dahulu.');return;}
    if(signedName.text.trim().toLowerCase()!=customerName.trim().toLowerCase()){
      setState(()=>error='Nama tanda tangan harus sama dengan nama lengkap pada akun Anda.');return;
    }
    setState(()=>busy=true);
    try{
      await supabase.from('credit_contracts').update({
        'contract_status':'signed','signed_name':signedName.text.trim(),
        'accepted_at':DateTime.now().toIso8601String(),'accepted_by':supabase.auth.currentUser!.id,
      }).eq('id',widget.contract['id']).eq('contract_status','pending_signature');
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan kontrak berhasil disimpan.')));Navigator.pop(context,true);}
    }on PostgrestException catch(e){if(mounted)setState(()=>error='Kontrak belum dapat disetujui: ${e.message}');}
    catch(_){if(mounted)setState(()=>error='Persetujuan kontrak gagal disimpan. Periksa koneksi lalu coba lagi.');}
    if(mounted)setState(()=>busy=false);
  }
  @override void dispose(){signedName.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final c=widget.contract;
    final snapshot=c['terms_snapshot'] is Map?Map<String,dynamic>.from(c['terms_snapshot'] as Map):<String,dynamic>{};
    final product=(snapshot['product']??((c['products']?['brand']??'').toString()+' '+(c['products']?['model']??'').toString())).toString();
    return Scaffold(appBar:AppBar(title:const Text('Kontrak Cicilan Digital')),
      body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Center(child:KreditKuLogo(size:70)),const SizedBox(height:12),
          const Center(child:Text('KONTRAK PEMBIAYAAN CICILAN',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17),textAlign:TextAlign.center)),
          const Divider(height:24),
          _line('Nomor pengajuan',(snapshot['order_number']??c['application_id']??'-').toString()),
          _line('Produk',product),_line('Harga tunai',money(c['cash_price'])),
          _line('Uang muka',money(c['down_payment'])),_line('Pokok pembiayaan',money(c['principal_after_dp'])),
          _line('Bunga flat per bulan','${c['monthly_flat_interest']}%'),
          _line('Tenor','${c['tenor_months']} bulan'),
          _line('Total bunga',money(c['total_interest'])),_line('Total pembayaran',money(c['total_payable'])),
          _line('Cicilan per bulan',money(c['monthly_installment'])),
          const Divider(height:24),
          const Text('Pernyataan persetujuan',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          const Text('Saya menyatakan telah membaca dan memahami rincian harga, uang muka, bunga, tenor, jumlah cicilan, dan total kewajiban pembayaran yang tercantum dalam kontrak ini. Saya menyetujui rincian tersebut secara sadar dan tanpa paksaan.'),
          if(alreadySigned)...[
            const SizedBox(height:14),const Chip(avatar:Icon(Icons.verified,color:Colors.green),label:Text('Telah disetujui pelanggan')),
            _line('Nama persetujuan',(c['signed_name']??'-').toString()),
            _line('Waktu persetujuan',c['accepted_at']==null?'-':DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(c['accepted_at'].toString()).toLocal())),
          ]else...[
            const SizedBox(height:12),
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui kontrak cicilan ini')),
            TextField(controller:signedName,enabled:!busy,decoration:InputDecoration(labelText:'Ketik nama lengkap sebagai tanda tangan',hintText:customerName,border:const OutlineInputBorder())),
            if(error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(error!,style:const TextStyle(color:Colors.red))),
            const SizedBox(height:14),
            SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:_accept,icon:const Icon(Icons.draw),label:Text(busy?'Menyimpan persetujuan...':'Setujui & Tanda Tangani Kontrak'))),
          ],
        ]))),
      ]));
  }
  Widget _line(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(flex:5,child:Text(label,style:const TextStyle(color:Colors.black54))),Expanded(flex:6,child:Text(value,style:const TextStyle(fontWeight:FontWeight.w600)))]));
}

class CustomerHistory extends StatefulWidget {
  const CustomerHistory({super.key});
  @override
  State<CustomerHistory> createState() => _CustomerHistoryState();
}
class _CustomerHistoryState extends State<CustomerHistory> {
  late Future<List<Map<String,dynamic>>> apps;
  RealtimeChannel? channel;
  RealtimeChannel? paymentChannel;
  RealtimeChannel? dokuChannel;
  final Map<String,String> previousStatuses = {};
  Future<List<Map<String,dynamic>>> applications() async {
    final uid=supabase.auth.currentUser!.id;
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_applications').select('*').eq('customer_id',uid).order('created_at',ascending:false));
    if(rows.isEmpty)return rows;
    final productIds=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final products=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',productIds));
    final productMap={for(final p in products)p['id'].toString():p};
    final appIds=rows.map((r)=>r['id'].toString()).toList();
    final subs=List<Map<String,dynamic>>.from(await supabase.from('down_payment_submissions').select('*').inFilter('application_id',appIds).order('created_at',ascending:false));
    List<Map<String,dynamic>> dokuPayments=[];
    try {
      dokuPayments=List<Map<String,dynamic>>.from(await supabase.from('doku_payment_transactions')
        .select('id,application_id,status,transaction_type,created_at')
        .eq('customer_id',uid).eq('transaction_type','down_payment')
        .inFilter('application_id',appIds).order('created_at',ascending:false));
    } catch (_) {}
    for(final r in rows){
      r['products']=productMap[r['product_id'].toString()];
      r['down_payment_submissions']=subs.where((d)=>d['application_id'].toString()==r['id'].toString()).toList();
      r['doku_payment_transactions']=dokuPayments.where((d)=>d['application_id'].toString()==r['id'].toString()).toList();
    }
    return rows;
  }
  Future<List<Map<String,dynamic>>> contracts() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_contracts').select('*, installments(*)').eq('customer_id',supabase.auth.currentUser!.id).order('approved_at',ascending:false));
    if(rows.isEmpty)return rows;
    final ids=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final ps=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',ids));
    final map={for(final p in ps)p['id'].toString():p};
    for(final r in rows){r['products']=map[r['product_id'].toString()];}
    return rows;
  }
  Future<Map<String,dynamic>> _loadCicilanData() async {
    final result=await Future.wait([
      contracts(),
      supabase.from('down_payment_submissions').select('application_id,status,created_at,payment_method').eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false),
      supabase.from('payments').select('*').eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false),
    ]);
    final all=List<Map<String,dynamic>>.from(result[0] as List);
    final downPayments=List<Map<String,dynamic>>.from(result[1] as List);
    final paymentRows=List<Map<String,dynamic>>.from(result[2] as List);
    final verifiedApps=downPayments.where((p)=>p['status']=='verified').map((p)=>p['application_id'].toString()).toSet();
    return {'contracts':all,'active_contracts':all.where((c)=>verifiedApps.contains(c['application_id'].toString())).toList(),'down_payments':downPayments,'payments':paymentRows};
  }
  Future<void> showDigitalReceipt({required String title,required String receiptNo,required String amount,required String method,required String date,required String status}) async {
    final receipt='KUITANSI DIGITAL KREDITKU\n'+title+'\nNo. kuitansi: '+receiptNo+'\nNominal: '+amount+'\nMetode: '+method+'\nTanggal: '+date+'\nStatus: '+status+'\nTerima kasih telah melakukan pembayaran.';
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Row(children:[Icon(Icons.receipt_long,color:Color(0xFF145DA0)),SizedBox(width:8),Text('Kuitansi Digital')]),
      content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Center(child:KreditKuLogo(size:54)),const SizedBox(height:12),
        Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),const Divider(),
        _receiptLine('No. kuitansi',receiptNo),_receiptLine('Nominal',amount),
        _receiptLine('Metode',method),_receiptLine('Tanggal',date),_receiptLine('Status',status),
        const Divider(),const Text('Pembayaran tercatat di sistem KreditKu.',style:TextStyle(color:Colors.black54,fontSize:12)),
      ])),
      actions:[
        TextButton.icon(onPressed:()=>Clipboard.setData(ClipboardData(text:receipt)),icon:const Icon(Icons.copy),label:const Text('Salin kuitansi')),
        FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup')),
      ],
    ));
  }
  Widget _receiptLine(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:108,child:Text(label,style:const TextStyle(color:Colors.black54))),Expanded(child:SelectableText(value,style:const TextStyle(fontWeight:FontWeight.w600)))]));
  @override
  void initState() {
    super.initState();
    apps = applications();
    channel = supabase.channel('customer-applications-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'credit_applications',
        callback: (payload) {
          final id = (payload.newRecord['id'] ?? payload.oldRecord['id'] ?? '').toString();
          final next = (payload.newRecord['status'] ?? '').toString();
          final before = previousStatuses[id];
          if (mounted) {
            setState(() => apps = applications());
            if (next == 'approved' && before != 'approved') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) showDialog<void>(context: context, builder: (ctx) => AlertDialog(
                  title: const Text('Pengajuan disetujui'),
                  content: const Text('Selamat, pengajuan cicilan Anda telah disetujui. Silakan lakukan pembayaran uang muka agar produk segera dikirim.'),
                  actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mengerti'))],
                ));
              });
            }
          }
        }).subscribe();
    paymentChannel = supabase.channel('customer-down-payment-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'down_payment_submissions',
        callback: (_) { if (mounted) setState(() => apps = applications()); }).subscribe();
    dokuChannel = supabase.channel('customer-doku-payment-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'doku_payment_transactions',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'customer_id', value: supabase.auth.currentUser!.id),
        callback: (_) { if (mounted) setState(() => apps = applications()); }).subscribe();
  }
  @override
  void dispose() {
    final c = channel;
    if (c != null) supabase.removeChannel(c);
    final p = paymentChannel;
    if (p != null) supabase.removeChannel(p);
    final d = dokuChannel;
    if (d != null) supabase.removeChannel(d);
    super.dispose();
  }
  Future<void> cancelApplication(Map<String,dynamic> row) async {
    final yes = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Batalkan pengajuan?'),
      content:const Text('Pengajuan yang sudah disetujui hanya dapat dibatalkan sebelum konfirmasi pembayaran uang muka dikirim.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Ya, batalkan'))],
    ));
    if(yes!=true)return;
    try {
      await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'customer'}).eq('id',row['id']).eq('status','approved');
      if(mounted){setState(()=>apps=applications());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan berhasil dibatalkan.')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat dibatalkan.'))); }
  }
  Future<void> payDownPayment(Map<String,dynamic> row) async {
    try {
      final contract=await supabase.from('credit_contracts').select('*, installments(*)').eq('application_id',row['id']).maybeSingle();
      if(contract==null){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Kontrak cicilan belum tersedia. Hubungi Admin KreditKu.')));
        return;
      }
      if(contract['contract_status']!='signed'&&contract['contract_status']!='legacy'){
        if(!mounted)return;
        await Navigator.push(context,MaterialPageRoute(builder:(_)=>CustomerContractApprovalPage(contract:Map<String,dynamic>.from(contract))));
        if(!mounted)return;
        final refreshed=await supabase.from('credit_contracts').select('contract_status').eq('id',contract['id']).maybeSingle();
        if(refreshed?['contract_status']!='signed'&&refreshed?['contract_status']!='legacy'){
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Silakan setujui kontrak cicilan terlebih dahulu sebelum membayar uang muka.')));
          return;
        }
      }
      await _startDokuPayment(transactionType:'down_payment',applicationId:row['id'].toString());
    } on PostgrestException catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pembayaran belum dapat dibuat: ${e.message}')));
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pembayaran belum dapat dibuat: ${e.toString().replaceFirst('Exception: ','')}')));
    }
  }

  Future<void> _startDokuPayment({required String transactionType,String? applicationId,String? installmentId,String? downPaymentSubmissionId}) async {
    try {
      final response=await supabase.functions.invoke('doku-create-payment',body:{
        'transaction_type':transactionType,
        if(applicationId!=null)'application_id':applicationId,
        if(installmentId!=null)'installment_id':installmentId,
        if(downPaymentSubmissionId!=null)'down_payment_submission_id':downPaymentSubmissionId,
      });
      final payload=response.data is Map?Map<String,dynamic>.from(response.data as Map):<String,dynamic>{};
      if(response.status>=400||payload['error']!=null) throw Exception((payload['error']??'Pembayaran DOKU Checkout belum dapat dibuat.').toString());
      final tx=Map<String,dynamic>.from(payload['transaction'] as Map);
      final checkoutUrl=(tx['payment_url']??'').toString();
      final uri=Uri.tryParse(checkoutUrl);
      if(uri==null||uri.scheme!='https'||uri.host.isEmpty) throw Exception('Tautan pembayaran DOKU tidak valid.');
      final opened=await launchUrl(uri,mode:LaunchMode.externalApplication);
      if(!opened) throw Exception('Halaman DOKU Checkout tidak dapat dibuka. Periksa koneksi internet lalu coba lagi.');
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Halaman DOKU Checkout dibuka. Setelah membayar, kembali ke KreditKu untuk melihat status pembayaran.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ',''))));
    }
  }

  Future<void> _showInstallmentPaymentMethods(Map<String,dynamic> contract,Map<String,dynamic> installment) async {
    await _startDokuPayment(transactionType:'installment',installmentId:installment['id'].toString());
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 2, child: Column(children: [
    const TabBar(tabs: [Tab(text:'Pengajuan'), Tab(text:'Cicilan')]),
    Expanded(child: TabBarView(children: [
      FutureBuilder<List<Map<String,dynamic>>>(future: apps, builder:(context,snap) {
        if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off,size:42),const Text('Data pengajuan belum dapat dimuat.'),Text(snap.error.toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:Colors.red)),TextButton.icon(onPressed:()=>setState(()=>apps=applications()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang'))])));
        final rows=snap.data??[];
        if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan.'));
        for (final r in rows) { previousStatuses[r['id'].toString()] = (r['status'] ?? '').toString(); }
        return RefreshIndicator(onRefresh:() async { setState(() => apps=applications()); await apps; }, child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r) {
          final productName=(r['products']?['brand']??'').toString()+' '+(r['products']?['model']??'').toString();
          final submissions=List<Map<String,dynamic>>.from(r['down_payment_submissions']??[]);
          final submission=submissions.isEmpty?null:submissions.first;
          final dokuPayments=List<Map<String,dynamic>>.from(r['doku_payment_transactions']??[]);
          final dokuPaid=dokuPayments.any((p)=>p['status']=='paid');
          final submissionVerified=submissions.any((p)=>p['status']=='verified');
          final downPaymentPaid=dokuPaid||submissionVerified;
          final approved=r['status']=='approved';
          return Card(child:InkWell(
            borderRadius:BorderRadius.circular(12),
            onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
              title:Text(productName),
              content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('No. Pesanan: ${r['order_number'] ?? '-'}',style:const TextStyle(fontWeight:FontWeight.bold)),
                Text('Status pengajuan: ${statusLabel(r['status'],r['cancellation_source'])}'),
                Text('Uang muka: ${money(r['proposed_down_payment'])}'),
                Text('Tenor: ${r['tenor_months']} bulan'),
                Text('Kurir: ${r['shipping_method']??'JNE (Reguler)'}'),
                Text('Status pengiriman: ${r['shipping_status']??'Di proses'}'),
                const Divider(),
                const Text('Alamat pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
                Text('${r['shipping_street']??'-'} No. ${r['shipping_house_number']??'-'}, RT/RW ${r['shipping_rt_rw']??'-'}'),
                Text('Kel. ${r['shipping_kelurahan']??'-'}, Kec. ${r['shipping_kecamatan']??'-'}'),
                Text('${r['shipping_city']??'-'} ${r['shipping_postal_code']??''}'),
              ])),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))],
            )),
            child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(productName,style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
            const SizedBox(height:4),Text('No. Pesanan: ${r['order_number'] ?? '-'}',style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w700)),
            const SizedBox(height:5),Text('Uang muka ${money(r['proposed_down_payment'])} • ${r['tenor_months']} bulan'),
            Text('Status pengajuan: ${statusLabel(r['status'],r['cancellation_source'])}',style:const TextStyle(fontWeight:FontWeight.w600)),
            Text('Kurir: ${r['shipping_method']??'JNE (Reguler)'} • Pengiriman: ${r['shipping_status']??'Di proses'}',style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600)),
            if(approved) ...[
              const SizedBox(height:8),
              const Text('Selamat pengajuan cicilan Anda telah disetujui. Silakan lakukan pembayaran uang muka agar produk segera dikirim.',style:TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600)),
              const SizedBox(height:10),
              Wrap(spacing:8,runSpacing:8,children:[
                OutlinedButton.icon(onPressed:submission==null?()=>cancelApplication(r):null,icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pengajuan')),
                FilledButton.icon(onPressed:downPaymentPaid?null:()=>payDownPayment(r),icon:const Icon(Icons.payment),label:Text(downPaymentPaid?'Pembayaran Lunas':'Bayar Sekarang')),
              ]),
              if(downPaymentPaid)const Padding(padding:EdgeInsets.only(top:6),child:Text('Pembayaran uang muka telah dikonfirmasi lunas oleh sistem. Tombol pembayaran dinonaktifkan.',style:TextStyle(fontSize:12,color:Colors.green,fontWeight:FontWeight.w600))),
              if(submission!=null&&!downPaymentPaid) ...[
                const SizedBox(height:8),
                Text(submission['status']=='rejected'?'Pembayaran uang muka perlu diperiksa kembali':'Konfirmasi pembayaran uang muka terkirim • Menunggu penyelesaian atau konfirmasi sistem. Tombol Bayar Sekarang tetap aktif.',style:const TextStyle(fontWeight:FontWeight.w600)),
                if(submission['payment_method']=='DOKU Checkout'&&submission['status']=='pending_review')
                  Align(alignment:Alignment.centerLeft,child:TextButton.icon(
                    onPressed:()=>setState(()=>apps=applications()),
                    icon:const Icon(Icons.refresh),label:const Text('Perbarui Status Pembayaran'),
                  )),
              ],
            ] else Text(statusLabel(r['status'],r['cancellation_source']))          ]))),
          );
        }).toList()));
      }),
      FutureBuilder<Map<String,dynamic>>(future: _loadCicilanData(), builder:(context,snap) {
        if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snap.hasError)return const Center(child:Text('Data cicilan dan pembayaran belum dapat dimuat. Tarik layar ke bawah untuk mencoba lagi.'));
        final data=snap.data??{};
        final contracts=List<Map<String,dynamic>>.from(data['contracts']??[]);
        final activeContracts=List<Map<String,dynamic>>.from(data['active_contracts']??[]);
        final downPayments=List<Map<String,dynamic>>.from(data['down_payments']??[]);
        final paymentRows=List<Map<String,dynamic>>.from(data['payments']??[]);
        final hasContent=contracts.isNotEmpty||downPayments.isNotEmpty||paymentRows.isNotEmpty;
        if(!hasContent)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada kontrak atau riwayat pembayaran. Informasi akan tampil setelah pengajuan disetujui.',textAlign:TextAlign.center)));
        return RefreshIndicator(onRefresh:() async {setState(()=>apps=applications());},child:ListView(padding:const EdgeInsets.all(12),children:[
          if(contracts.isNotEmpty)...[
            const Padding(padding:EdgeInsets.all(4),child:Text('Kontrak cicilan digital',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...contracts.map((contract){
              final signed=contract['contract_status']=='signed'||contract['contract_status']=='legacy';
              return Card(child:ListTile(
                leading:Icon(signed?Icons.verified_user:Icons.draw,color:signed?Colors.green:const Color(0xFF145DA0)),
                title:Text((contract['products']?['brand']??'').toString()+' '+(contract['products']?['model']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
                subtitle:Text(signed?'Kontrak telah disetujui pelanggan':'Menunggu persetujuan kontrak • '+money(contract['monthly_installment'])+' per bulan'),
                trailing:const Icon(Icons.chevron_right),
                onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CustomerContractApprovalPage(contract:contract))).then((_) {if(mounted)setState(()=>apps=applications());}),
              ));
            }),
          ],
          if(activeContracts.isNotEmpty)...[
            const Padding(padding:EdgeInsets.fromLTRB(4,14,4,8),child:Text('Jadwal cicilan aktif',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...activeContracts.map((c) {
              final installments=List<Map<String,dynamic>>.from(c['installments']??[])..sort((x,y)=>(x['installment_number'] as int).compareTo(y['installment_number'] as int));
              return Card(child:ExpansionTile(title:Text((c['products']?['brand']??'').toString()+' '+(c['products']?['model']??'').toString()),subtitle:Text(money(c['monthly_installment'])+' per bulan'),children:[
                ListTile(title:Text('Total: '+money(c['total_payable'])),subtitle:Text('Uang muka: '+money(c['down_payment'])+' • Tenor '+c['tenor_months'].toString()+' bulan')),
                ...installments.map((i)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[ListTile(dense:true,title:Text('Cicilan '+i['installment_number'].toString()+' • Jatuh tempo '+i['due_date'].toString()),subtitle:Text('Tagihan '+money(i['amount_due'])+' • Dibayar '+money(i['amount_paid']))),if(((i['amount_due'] as num?)??0)>((i['amount_paid'] as num?)??0))Padding(padding:const EdgeInsets.fromLTRB(16,0,16,10),child:Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:()=>_showInstallmentPaymentMethods(c,i),icon:const Icon(Icons.payment),label:const Text('Lihat Metode Bayar'))))])),
              ]));
            }),
          ],
          if(downPayments.isNotEmpty||paymentRows.isNotEmpty)...[
            const Padding(padding:EdgeInsets.fromLTRB(4,16,4,8),child:Text('Riwayat pembayaran & kuitansi',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...downPayments.map((p){
              Map<String,dynamic>? contract;
              for(final item in contracts){if(item['application_id'].toString()==p['application_id'].toString()){contract=item;break;}}
              final verified=p['status']=='verified';
              final created=DateTime.parse(p['created_at'].toString()).toLocal();
              final receiptNo='DP-'+p['application_id'].toString().substring(0,8).toUpperCase();
              return Card(child:ListTile(
                leading:Icon(Icons.receipt_long,color:verified?Colors.green:Colors.orange),
                title:const Text('Pembayaran uang muka'),
                subtitle:Text((p['payment_method']??'-').toString()+' • '+DateFormat('dd/MM/yyyy HH:mm').format(created)+' • '+(verified?'Terverifikasi':'Menunggu verifikasi')),
                trailing:verified?IconButton(tooltip:'Lihat kuitansi',icon:const Icon(Icons.visibility_outlined),onPressed:()=>showDigitalReceipt(title:'Pembayaran uang muka',receiptNo:receiptNo,amount:money(contract?['down_payment']),method:(p['payment_method']??'-').toString(),date:DateFormat('dd/MM/yyyy HH:mm').format(created),status:'Terverifikasi')):const Icon(Icons.hourglass_top),
              ));
            }),
            ...paymentRows.map((p){
              final verified=p['status']=='verified';
              final date=DateTime.parse(p['created_at'].toString()).toLocal();
              return Card(child:ListTile(
                leading:Icon(Icons.receipt_long,color:verified?Colors.green:Colors.orange),
                title:Text('Pembayaran cicilan • '+money(p['amount'])),
                subtitle:Text((p['method']??'-').toString()+' • '+DateFormat('dd/MM/yyyy HH:mm').format(date)+' • '+(verified?'Terverifikasi':p['status']=='rejected'?'Ditolak':'Menunggu verifikasi')),
                trailing:verified?IconButton(tooltip:'Lihat kuitansi',icon:const Icon(Icons.visibility_outlined),onPressed:()=>showDigitalReceipt(title:'Pembayaran cicilan',receiptNo:'KK-'+p['id'].toString().substring(0,8).toUpperCase(),amount:money(p['amount']),method:(p['method']??'-').toString(),date:DateFormat('dd/MM/yyyy HH:mm').format(date),status:'Terverifikasi')):const Icon(Icons.hourglass_top),
              ));
            }),
          ],
        ]));
      }),
    ])),
  ]));
}

String statusLabel(dynamic status,[dynamic statusSource]) {
  switch (status?.toString()) {
    case 'submitted': return 'Menunggu review';
    case 'reviewing': return 'Sedang direview';
    case 'approved': return 'Disetujui';
    case 'rejected': return 'Ditolak';
    case 'cancelled': return statusSource=='customer' ? 'Dibatalkan oleh pelanggan' : statusSource=='system' ? 'Dibatalkan oleh system' : 'Dibatalkan';
    default: return (status ?? '-').toString();
  }
}

class CustomerProfile extends StatefulWidget {
  const CustomerProfile({super.key});
  @override State<CustomerProfile> createState()=>_CustomerProfileState();
}
class _CustomerProfileState extends State<CustomerProfile> {
  final shippingAddress=TextEditingController();
  Future<Map<String,dynamic>?> load() async => await supabase.from('profiles').select('full_name,phone,role,created_at,terms_accepted,terms_accepted_at,referral_code,referred_by_code,shipping_address').eq('id',supabase.auth.currentUser!.id).maybeSingle();
  Future<void> saveShippingAddress() async {try{await supabase.from('profiles').update({'shipping_address':shippingAddress.text.trim()}).eq('id',supabase.auth.currentUser!.id);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alamat pengiriman berhasil disimpan.')));}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alamat belum dapat disimpan. Coba lagi.')));}}
  @override void dispose(){shippingAddress.dispose();super.dispose();}
  Future<void> acceptTerms() async {try{await supabase.from('profiles').update({'terms_accepted':true,'terms_accepted_at':DateTime.now().toIso8601String()}).eq('id',supabase.auth.currentUser!.id);if(mounted)setState((){});}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan belum tersimpan. Coba lagi.')));}}
  @override Widget build(BuildContext context) => FutureBuilder<Map<String,dynamic>?>(future:load(),builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError || snap.data==null)return const Center(child:Text('Profil belum dapat dimuat.'));
    final p=snap.data!; final user=supabase.auth.currentUser;
    if(shippingAddress.text.isEmpty)shippingAddress.text=(p['shipping_address']??'').toString();
    return ListView(padding:const EdgeInsets.all(20),children:[
      const CircleAvatar(radius:38,child:Icon(Icons.person,size:42)),const SizedBox(height:14),
      Text((p['full_name']??'Customer').toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
      const SizedBox(height:18),Card(child:Column(children:[ListTile(leading:const Icon(Icons.person),title:const Text('Nama lengkap'),subtitle:Text((p['full_name']??'-').toString())),ListTile(leading:const Icon(Icons.phone),title:const Text('Nomor HP'),subtitle:Text((p['phone']??'-').toString())),ListTile(leading:const Icon(Icons.email),title:const Text('Email'),subtitle:Text(user?.email??'-')),ListTile(leading:const Icon(Icons.verified_user),title:const Text('Jenis akun'),subtitle:Text((p['role']??'customer').toString()=='admin'?'Admin':'Customer'))])),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.card_giftcard,color:Color(0xFF145DA0)),title:const Text('Kode referral Anda'),subtitle:SelectableText((p['referral_code']??'-').toString()),)),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Alamat Pengiriman',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
        const SizedBox(height:6),const Text('Isi alamat sesuai alamat pada KTP Anda.'),const SizedBox(height:10),
        TextField(controller:shippingAddress,maxLines:3,decoration:const InputDecoration(labelText:'Alamat pengiriman sesuai KTP',hintText:'Jalan, RT/RW, Kelurahan, Kecamatan, Kota, Kode Pos',border:OutlineInputBorder())),
        const SizedBox(height:10),Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:saveShippingAddress,icon:const Icon(Icons.save),label:const Text('Simpan alamat'))),
      ]))),
        const Text('Syarat dan ketentuan pembayaran',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
        const SizedBox(height:8),
        const Text('Harap selalu bayar cicilan anda tepat waktu jatuh tempo.'),
        const SizedBox(height:6),
        const Text('Keterlambatan pembayaran akan di kenakan denda 0.3 % dari nominal cicilan.'),
        const SizedBox(height:6),
        const Text('Segala bentuk peralihan aset yang masih dalam masa kredit adalah tindakan yang di larang dan melawan hukum yang berlaku di indonesia.'),
        const SizedBox(height:12),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:p['terms_accepted']==true,onChanged:p['terms_accepted']==true?null:(v)=>acceptTerms(),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui syarat dan ketentuan yang berlaku')),
        if(p['terms_accepted']==true) const Text('Persetujuan telah tersimpan dan terkunci; tidak dapat dibatalkan.',style:TextStyle(color:Colors.green,fontSize:12)),
      ]))),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.support_agent,color:Color(0xFF145DA0)),title:const Text('Live Chat Admin KreditKu'),subtitle:const Text('Chat langsung dengan Admin melalui aplikasi.'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const LiveChatPage(isAdmin:false))))),
      const SizedBox(height:22),
      const Padding(padding:EdgeInsets.symmetric(vertical:18),child:Column(children:[
        Text('PT KREDITKU INDO DIGITAL',textAlign:TextAlign.center,style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,letterSpacing:0.5,color:Color(0xFF145DA0))),
      ])),
    ]);
  });
}


Future<XFile?> pickApplicationPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(context: context, builder: (ctx) => SafeArea(child: Wrap(children: [
    ListTile(leading: const Icon(Icons.camera_alt), title: const Text('Ambil foto dengan kamera'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
    ListTile(leading: const Icon(Icons.photo_library), title: const Text('Upload dari galeri'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
  ])));
  if (source == null) return null;
  try { return await ImagePicker().pickImage(source: source, imageQuality: 85); }
  catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto tidak dapat dibuka. Periksa izin kamera atau galeri pada HP Anda.'))); return null; }
}

class ApplyPage extends StatefulWidget {
  final Map<String,dynamic> product;
  const ApplyPage({super.key,required this.product});
  @override State<ApplyPage> createState()=>_ApplyPageState();
}
class _ApplyPageState extends State<ApplyPage>{
  late final TextEditingController dp;
  final note=TextEditingController();
  final shipStreet=TextEditingController(),shipHouse=TextEditingController(),shipRtRw=TextEditingController(),shipKelurahan=TextEditingController(),shipKecamatan=TextEditingController(),shipCity=TextEditingController(),shipPostal=TextEditingController();
  int tenor=12;String? shippingMethod,selectedPaymentMethod;List<Map<String,dynamic>> paymentMethods=[];bool loadingPaymentMethods=true;bool busy=false,agreedTerms=false,shippingInsurance=false;String? error;
  static const shippingMethods=['JNE (Reguler)','JNT (Reguler)','Lion parcel'];
  List<int> get tenors=>List<int>.from(widget.product['available_tenors']??[3,6,9,12,18,24]);
  double get cash=>(widget.product['cash_price'] as num).toDouble();
  double get dpPercent=>double.tryParse(dp.text)??20;
  double get down=>cash*dpPercent/100;
  double get principal=>(cash-down).clamp(0,double.infinity);
  double get interest=>principal*((widget.product['monthly_flat_interest'] as num).toDouble()/100)*tenor;
  double get monthly=>(principal+interest)/tenor;
  @override void initState(){super.initState();final initial=cash<=0?20:((widget.product['down_payment'] as num).toDouble()/cash*100).clamp(1,100);dp=TextEditingController(text:initial.toStringAsFixed(0));tenor=tenors.contains(12)?12:tenors.first;dp.addListener(() { if (mounted) setState(() {}); });_loadPaymentMethods();}
  Future<void> _loadPaymentMethods()async{try{final rows=List<Map<String,dynamic>>.from(await supabase.from('payment_methods').select('id,name,account_name,account_number').eq('is_active',true).order('created_at'));if(mounted)setState(()=>paymentMethods=rows);}catch(_){}if(mounted)setState(()=>loadingPaymentMethods=false);}
  Future<void> send()async{
    if(!agreedTerms){setState(()=>error='Setujui syarat dan ketentuan terlebih dahulu.');return;}
    if(shippingMethod==null){setState(()=>error='Pilih ekspedisi pengiriman terlebih dahulu.');return;}
    if(loadingPaymentMethods||paymentMethods.isEmpty||selectedPaymentMethod==null){setState(()=>error='Pilih metode pembayaran yang tersedia. Jika belum ada, minta Admin menambahkan metode pembayaran terlebih dahulu.');return;}
    if(!shippingInsurance){setState(()=>error='Asuransi pengiriman wajib dicentang.');return;}
    if(dpPercent<1||dpPercent>100){setState(()=>error='Uang muka harus antara 1 sampai 100 persen.');return;}
    if([shipStreet,shipHouse,shipRtRw,shipKelurahan,shipKecamatan,shipCity,shipPostal].any((x)=>x.text.trim().isEmpty)){setState(()=>error='Lengkapi seluruh alamat pengiriman.');return;}
    setState(() { busy=true; error=null; });
    try{
      final uid=supabase.auth.currentUser!.id;
      final app=await supabase.from('credit_applications').insert({
        'customer_id':uid,'product_id':widget.product['id'],'tenor_months':tenor,'proposed_down_payment':down,
        'customer_note':note.text.trim(),'shipping_street':shipStreet.text.trim(),'shipping_house_number':shipHouse.text.trim(),
        'shipping_rt_rw':shipRtRw.text.trim(),'shipping_kelurahan':shipKelurahan.text.trim(),'shipping_kecamatan':shipKecamatan.text.trim(),
        'shipping_city':shipCity.text.trim(),'shipping_postal_code':shipPostal.text.trim(),'shipping_method':shippingMethod,
        'shipping_insurance':shippingInsurance,'payment_method_id':selectedPaymentMethod,'shipping_status':'Di proses','terms_accepted':true,'status':'submitted'
      }).select('order_number').single();
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pengajuan pembelian berhasil dikirim. Nomor pesanan: ${app['order_number']}')));
      Navigator.pop(context);
    }on PostgrestException catch(e){if(mounted)setState(()=>error='Pengajuan gagal: ${e.message}');}
    catch(_){if(mounted)setState(()=>error='Pengajuan belum berhasil dikirim. Periksa koneksi internet.');}
    if(mounted)setState(()=>busy=false);
  }
  Widget _field(TextEditingController c,String label,{TextInputType type=TextInputType.text})=>Padding(padding:const EdgeInsets.only(bottom:9),child:TextField(controller:c,keyboardType:type,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Detail Pembelian')),body:ListView(padding:const EdgeInsets.all(18),children:[
    Text('${widget.product['brand']} ${widget.product['model']}',style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
    Text('Harga HP: '+money(widget.product['cash_price'])),
    const SizedBox(height:12),
    TextField(controller:dp,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Uang muka (%)',helperText:'Masukkan persentase uang muka dari harga HP',border:OutlineInputBorder())),
    const SizedBox(height:8),Text('Nominal uang muka: '+money(down)),Text('Sisa pokok: '+money(principal)),
    const SizedBox(height:16),const Text('Alamat lengkap pengiriman',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    _field(shipStreet,'Nama jalan'),_field(shipHouse,'Nomor rumah'),_field(shipRtRw,'RT/RW'),_field(shipKelurahan,'Kelurahan'),_field(shipKecamatan,'Kecamatan'),_field(shipCity,'Kota/Kabupaten'),_field(shipPostal,'Kode Pos',type:TextInputType.number),
    DropdownButtonFormField<String>(value:shippingMethod,decoration:const InputDecoration(labelText:'Metode pengiriman',border:OutlineInputBorder()),items:shippingMethods.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:busy?null:(v)=>setState(()=>shippingMethod=v)),
    if(shippingMethod!=null)const Padding(padding:EdgeInsets.only(top:6),child:Text('Pengiriman ini Gratis Ongkir',style:TextStyle(color:Colors.green,fontWeight:FontWeight.bold))),
    const SizedBox(height:12),
    if(loadingPaymentMethods)const Center(child:CircularProgressIndicator()) else if(paymentMethods.isEmpty)const Text('Metode pembayaran belum tersedia. Silakan hubungi Admin.',style:TextStyle(color:Colors.red)) else DropdownButtonFormField<String>(value:selectedPaymentMethod,decoration:const InputDecoration(labelText:'Metode pembayaran',border:OutlineInputBorder()),items:paymentMethods.map((m)=>DropdownMenuItem(value:m['id'].toString(),child:Text((m['name']??'Metode pembayaran').toString()))).toList(),onChanged:busy?null:(v)=>setState(()=>selectedPaymentMethod=v)),
    CheckboxListTile(contentPadding:EdgeInsets.zero,value:shippingInsurance,onChanged:busy?null:(v)=>setState(()=>shippingInsurance=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Asuransi pengiriman (Wajib)')),
    const SizedBox(height:10),
    DropdownButtonFormField<int>(value:tenor,decoration:const InputDecoration(labelText:'Tenor cicilan',border:OutlineInputBorder()),items:tenors.map((v)=>DropdownMenuItem(value:v,child:Text('$v bulan'))).toList(),onChanged:busy?null:(v)=>setState(()=>tenor=v??tenor)),
    const SizedBox(height:12),Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Simulasi cicilan',style:TextStyle(fontWeight:FontWeight.bold)),Text('Total bunga flat: '+money(interest)),Text('Total pembayaran: '+money(principal+interest)),const Divider(),Text(money(monthly)+' / bulan',style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
    ]))),
    TextField(controller:note,maxLines:3,decoration:const InputDecoration(labelText:'Catatan (opsional)',border:OutlineInputBorder())),
    CheckboxListTile(contentPadding:EdgeInsets.zero,value:agreedTerms,onChanged:busy?null:(v)=>setState(()=>agreedTerms=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui syarat dan ketentuan yang berlaku')),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    FilledButton(onPressed:busy?null:send,child:Text(busy?'Mengirim...':'Kirim pengajuan pembelian')),
  ]));
  @override void dispose(){dp.dispose();note.dispose();for(final x in [shipStreet,shipHouse,shipRtRw,shipKelurahan,shipKecamatan,shipCity,shipPostal]){x.dispose();}super.dispose();}
}

class CustomerPaymentMethods extends StatefulWidget {
  const CustomerPaymentMethods({super.key});
  @override State<CustomerPaymentMethods> createState()=>_CustomerPaymentMethodsState();
}
class _CustomerPaymentMethodsState extends State<CustomerPaymentMethods> {
  final PageController controller=PageController();
  Timer? timer;
  int page=0;
  static const slides=[
    {'title':'Berbagai pilihan pembayaran','detail':'Kenali metode pembayaran digital dan perbankan yang umum digunakan di Indonesia.','url':''},
    {'title':'Transfer bank dan Virtual Account','detail':'Pembayaran melalui bank-bank besar di Indonesia.','url':'https://cdnpro.eraspace.com/media/wysiwyg/footer/payment-footer-maret-2025.png'},
    {'title':'QRIS dan dompet digital','detail':'Pilihan pembayaran praktis melalui QRIS dan dompet digital.','url':'https://sibagi.com/_next/static/media/dashboard-metode-pembayaran.edb0848d.png'},
    {'title':'Kartu dan kanal pembayaran lainnya','detail':'Kenali pilihan kartu, e-wallet, dan kanal pembayaran ritel.','url':''},
  ];
  @override void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:5),(_){
      if(!mounted||!controller.hasClients)return;
      page=(page+1)%slides.length;
      controller.animateToPage(page,duration:const Duration(milliseconds:450),curve:Curves.easeInOut);
    });
  }
  @override void dispose(){timer?.cancel();controller.dispose();super.dispose();}
  Widget _paymentIllustration(int index){
    final icon=index==0?Icons.account_balance:Icons.credit_card;
    final heading=index==0?'Transfer Bank & Virtual Account':'Kartu & Pembayaran Digital';
    final labels=index==0?['BCA','BRI','BNI','Mandiri','Virtual Account']:['Kartu Debit','Kartu Kredit','E-Wallet','QRIS'];
    return Container(width:double.infinity,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFEAF3FF),Color(0xFFF7FAFF)],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xFFD5E5F7))),padding:const EdgeInsets.all(18),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Container(width:92,height:92,decoration:const BoxDecoration(color:Color(0xFF145DA0),shape:BoxShape.circle),child:Icon(icon,color:Colors.white,size:52)),
      const SizedBox(height:12),Text(heading,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17,color:Color(0xFF145DA0))),const SizedBox(height:12),
      Wrap(alignment:WrapAlignment.center,spacing:7,runSpacing:7,children:labels.map((v)=>Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:7),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(9),border:Border.all(color:const Color(0xFFBFD5EE))),child:Text(v,style:const TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF24496F))))).toList()),
    ]));
  }
  @override Widget build(BuildContext context)=>Column(children:[
    const Padding(padding:EdgeInsets.fromLTRB(16,18,16,10),child:Column(children:[
      Text('Metode pembayaran di Indonesia',textAlign:TextAlign.center,style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
      SizedBox(height:5),
      Text('Geser atau tunggu slide berganti untuk melihat berbagai pilihan pembayaran.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54)),
    ])),
    Expanded(child:PageView.builder(controller:controller,itemCount:slides.length,onPageChanged:(v)=>setState(()=>page=v),itemBuilder:(context,index){
      final item=slides[index];
      return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,16),child:Card(clipBehavior:Clip.antiAlias,elevation:2,child:Column(children:[
        Container(width:double.infinity,padding:const EdgeInsets.all(15),color:const Color(0xFF145DA0),child:Text(item['title']!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.bold))),
        Expanded(child:Padding(padding:const EdgeInsets.all(12),child:Center(child:item['url']!.isEmpty?_paymentIllustration(index):Image.network(item['url']!,fit:BoxFit.contain,width:double.infinity,loadingBuilder:(c,w,p)=>p==null?w:const Center(child:CircularProgressIndicator()),errorBuilder:(c,e,st)=>_paymentIllustration(index))))),
        Padding(padding:const EdgeInsets.fromLTRB(16,4,16,16),child:Text(item['detail']!,textAlign:TextAlign.center,style:const TextStyle(fontSize:13,color:Colors.black87))),
      ])));
    })),
    Padding(padding:const EdgeInsets.only(bottom:14),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:List.generate(slides.length,(i)=>AnimatedContainer(duration:const Duration(milliseconds:200),margin:const EdgeInsets.symmetric(horizontal:3),width:page==i?20:7,height:7,decoration:BoxDecoration(color:page==i?const Color(0xFF145DA0):Colors.blueGrey.shade200,borderRadius:BorderRadius.circular(8)))))),
  ]);
}


class AdminAccountsPage extends StatefulWidget {
  const AdminAccountsPage({super.key});
  @override State<AdminAccountsPage> createState()=>_AdminAccountsPageState();
}
class _AdminAccountsPageState extends State<AdminAccountsPage> {
  late Future<List<Map<String,dynamic>>> rows;
  Future<List<Map<String,dynamic>>> load() async {
    final users=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone,created_at').eq('role','customer').order('created_at',ascending:false));
    final suspended=List<Map<String,dynamic>>.from(await supabase.from('account_suspensions').select('user_id,reason,created_at'));
    final map={for(final r in suspended)r['user_id'].toString():r};
    for(final u in users){u['suspension']=map[u['id'].toString()];}
    return users;
  }
  @override void initState(){super.initState();rows=load();}
  Future<void> changeStatus(Map<String,dynamic> user) async {
    final current=user['suspension'];
    if(current!=null){
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Aktifkan kembali akun?'),
        content:Text('Akun ${(user['full_name']??'Customer').toString()} akan dapat masuk kembali ke KreditKu.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Aktifkan'))],
      ));
      if(yes!=true)return;
      try{await supabase.from('account_suspensions').delete().eq('user_id',user['id']);if(mounted){setState(()=>rows=load());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun berhasil diaktifkan kembali.')));}}
      catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun belum dapat diaktifkan kembali.')));}
      return;
    }
    final reason=TextEditingController();
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Nonaktifkan akun pelanggan?'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Akun ${(user['full_name']??'Customer').toString()} tidak dapat login setelah dinonaktifkan. Riwayat transaksi tetap disimpan.'),
        const SizedBox(height:10),TextField(controller:reason,maxLines:3,decoration:const InputDecoration(labelText:'Alasan / bukti pelanggaran',border:OutlineInputBorder())),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Nonaktifkan'))],
    ));
    if(yes!=true){reason.dispose();return;}
    if(reason.text.trim().isEmpty){reason.dispose();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Isi alasan penonaktifan terlebih dahulu.')));return;}
    try{
      await supabase.from('account_suspensions').insert({'user_id':user['id'],'reason':reason.text.trim(),'created_by':supabase.auth.currentUser!.id});
      if(mounted){setState(()=>rows=load());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun dinonaktifkan. Riwayat pelanggan tetap tersimpan.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun tidak dapat dinonaktifkan. Periksa izin Admin.')));}
    reason.dispose();
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:rows,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>rows=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang akun')));
    final users=snap.data??[];
    if(users.isEmpty)return const Center(child:Text('Belum ada akun pelanggan.'));
    return RefreshIndicator(onRefresh:()async{setState(()=>rows=load());await rows;},child:ListView(padding:const EdgeInsets.all(12),children:[
      const Padding(padding:EdgeInsets.all(8),child:Text('Kelola akun pelanggan. Akun yang dinonaktifkan tidak dapat login, tetapi riwayat transaksi tetap disimpan.',style:TextStyle(color:Colors.black54))),
      ...users.map((u){final disabled=u['suspension']!=null;return Card(child:ListTile(
        leading:CircleAvatar(child:Icon(disabled?Icons.block:Icons.person)),
        title:Text((u['full_name']??'Pelanggan').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        subtitle:Text('${u['phone']??'-'}\n${disabled?'NONAKTIF • ${u['suspension']['reason']}':'Aktif'}'),
        isThreeLine:true,
        trailing:PopupMenuButton<String>(onSelected:(_)=>changeStatus(u),itemBuilder:(_)=>[PopupMenuItem(value:'status',child:Text(disabled?'Aktifkan akun':'Nonaktifkan akun'))]),
      ));}),
    ]));
  });
}

class AdminLiveChatPage extends StatefulWidget {
  const AdminLiveChatPage({super.key});
  @override State<AdminLiveChatPage> createState()=>_AdminLiveChatPageState();
}
class _AdminLiveChatPageState extends State<AdminLiveChatPage> {
  late Future<List<Map<String,dynamic>>> conversations;
  RealtimeChannel? channel;
  Future<List<Map<String,dynamic>>> load() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('chat_conversations').select('*').order('last_message_at',ascending:false));
    if(rows.isEmpty)return rows;
    final ids=rows.map((r)=>r['customer_id'].toString()).toSet().toList();
    final profiles=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',ids));
    final byId={for(final p in profiles)p['id'].toString():p};
    for(final r in rows){r['customer']=byId[r['customer_id'].toString()];}
    return rows;
  }
  @override void initState(){
    super.initState();
    conversations=load();
    channel=supabase.channel('admin-live-chat-inbox')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'chat_conversations',callback:(_){if(mounted)setState(()=>conversations=load());})
      .subscribe();
  }
  @override void dispose(){final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:conversations,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>conversations=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang chat')));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada pesan dari pelanggan. Chat pelanggan akan muncul di sini.',textAlign:TextAlign.center)));
      return RefreshIndicator(onRefresh:()async{setState(()=>conversations=load());await conversations;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final p=r['customer']??{};
        final name=(p['full_name']??'Pelanggan').toString();
        return Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.person)),
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text((r['last_message']??'Mulai percakapan').toString(),maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChatPage(isAdmin:true,conversationId:r['id'].toString(),customerName:name))).then((_){if(mounted)setState(()=>conversations=load());}),
        ));
      }).toList()));
    });
}

class LiveChatPage extends StatefulWidget {
  final bool isAdmin;
  final String? conversationId;
  final String? customerName;
  const LiveChatPage({super.key,required this.isAdmin,this.conversationId,this.customerName});
  @override State<LiveChatPage> createState()=>_LiveChatPageState();
}
class _LiveChatPageState extends State<LiveChatPage> {
  final TextEditingController input=TextEditingController();
  final ScrollController scroll=ScrollController();
  final String uid=supabase.auth.currentUser!.id;
  String? threadId;
  bool loading=true,sending=false;
  String? failure;
  List<Map<String,dynamic>> messages=[];
  RealtimeChannel? channel;

  @override void initState(){super.initState();_prepare();}
  Future<void> _prepare() async {
    try {
      String id;
      if(widget.isAdmin){
        id=widget.conversationId!;
      }else{
        final existing=await supabase.from('chat_conversations').select('id').eq('customer_id',uid).maybeSingle();
        if(existing!=null){
          id=existing['id'].toString();
        }else{
          try{
            final created=await supabase.from('chat_conversations').insert({'customer_id':uid}).select('id').single();
            id=created['id'].toString();
          }catch(_){
            final retry=await supabase.from('chat_conversations').select('id').eq('customer_id',uid).single();
            id=retry['id'].toString();
          }
        }
      }
      threadId=id;
      await _loadMessages();
      channel=supabase.channel('live-chat-$id')
        .onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'chat_messages',
          filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'conversation_id',value:id),
          callback:(_){_loadMessages();})
        .subscribe();
      if(mounted)setState(()=>loading=false);
    }catch(e){
      if(mounted)setState(() { loading=false; failure='Chat belum dapat dibuka. Periksa koneksi dan izin database.'; });
    }
  }
  Future<void> _loadMessages() async {
    final id=threadId??widget.conversationId;
    if(id==null)return;
    try{
      final rows=List<Map<String,dynamic>>.from(await supabase.from('chat_messages').select('*').eq('conversation_id',id).order('created_at'));
      if(mounted){setState(()=>messages=rows);WidgetsBinding.instance.addPostFrameCallback((_){if(scroll.hasClients)scroll.animateTo(scroll.position.maxScrollExtent,duration:const Duration(milliseconds:180),curve:Curves.easeOut);});}
    }catch(_){}
  }
  Future<void> _send() async {
    final value=input.text.trim();
    final id=threadId;
    if(value.isEmpty||id==null||sending)return;
    setState(()=>sending=true);
    try{
      final profile=await supabase.from('profiles').select('role').eq('id',uid).single();
      final role=(profile['role']??'customer').toString();
      await supabase.from('chat_messages').insert({'conversation_id':id,'sender_id':uid,'sender_role':role,'message':value});
      input.clear();
      await _loadMessages();
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesan belum terkirim. Silakan coba lagi.')));
    }
    if(mounted)setState(()=>sending=false);
  }
  @override void dispose(){input.dispose();scroll.dispose();final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.isAdmin?'Chat • '+(widget.customerName??'Pelanggan'):'Live Chat Admin KreditKu')),
    body:loading?const Center(child:CircularProgressIndicator()):failure!=null?Center(child:Text(failure!)):Column(children:[
      Container(width:double.infinity,padding:const EdgeInsets.all(10),color:const Color(0xFFEAF3FC),child:Text(widget.isAdmin?'Percakapan langsung dengan pelanggan.':'Anda sedang terhubung langsung dengan Admin KreditKu.',textAlign:TextAlign.center,style:const TextStyle(color:Color(0xFF145DA0)))),
      Expanded(child:messages.isEmpty?const Center(child:Text('Belum ada pesan. Mulai percakapan di bawah.')):ListView.builder(controller:scroll,padding:const EdgeInsets.all(12),itemCount:messages.length,itemBuilder:(context,index){
        final row=messages[index];
        final mine=row['sender_id'].toString()==uid;
        return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:Container(
          constraints:BoxConstraints(maxWidth:MediaQuery.of(context).size.width*.78),
          margin:const EdgeInsets.symmetric(vertical:4),
          padding:const EdgeInsets.symmetric(horizontal:13,vertical:10),
          decoration:BoxDecoration(color:mine?const Color(0xFFDCEEFF):Colors.white,borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.black12)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(mine?(widget.isAdmin?'Admin':'Anda'):(widget.isAdmin?'Pelanggan':'Admin KreditKu'),style:const TextStyle(fontSize:11,fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
            const SizedBox(height:3),Text((row['message']??'').toString()),
            const SizedBox(height:3),Text(DateFormat('dd/MM HH:mm').format(DateTime.parse(row['created_at'].toString()).toLocal()),style:const TextStyle(fontSize:10,color:Colors.black54)),
          ]),
        ));
      })),
      SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(10,6,10,10),child:Row(children:[
        Expanded(child:TextField(controller:input,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Tulis pesan...',border:OutlineInputBorder(),contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:10)),onSubmitted:(_)=>_send())),
        const SizedBox(width:8),
        IconButton.filled(onPressed:sending?null:_send,icon:sending?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send)),
      ]))),
    ]),
  );
}

class AdminPage extends StatefulWidget {
  final String? warning;
  const AdminPage({super.key, this.warning});
  @override
  State<AdminPage> createState() => _AdminPageState();
}
class _AdminPageState extends State<AdminPage> with WidgetsBindingObserver {
  late Future<List<Map<String,dynamic>>> applications;
  late Future<List<Map<String,dynamic>>> products;
  late Future<List<Map<String,dynamic>>> paymentMethods;
  late Future<List<Map<String,dynamic>>> downPayments;
  late Future<List<Map<String,dynamic>>> verifications;
  late Future<List<Map<String,dynamic>>> marketingCodes;
  late Future<Map<String,num>> revenue;
  RealtimeChannel? paymentChannel;
  int tab = 8;
  bool showArchivedApplications=false;
  String selectedAdminBrand='SEMUA';
  bool productsGridView=false;
  RealtimeChannel? applicationChannel;
  RealtimeChannel? downPaymentChannel;
  RealtimeChannel? productChannel;
  Timer? dashboardClock;
  DateTime dashboardNow=DateTime.now();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    dashboardClock=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>dashboardNow=DateTime.now());});
    applications = loadApplications(); products = loadProducts(); paymentMethods = loadPaymentMethods(); downPayments=loadDownPayments(); verifications=loadVerifications(); marketingCodes=loadMarketingCodes(); revenue=loadRevenue();
    productChannel = supabase.channel('admin-products-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'products',callback:(_){if(mounted)setState((){products=loadProducts();applications=loadApplications();});})
      .subscribe();
    applicationChannel = supabase.channel('admin-applications-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'credit_applications',
        callback: (_) { if (mounted) setState(() => applications = loadApplications()); })
      .subscribe();
    downPaymentChannel = supabase.channel('admin-down-payment-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'down_payment_submissions',callback:(_){if(mounted)setState((){downPayments=loadDownPayments();revenue=loadRevenue();});})
      .subscribe();
    paymentChannel = supabase.channel('admin-installment-payments-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'payments',callback:(_){if(mounted)setState(()=>revenue=loadRevenue());})
      .subscribe();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&mounted){setState((){products=loadProducts();applications=loadApplications();});}
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final pc=productChannel;
    if(pc!=null)supabase.removeChannel(pc);
    final c = applicationChannel;
    if (c != null) supabase.removeChannel(c);
    final d = downPaymentChannel;
    if (d != null) supabase.removeChannel(d);
    final p = paymentChannel;
    if (p != null) supabase.removeChannel(p);
    dashboardClock?.cancel();
    super.dispose();
  }
  Future<List<Map<String,dynamic>>> loadApplications() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_applications').select('*').eq('is_archived',showArchivedApplications).order('created_at',ascending:false));
    if(rows.isEmpty)return rows;
    final productIds=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final ps=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',productIds));
    final pmap={for(final p in ps)p['id'].toString():p};
    final userIds=rows.map((r)=>r['customer_id'].toString()).toSet().toList();
    final users=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',userIds));
    final umap={for(final u in users)u['id'].toString():u};
    for(final r in rows){r['products']=pmap[r['product_id'].toString()];r['customer']=umap[r['customer_id'].toString()];}
    return rows;
  }
  Future<List<Map<String,dynamic>>> loadProducts() async => List<Map<String,dynamic>>.from(await supabase.from('products').select().order('created_at', ascending: false));
  Future<List<Map<String,dynamic>>> loadPaymentMethods() async => List<Map<String,dynamic>>.from(await supabase.from('payment_methods').select().order('created_at', ascending: false));
  Future<List<Map<String,dynamic>>> loadMarketingCodes() async => List<Map<String,dynamic>>.from(await supabase.from('marketing_referral_codes').select('code,is_active,created_at').order('code'));
  Future<List<Map<String,dynamic>>> loadVerifications() async { final rows=List<Map<String,dynamic>>.from(await supabase.from('customer_verifications').select('*').order('created_at',ascending:false)); if(rows.isEmpty)return rows; final ids=rows.map((r)=>r['customer_id'].toString()).toList(); final ps=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',ids)); final map={for(final p in ps)p['id'].toString():p}; for(final r in rows){r['profile']=map[r['customer_id'].toString()];} return rows; }
  Future<List<Map<String,dynamic>>> loadDownPayments() async => List<Map<String,dynamic>>.from(await supabase.from('down_payment_submissions').select('*, credit_applications(id, product_id, proposed_down_payment, products(brand,model))').eq('is_archived',false).order('created_at',ascending:false));
  Future<Map<String,num>> loadRevenue() async {
    final results=await Future.wait([
      supabase.from('down_payment_submissions').select('application_id,credit_applications(proposed_down_payment)').eq('status','verified'),
      supabase.from('payments').select('amount').eq('status','verified'),
    ]);
    num downPaymentTotal=0, installmentTotal=0;
    for(final row in List<Map<String,dynamic>>.from(results[0] as List)){
      final app=row['credit_applications'] as Map<String,dynamic>?;
      downPaymentTotal+=(app?['proposed_down_payment'] as num?)??0;
    }
    for(final row in List<Map<String,dynamic>>.from(results[1] as List)){
      installmentTotal+=(row['amount'] as num?)??0;
    }
    return {'down_payment':downPaymentTotal,'installments':installmentTotal,'total':downPaymentTotal+installmentTotal};
  }
  Future<void> refresh() async { setState(() { applications = loadApplications(); products = loadProducts(); paymentMethods = loadPaymentMethods(); downPayments=loadDownPayments(); verifications=loadVerifications(); marketingCodes=loadMarketingCodes(); revenue=loadRevenue(); }); }
  Future<void> reviewVerification(Map<String,dynamic> row,String status) async {
    final note=TextEditingController();
    if(status=='rejected'){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Alasan data perlu diperbaiki'),content:TextField(controller:note,maxLines:3,decoration:const InputDecoration(labelText:'Catatan untuk pelanggan')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Kirim'))]));
      if(ok!=true){note.dispose();return;}
    }
    try{
      await supabase.from('customer_verifications').update({'status':status,'admin_note':note.text.trim(),'reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      final approved=status=='approved';
      await supabase.from('customer_notifications').insert({'customer_id':row['customer_id'],'title':approved?'Verifikasi disetujui':'Verifikasi perlu diperbaiki','message':approved?'Selamat, data Anda telah terverifikasi dan disetujui. Silakan pilih produk untuk melanjutkan.':'Data verifikasi Anda perlu diperbaiki. Catatan Admin: ${note.text.trim()}','notification_type':approved?'success':'warning'});
      if(mounted){setState(()=>verifications=loadVerifications());ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(approved?'Verifikasi disetujui.':'Catatan perbaikan dikirim.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Status verifikasi gagal diperbarui.')));}
    note.dispose();
  }
  Future<void> openVerificationDocument(Map<String,dynamic> row,String field,String title)async{
    try{final url=await supabase.storage.from('private-documents').createSignedUrl(row[field].toString(),120);if(!mounted)return;showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:Image.network(url,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Text('Dokumen tidak dapat ditampilkan.')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))]));}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Dokumen tidak dapat dibuka.')));}
  }
  Future<void> verifyDownPayment(Map<String,dynamic> row) async {
    try {
      await supabase.from('down_payment_submissions').update({'status':'verified','verified_by':supabase.auth.currentUser!.id,'verified_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      final application=await supabase.from('credit_applications').select('customer_id').eq('id',row['application_id']).single();
      await supabase.from('customer_notifications').insert({'customer_id':application['customer_id'],'application_id':row['application_id'],'title':'Pembayaran uang muka telah diverifikasi','message':'Pembayaran uang muka anda telah di verifikasi dan telah kami terima. Kami akan memproses dan mengirimkan pesanan anda segera.','notification_type':'payment'});
      if(mounted){setState(()=>downPayments=loadDownPayments());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pembayaran uang muka berhasil diverifikasi.')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal memverifikasi pembayaran uang muka.'))); }
  }
  Future<void> archiveApplication(Map<String,dynamic> row) async {
    final restoring=showArchivedApplications;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(restoring?'Kembalikan pengajuan?':'Sembunyikan pengajuan dari daftar?'),
      content:Text(restoring
        ?'Pengajuan '+(row['order_number']??'').toString()+' akan ditampilkan kembali pada daftar utama.'
        :'Pengajuan '+(row['order_number']??'').toString()+' akan dipindahkan ke arsip. Riwayat dan data transaksi tetap tersimpan.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(restoring?'Kembalikan':'Arsipkan'))],
    ));
    if(yes!=true)return;
    try{
      await supabase.from('credit_applications').update({'is_archived':!restoring}).eq('id',row['id']);
      if(mounted){refresh();ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(restoring?'Pengajuan dikembalikan.':'Pengajuan dipindahkan ke arsip.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat diarsipkan.')));}
  }
  Future<void> deleteDownPayment(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Hapus konfirmasi uang muka?'),
      content:const Text('Notifikasi konfirmasi uang muka akan disembunyikan dari daftar Admin. Catatan pembayaran yang sudah diverifikasi tetap disimpan dan tidak mengurangi saldo penghasilan.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Hapus'))],
    ));
    if(yes!=true)return;
    try{
      await supabase.from('down_payment_submissions').update({'is_archived':true}).eq('id',row['id']);
      if(mounted){setState(()=>downPayments=loadDownPayments());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Notifikasi uang muka disembunyikan. Saldo dan riwayat transaksi tetap tersimpan.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Konfirmasi uang muka belum dapat dihapus.')));}
  }
  Future<void> setStatus(Map<String,dynamic> row, String status) async {
    try {
      await supabase.from('credit_applications').update({'status':status,'reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Status pengajuan diperbarui.'))); refresh(); }
    } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gagal memperbarui. Periksa izin database.'))); }
  }
  Future<void> setShippingStatus(Map<String,dynamic> row, String status) async {
    try {
      await supabase.from('credit_applications').update({'shipping_status':status}).eq('id',row['id']);
      row['shipping_status']=status;
      if(mounted){setState(()=>applications=loadApplications());ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Status pengiriman diperbarui: $status')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal memperbarui status pengiriman.'))); }
  }
  Future<void> sendCustomerMessage(Map<String,dynamic> row,String message) async {
    final clean=message.trim();
    if(clean.isEmpty){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Isi pesan terlebih dahulu.')));return;}
    try{
      await supabase.from('customer_notifications').insert({
        'customer_id':row['customer_id'],'application_id':row['id'],
        'title':'Pesan dari Customer Service','message':clean,'notification_type':'message',
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesan berhasil dikirim ke Customer.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pesan gagal dikirim: ${e is PostgrestException?e.message:'Periksa koneksi dan izin Admin.'}')));
    }
  }
  Future<void> viewKtp(Map<String,dynamic> row) async => viewDocument(row,'ktp');
  Future<void> viewDocument(Map<String,dynamic> row,String type) async {
    try {
      final doc = await supabase.from('private_documents').select('storage_object_path').eq('application_id', row['id']).eq('document_type',type).maybeSingle();
      if (doc == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Foto KTP belum tersedia.')));
        return;
      }
      final url = await supabase.storage.from('private-documents').createSignedUrl(doc['storage_object_path'].toString(), 120);
      if (!mounted) return;
      showDialog(context:context,builder:(ctx)=>AlertDialog(title:Text(type=='ktp'?'Foto KTP pelanggan':type=='family_card'?'Foto Kartu Keluarga':'Foto Slip Gaji'),content:Image.network(url,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Text('Foto tidak dapat ditampilkan.')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))]));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('KTP tidak dapat dibuka. Periksa bucket dan kebijakan Storage.')));
    }
  }
  Future<void> approve(Map<String,dynamic> row) async {
    String? createdContractId;
    try {
      final product = await supabase.from('products').select().eq('id', row['product_id']).single();
      final cash = (product['cash_price'] as num).toDouble();
      final down = (row['proposed_down_payment'] as num).toDouble();
      final principal = cash - down;
      final tenor = row['tenor_months'] as int;
      final rate = (product['monthly_flat_interest'] as num).toDouble();
      final interest = principal * rate / 100 * tenor;
      final total = principal + interest;
      final monthly = double.parse((total / tenor).toStringAsFixed(2));
      final contract = await supabase.from('credit_contracts').insert({
        'application_id': row['id'], 'customer_id': row['customer_id'],
        'product_id': row['product_id'], 'cash_price': cash, 'down_payment': down,
        'principal_after_dp': principal, 'monthly_flat_interest': rate,
        'tenor_months': tenor, 'total_interest': interest,
        'total_payable': total, 'monthly_installment': monthly,
        'contract_status':'pending_signature',
        'terms_snapshot':{
          'order_number':row['order_number'],
          'product':(product['brand']??'').toString()+' '+(product['model']??'').toString(),
          'cash_price':cash,'down_payment':down,'principal_after_dp':principal,
          'monthly_flat_interest':rate,'tenor_months':tenor,'total_interest':interest,
          'total_payable':total,'monthly_installment':monthly,
          'created_at':DateTime.now().toIso8601String(),
        },
      }).select('id').single();
      createdContractId = contract['id'].toString();
      final now = DateTime.now();
      final schedule = <Map<String,dynamic>>[];
      for (var n = 1; n <= tenor; n++) {
        final due = DateTime(now.year, now.month + n, 1);
        final amount = n == tenor ? total - monthly * (tenor - 1) : monthly;
        schedule.add({'contract_id':contract['id'],'installment_number':n,
          'due_date':due.toIso8601String().substring(0,10),
          'amount_due':double.parse(amount.toStringAsFixed(2))});
      }
      await supabase.from('installments').insert(schedule);
      await supabase.from('credit_applications').update({
        'status':'approved','reviewed_by':supabase.auth.currentUser!.id,
        'reviewed_at':DateTime.now().toIso8601String(),
      }).eq('id',row['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan disetujui dan kontrak cicilan dibuat.')));
        refresh();
      }
    } catch (_) {
      if (createdContractId != null) {
        try { await supabase.from('credit_contracts').delete().eq('id', createdContractId); } catch (_) {}
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan gagal. Kontrak sementara dibatalkan; periksa izin tabel kontrak dan cicilan.')));
    }
  }

  Future<void> cancelApplicationBySystem(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Batalkan pesanan pelanggan?'),content:Text('Pesanan ${row['order_number']??'-'} akan ditandai “Dibatalkan oleh system”. Pelanggan dapat mengajukan kembali. Pembatalan tidak dapat dilakukan jika uang muka sudah diverifikasi.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Batalkan pesanan'))]));
    if(yes!=true)return;
    try{final sub=await supabase.from('down_payment_submissions').select('id,status').eq('application_id',row['id']).maybeSingle();if(sub?['status']=='verified'){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan tidak dapat dibatalkan karena uang muka sudah diverifikasi.')));return;}await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'system','reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']).eq('status','approved');if(sub!=null)await supabase.from('down_payment_submissions').delete().eq('id',sub['id']);await supabase.from('customer_notifications').insert({'customer_id':row['customer_id'],'application_id':row['id'],'title':'Pesanan dibatalkan oleh Admin','message':'Pesanan Anda dibatalkan oleh Admin KreditKu. Anda dapat mengajukan kembali melalui aplikasi KreditKu.','notification_type':'warning'});if(mounted){refresh();ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan dibatalkan oleh system. Pelanggan dapat mengajukan kembali.')));}}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan gagal dibatalkan. Periksa koneksi dan izin database.')));}
  }
  Future<void> openApplication(Map<String,dynamic> row) async {
    final messageController=TextEditingController();
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Detail pengajuan pelanggan'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text((row['products']?['brand']??'').toString()+' '+(row['products']?['model']??'').toString(),style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Text('No. Pesanan: ${row['order_number']??'-'}',style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
          Text('Status saat ini: ${statusLabel(row['status'],row['cancellation_source'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('Kurir: ${row['shipping_method']??'JNE (Reguler)'}'),
          Text('Status pengiriman: ${row['shipping_status']??'Di proses'}',style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
          const SizedBox(height:8),
          const Text('Perbarui status pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
          Wrap(spacing:6,runSpacing:6,children:[
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Di proses'),child:const Text('Di proses')),
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Di kirim'),child:const Text('Di kirim')),
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Telah sampai tujuan'),child:const Text('Telah sampai tujuan')),
          ]),
          const Divider(),
          Text('Uang muka: ${money(row['proposed_down_payment'])}'),
          Text('Tenor: ${row['tenor_months']} bulan'),
          Text('Alamat domisili: ${row['residential_address']??'-'}'),
          const SizedBox(height:8),const Text('Alamat lengkap pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
          Text('Jalan: ${row['shipping_street']??'-'}'),Text('No. rumah: ${row['shipping_house_number']??'-'}'),Text('RT/RW: ${row['shipping_rt_rw']??'-'}'),
          Text('Kelurahan: ${row['shipping_kelurahan']??'-'}'),Text('Kecamatan: ${row['shipping_kecamatan']??'-'}'),Text('Kota/Kabupaten: ${row['shipping_city']??'-'}'),Text('Kode pos: ${row['shipping_postal_code']??'-'}'),
          Text('Pekerjaan: ${row['occupation']??'-'}'),
          Text('Gaji per bulan: ${money(row['monthly_salary'])}'),
          Text('Kontak darurat: ${row['emergency_contact_name']??'-'} (${row['emergency_contact_phone']??'-'})'),
          if ((row['customer_note']??'').toString().isNotEmpty) Text('Catatan pelanggan: ${row['customer_note']}'),
          const SizedBox(height:12),
          const Text('Dokumen pelanggan',style:TextStyle(fontWeight:FontWeight.bold)),
          Wrap(spacing:6,runSpacing:4,children:[
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'ktp'),icon:const Icon(Icons.badge),label:const Text('KTP')),
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'family_card'),icon:const Icon(Icons.family_restroom),label:const Text('Kartu Keluarga')),
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'salary_slip'),icon:const Icon(Icons.receipt_long),label:const Text('Slip gaji')),
          ]),
          const SizedBox(height:12),
          const Text('Pesan untuk Customer',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          TextField(controller:messageController,maxLines:3,decoration:const InputDecoration(hintText:'Tulis informasi atau pesan untuk pelanggan...',border:OutlineInputBorder())),
          const SizedBox(height:12),
          const Text('Keputusan Admin',style:TextStyle(fontWeight:FontWeight.bold)),
          const Text('Pilih salah satu tombol di bawah untuk memperbarui status pelanggan.'),
        ],
      ))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup')),
        OutlinedButton.icon(onPressed:() async {final msg=messageController.text;Navigator.pop(ctx);await sendCustomerMessage(row,msg);},icon:const Icon(Icons.send),label:const Text('Kirim pesan')),
        FilledButton.tonal(onPressed:() async { Navigator.pop(ctx); await setStatus(row,'reviewing'); },child:const Text('Dalam Review')),
        FilledButton(onPressed:() async { Navigator.pop(ctx); await approve(row); },child:const Text('Setujui')),
        FilledButton.tonal(onPressed:() async { Navigator.pop(ctx); await setStatus(row,'rejected'); },child:const Text('Tolak')),
        if(row['status']=='approved')OutlinedButton.icon(onPressed:() async {Navigator.pop(ctx);await cancelApplicationBySystem(row);},icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pesanan')),
      ],
    ));
    messageController.dispose();
  }

  Future<void> addPaymentMethod([Map<String,dynamic>? existing]) async {
    final name = TextEditingController(text:(existing?['name']??'').toString());
    final holder = TextEditingController(text:(existing?['account_name']??'').toString());
    final number = TextEditingController(text:(existing?['account_number']??'').toString());
    final instructions = TextEditingController(text:(existing?['instructions']??'').toString());
    final paymentUrl = TextEditingController(text:(existing?['payment_url']??'').toString());
    XFile? logoPhoto, qrPhoto;
    final ok = await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:Text(existing == null ? 'Tambah metode pembayaran' : 'Ubah metode pembayaran'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Nama metode (Bank BCA, QRIS, Tunai)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:holder,decoration:const InputDecoration(labelText:'Nama pemilik rekening (opsional)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:number,decoration:const InputDecoration(labelText:'Nomor rekening / ID pembayaran (opsional)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:instructions,maxLines:3,decoration:const InputDecoration(labelText:'Instruksi pembayaran untuk pelanggan',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:paymentUrl,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Tautan pembayaran langsung (opsional)',hintText:'https://...',border:OutlineInputBorder())),
        const SizedBox(height:10),
        OutlinedButton.icon(onPressed:() async {final p=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:88);if(p!=null)setDialogState(()=>logoPhoto=p);},icon:const Icon(Icons.image),label:Text(logoPhoto==null?'Unggah logo / foto bank':'Logo dipilih: ${logoPhoto!.name}')),
        if(logoPhoto!=null)Image.file(File(logoPhoto!.path),height:65,fit:BoxFit.contain),
        OutlinedButton.icon(onPressed:() async {final p=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:90);if(p!=null)setDialogState(()=>qrPhoto=p);},icon:const Icon(Icons.qr_code_2),label:Text(qrPhoto==null?'Unggah foto kode QRIS':'QRIS dipilih: ${qrPhoto!.name}')),
        if(qrPhoto!=null)Image.file(File(qrPhoto!.path),height:150,fit:BoxFit.contain),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Simpan'))],
    )));
    if(ok==true) {
      try {
        String? logoPath=existing?['logo_path']?.toString();
        String? qrPath=existing?['qr_image_path']?.toString();
        Future<String> uploadPaymentImage(XFile file,String kind) async {
          final ext=file.name.toLowerCase().endsWith('.png')?'png':'jpg';
          final path='payment-media/${DateTime.now().millisecondsSinceEpoch}_${kind}.$ext';
          await supabase.storage.from('product-images').upload(path,File(file.path),fileOptions:FileOptions(contentType:ext=='png'?'image/png':'image/jpeg'));
          return path;
        }
        if(logoPhoto!=null)logoPath=await uploadPaymentImage(logoPhoto!,'logo');
        if(qrPhoto!=null)qrPath=await uploadPaymentImage(qrPhoto!,'qris');
        final data={'name':name.text.trim(),'account_name':holder.text.trim(),'account_number':number.text.trim(),'instructions':instructions.text.trim(),'payment_url':paymentUrl.text.trim(),'logo_path':logoPath,'qr_image_path':qrPath,'updated_at':DateTime.now().toIso8601String(),'is_active':true};
        if(name.text.trim().isEmpty) throw Exception('Nama metode wajib diisi');
        if(existing==null) { await supabase.from('payment_methods').insert(data); }
        else { await supabase.from('payment_methods').update(data).eq('id',existing['id']); }
        if(mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Metode pembayaran berhasil disimpan.'))); setState(()=>paymentMethods=loadPaymentMethods()); }
      } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal menyimpan metode pembayaran. Periksa izin database.'))); }
    }
    for(final c in [name,holder,number,instructions,paymentUrl]) { c.dispose(); }
  }
  Future<void> deletePaymentMethod(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Hapus metode pembayaran?'),content:Text('Metode "${row['name']}" akan dihapus dari daftar pembayaran pelanggan.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Hapus'))]));
    if(yes!=true)return;
    try{await supabase.from('payment_methods').delete().eq('id',row['id']);if(mounted)setState(()=>paymentMethods=loadPaymentMethods());}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Metode pembayaran tidak dapat dihapus.')));}
  }
  Future<void> togglePaymentMethod(Map<String,dynamic> row) async {
    try {
      await supabase.from('payment_methods').update({'is_active':!(row['is_active']==true),'updated_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      if(mounted) setState(()=>paymentMethods=loadPaymentMethods());
    } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Tidak dapat mengubah status metode pembayaran.'))); }
  }
  Future<void> sendPaymentMethod(Map<String,dynamic> method) async {
    try {
      final customers=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').eq('role','customer').order('full_name'));
      if(!mounted)return;
      if(customers.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Belum ada akun pelanggan.'))); return; }
      final chosen=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Kirim metode pembayaran'),
        content:SizedBox(width:360,child:ListView(shrinkWrap:true,children:customers.map((c)=>ListTile(
          title:Text((c['full_name']??'Pelanggan').toString()),
          subtitle:Text((c['phone']??'Nomor HP belum diisi').toString()),
          onTap:()=>Navigator.pop(ctx,c),
        )).toList())),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Batal'))],
      ));
      if(chosen==null)return;
      var phone=(chosen['phone']??'').toString().replaceAll(RegExp(r'[^0-9]'),'');
      if(phone.startsWith('0')) phone='62'+phone.substring(1);
      else if(!phone.startsWith('62')) phone='62'+phone;
      if(phone.length<10) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Nomor HP pelanggan belum valid.'))); return; }
      final message='Informasi pembayaran KreditKu\n\nMetode: ${method['name']}\nAtas nama: ${method['account_name']}\nNomor / ID: ${method['account_number']}\nInstruksi: ${method['instructions']}\n\nSilakan konfirmasi pembayaran melalui aplikasi KreditKu.';
      final uri=Uri.parse('https://wa.me/'+phone+'?text='+Uri.encodeComponent(message));
      final launched=await launchUrl(uri,mode:LaunchMode.externalApplication);
      if(!launched && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('WhatsApp tidak dapat dibuka pada perangkat ini.')));
    } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal mengambil data pelanggan.'))); }
  }

  Future<void> addProduct([Map<String,dynamic>? existing]) async {
    final brand=TextEditingController(text:(existing?['brand']??'SAMSUNG').toString().toUpperCase());
    final model=TextEditingController(text:(existing?['model']??'').toString());
    final brandOptions=['IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'];
    if(!brandOptions.contains(brand.text))brandOptions.add(brand.text);
    final price=TextEditingController(text:(existing?['cash_price']??'').toString());
    final dp=TextEditingController(text:(existing?['down_payment']??0).toString());
    final rate=TextEditingController(text:(existing?['monthly_flat_interest']??0).toString());
    final stock=TextEditingController(text:(existing?['stock']??0).toString());
    final description=TextEditingController(text:(existing?['description']??'').toString());
    final tenors=TextEditingController(text:((existing?['available_tenors'] as List?)??[3,6,9,12,18,24]).join(','));
    bool active = existing == null ? true : existing['is_active'] != false;
    XFile? photo;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:Text(existing==null?'Tambah HP':'Edit seluruh data produk'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        OutlinedButton.icon(onPressed:() async {final picked=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:85);if(picked!=null)setDialogState(()=>photo=picked);},icon:const Icon(Icons.add_a_photo),label:Text(photo==null?'Pilih / ganti foto produk':'Foto dipilih: ${photo!.name}')),
        if(photo!=null) Padding(padding:const EdgeInsets.only(bottom:10),child:ClipRRect(borderRadius:BorderRadius.circular(10),child:Image.file(File(photo!.path),height:130,fit:BoxFit.contain)))
        else if((existing?['image_path']??'').toString().isNotEmpty) Padding(padding:const EdgeInsets.only(bottom:10),child:Image.network(supabase.storage.from('product-images').getPublicUrl(existing!['image_path'].toString()),height:130,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
        DropdownButtonFormField<String>(value:brand.text,decoration:const InputDecoration(labelText:'Kategori merek HP',border:OutlineInputBorder()),items:brandOptions.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setDialogState(()=>brand.text=v??brand.text)),
        field(model,'Model'),field(price,'Harga tunai'),field(dp,'Uang muka standar'),field(rate,'Bunga flat per bulan (%)'),field(stock,'Stok'),
        TextField(controller:description,maxLines:3,decoration:const InputDecoration(labelText:'Deskripsi produk',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:tenors,decoration:const InputDecoration(labelText:'Pilihan tenor (bulan), pisahkan koma',hintText:'3,6,9,12,18,24',border:OutlineInputBorder())),
        if(existing!=null) StatefulBuilder(builder:(ctx,setActive)=>SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Produk aktif / tampil di Customer'),value:active,onChanged:(v)=>setActive(()=>active=v))),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(existing==null?'Simpan produk':'Simpan perubahan'))],
    )));
    if(ok==true) {
      try {
        String? imagePath=existing?['image_path']?.toString();
        if(photo!=null) {
          final ext=photo!.name.toLowerCase().endsWith('.png')?'png':photo!.name.toLowerCase().endsWith('.webp')?'webp':'jpg';
          imagePath='${supabase.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.$ext';
          await supabase.storage.from('product-images').upload(imagePath,File(photo!.path),fileOptions:FileOptions(contentType:ext=='png'?'image/png':ext=='webp'?'image/webp':'image/jpeg'));
        }
        final parsedTenors=tenors.text.split(',').map((v)=>int.parse(v.trim())).where((v)=>v>0).toList();
        if(parsedTenors.isEmpty)throw Exception('Pilihan tenor belum valid');
        final data={'brand':brand.text.trim(),'model':model.text.trim(),'description':description.text.trim(),'cash_price':double.parse(price.text),'down_payment':double.parse(dp.text),'monthly_flat_interest':double.parse(rate.text),'available_tenors':parsedTenors,'stock':int.parse(stock.text),'image_path':imagePath,'is_active':active};
        if(brand.text.trim().isEmpty||model.text.trim().isEmpty||price.text.trim().isEmpty) throw Exception('Lengkapi data produk');
        if(existing==null) {await supabase.from('products').insert(data);}
        else {await supabase.from('products').update(data).eq('id',existing['id']);}
        if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(existing==null?'Produk berhasil ditambahkan.':'Seluruh data produk berhasil diperbarui.')));setState(()=>products=loadProducts());}
      } catch(e) {if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal menyimpan produk. Periksa semua isian dan izin database.')));}
    }
    for(final x in [brand,model,price,dp,rate,stock,description,tenors]){x.dispose();}
  }
  Widget field(TextEditingController c,String label)=>Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:c,keyboardType: (label=='Merek' || label=='Model') ? TextInputType.text : const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  Widget _adminDashboard()=>ListView(padding:const EdgeInsets.all(16),children:[
    Card(clipBehavior:Clip.antiAlias,child:Container(width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:16,vertical:14),decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFFEAF8FF),Color(0xFFFFFFFF)],begin:Alignment.topLeft,end:Alignment.bottomRight)),child:Row(children:[
      const KreditKuLogo(size:66),const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Kreditku Indo Digital',maxLines:2,overflow:TextOverflow.visible,style:TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:Color(0xFF073D79),height:1.15)),
        SizedBox(height:5),Text('Dashboard Admin',style:TextStyle(fontSize:13,fontWeight:FontWeight.w700,color:Color(0xFF1685B9))),
        Text('Ringkasan pembayaran dan pengelolaan',style:TextStyle(fontSize:11,color:Colors.black54)),
        SizedBox(height:5),
        Text(DateFormat('dd/MM/yyyy • HH:mm:ss').format(dashboardNow),style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:Color(0xFF145DA0))),
      ])),
    ]))),

    const SizedBox(height:12),
    FutureBuilder<Map<String,num>>(future:revenue,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Card(child:Padding(padding:EdgeInsets.all(18),child:Center(child:CircularProgressIndicator())));
      if(snap.hasError)return Card(child:ListTile(leading:const Icon(Icons.cloud_off,color:Colors.red),title:const Text('Saldo pembayaran belum dapat dimuat'),subtitle:const Text('Tarik layar ke bawah atau tekan muat ulang.')));
      final data=snap.data??{};
      return Card(clipBehavior:Clip.antiAlias,child:InkWell(
        borderRadius:BorderRadius.circular(14),
        onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AdminRevenueHistoryPage())),
        child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFF0B4FA8),Color(0xFF2386D8)],begin:Alignment.topLeft,end:Alignment.bottomRight)),padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Row(children:[Icon(Icons.account_balance_wallet,color:Colors.white),SizedBox(width:8),Text('Saldo Penghasilan',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w600)),Spacer(),Icon(Icons.open_in_new,color:Colors.white70,size:18)]),
          const SizedBox(height:10),Text(money(data['total']),style:const TextStyle(color:Colors.white,fontSize:28,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),const Text('Ketuk untuk melihat riwayat transaksi uang muka dan cicilan.',style:TextStyle(color:Colors.white70,fontSize:11)),
        ]))));
    }),
    const SizedBox(height:12),
    const Text('Menu pengelolaan',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold,color:Color(0xFF12345A))),
    const SizedBox(height:8),
    GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.35,children:[
      _adminMenu(Icons.account_balance_outlined,'Metode Pembayaran','Atur rekening dan QRIS',7),
      _adminMenu(Icons.payments_outlined,'Konfirmasi Uang Muka','Verifikasi pembayaran',3),
      _adminMenu(Icons.verified_user_outlined,'Verifikasi Pelanggan','Periksa data pelanggan',6),
      _adminMenu(Icons.support_agent_outlined,'Akun CS','Kelola akun Customer Service',5),
      _adminMenu(Icons.qr_code_2,'Kode Marketing','Lihat dan bagikan kode referral',9),
      _adminMenu(Icons.business_outlined,'Company Profile','Profil resmi perusahaan dan pemilik',10),
      _adminMenu(Icons.receipt_long_outlined,'Riwayat Transaksi','Lihat pembayaran yang telah lunas',11),
    ]),
    const SizedBox(height:8),Card(child:ListTile(leading:const Icon(Icons.refresh),title:const Text('Muat ulang data'),subtitle:const Text('Perbarui saldo dan informasi dashboard'),onTap:refresh)),
  ]);
  Widget _adminMenu(IconData icon,String title,String detail,int target)=>Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>setState(()=>tab=target),child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFFEAF4FF),Colors.white])),padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Icon(icon,size:30,color:const Color(0xFF145DA0)),const SizedBox(height:8),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),Text(detail,style:const TextStyle(fontSize:11,color:Colors.black54))]))));
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tab==8?'Kreditku Indo Digital':tab==10?'Company Profile - Kreditku Indo Digital':tab==11?'Riwayat Transaksi - Kreditku Indo Digital':tab==2?'Kreditku Indo Digital - Metode Pembayaran':tab==3?'Kreditku Indo Digital - Transaksi Pembayaran':tab==9?'Kreditku Indo Digital - Kode Marketing':showArchivedApplications?'Kreditku Indo Digital - Arsip':'Kreditku Indo Digital - Admin'),actions:[IconButton(tooltip:'Beranda Admin',onPressed:()=>setState(()=>tab=8),icon:const Icon(Icons.home_outlined)),if(tab==0)IconButton(tooltip:showArchivedApplications?'Lihat pengajuan aktif':'Lihat arsip pengajuan',onPressed:()=>setState((){showArchivedApplications=!showArchivedApplications;applications=loadApplications();}),icon:Icon(showArchivedApplications?Icons.inbox_outlined:Icons.archive_outlined)),IconButton(onPressed:()=>supabase.auth.signOut(),icon:const Icon(Icons.logout))]),
    body:brandedBackground(tab==8 ? _adminDashboard() : tab==10 ? const CompanyProfilePage() : tab==11 ? const AdminRevenueHistoryPage() : tab==0 ? FutureBuilder<List<Map<String,dynamic>>>(future:applications,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off,size:42),const Text('Data pengajuan belum dapat dimuat.'),Text(snap.error.toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:Colors.red)),TextButton.icon(onPressed:refresh,icon:const Icon(Icons.refresh),label:const Text('Muat ulang'))])));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan pelanggan.'));
      return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(12),children:[
        const Padding(padding:EdgeInsets.fromLTRB(4,4,4,12),child:Text('Ketuk pengajuan untuk melihat data dan mengambil keputusan.',style:TextStyle(color:Colors.black54))),
        ...rows.map((r)=>Card(child:ListTile(
          contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:8),
          title:Text((r['products']?['brand']??'').toString()+' '+(r['products']?['model']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Padding(padding:const EdgeInsets.only(top:5),child:Text('No. Pesanan: ${r['order_number']??'-'}\nUang muka ${money(r['proposed_down_payment'])} • ${r['tenor_months']} bulan\nStatus: ${statusLabel(r['status'],r['cancellation_source'])}')),
          isThreeLine:true,
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[PopupMenuButton<String>(tooltip:'Kelola pengajuan',onSelected:(_)=>archiveApplication(r),itemBuilder:(_)=>[PopupMenuItem(value:'archive',child:Text(showArchivedApplications?'Kembalikan dari arsip':'Arsipkan pengajuan'))]),const Icon(Icons.chevron_right)]),
          onTap:()=>openApplication(r),
        ))),
      ]));
    }):tab==1 ? FutureBuilder<List<Map<String,dynamic>>>(future:products,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Produk gagal dimuat.'));
      final rows=snap.data??[];
      final filteredProducts=selectedAdminBrand=='SEMUA'?rows:rows.where((p)=>(p['brand']??'').toString().toUpperCase()==selectedAdminBrand).toList();
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Column(children:[
          Row(children:[const Expanded(child:Text('Katalog HP',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),IconButton.filledTonal(tooltip:productsGridView?'Tampilan daftar':'Tampilan grid',onPressed:()=>setState(()=>productsGridView=!productsGridView),icon:Icon(productsGridView?Icons.view_list:Icons.grid_view)),const SizedBox(width:6),FilledButton.icon(onPressed:addProduct,icon:const Icon(Icons.add),label:const Text('Tambah'))]),
          Align(alignment:Alignment.centerLeft,child:Text(productsGridView?'Tampilan: dua produk berjajar':'Tampilan: daftar ke bawah',style:const TextStyle(fontSize:12,color:Colors.black54))),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(value:selectedAdminBrand,decoration:const InputDecoration(labelText:'Filter kategori',border:OutlineInputBorder()),items:['SEMUA','IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'].map((v)=>DropdownMenuItem(value:v,child:Text(v=='SEMUA'?'Semua merek':v))).toList(),onChanged:(v)=>setState(()=>selectedAdminBrand=v??'SEMUA'))
        ])),
        Expanded(child:productsGridView
          ? GridView.builder(padding:const EdgeInsets.all(10),gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:.72),itemCount:filteredProducts.length,itemBuilder:(context,index){
              final p=filteredProducts[index];
              return Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>addProduct(p),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Expanded(child:(p['image_path']??'').toString().isEmpty?const Center(child:Icon(Icons.phone_android,size:52)):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image,size:42))),
                Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('${p['brand']??''} ${p['model']??''}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
                  const SizedBox(height:4),Text(money(p['cash_price']),style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.bold)),
                  Text('Stok ${p['stock']} • ${p['is_active']==true?'Aktif':'Nonaktif'}',style:const TextStyle(fontSize:11,color:Colors.black54)),
                  Align(alignment:Alignment.centerRight,child:IconButton(visualDensity:VisualDensity.compact,onPressed:()=>addProduct(p),icon:const Icon(Icons.edit_outlined)))
                ]))
              ])));
            })
          : ListView(padding:const EdgeInsets.symmetric(horizontal:12),children:filteredProducts.map((p)=>Card(child:ListTile(
              leading:(p['image_path']??'').toString().isEmpty?const CircleAvatar(child:Icon(Icons.phone_android)):ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),width:64,height:64,fit:BoxFit.cover,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
              title:Text((p['brand']??'').toString()+' '+(p['model']??'').toString()),
              subtitle:Text(money(p['cash_price'])+' • Stok '+p['stock'].toString()+' • Bunga '+p['monthly_flat_interest'].toString()+'% • ${p['is_active']==true?'Aktif':'Nonaktif'}'),
              trailing:IconButton(tooltip:'Edit seluruh data produk',icon:const Icon(Icons.edit),onPressed:()=>addProduct(p)),
              onTap:()=>addProduct(p),
            ))).toList())),
      ]);
    }):tab==3 ? FutureBuilder<List<Map<String,dynamic>>>(future:downPayments,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Konfirmasi uang muka gagal dimuat.'));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada konfirmasi pembayaran uang muka.'));
      return RefreshIndicator(onRefresh:() async {setState(()=>downPayments=loadDownPayments());await downPayments;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final app=r['credit_applications']??{};
        final prod=app['products']??{};
        final name='${prod['brand']??'HP'} ${prod['model']??''}';
        final pending=r['status']=='pending_review';
        return Card(child:ListTile(
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text('Customer: ${r['customer_id']}\\nUang muka: ${money(app['proposed_down_payment'])}\\nMetode: ${r['payment_method']}\\nStatus: ${pending?'Menunggu verifikasi':r['status']=='verified'?'Terverifikasi':'Ditolak'}'),
          isThreeLine:true,
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[if(pending)FilledButton(onPressed:()=>verifyDownPayment(r),child:const Text('Verifikasi'))else const Icon(Icons.check_circle,color:Colors.green),PopupMenuButton<String>(tooltip:'Kelola konfirmasi uang muka',onSelected:(_)=>deleteDownPayment(r),itemBuilder:(_)=>const[PopupMenuItem(value:'delete',child:Text('Hapus konfirmasi uang muka'))])]),
        ));
      }).toList()));
    }):tab==4 ? const AdminLiveChatPage() : tab==5 ? const AdminAccountsPage() : tab==6 ? FutureBuilder<List<Map<String,dynamic>>>(future:verifications,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Data verifikasi gagal dimuat.'));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan verifikasi pelanggan.'));
      return RefreshIndicator(onRefresh:()async{setState(()=>verifications=loadVerifications());await verifications;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final p=r['profile']??{};final status=(r['status']??'pending').toString();
        return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text((r['full_name']??p['full_name']??'Pelanggan').toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
          Text((r['phone']??p['phone']??'').toString()),Text('Pekerjaan: ${r['occupation']} • Gaji: ${money(r['monthly_salary'])}'),
          Text('Status: ${status.toUpperCase()}'),if((r['admin_note']??'').toString().isNotEmpty)Text('Catatan: ${r['admin_note']}'),
          Wrap(spacing:6,children:[
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'ktp_path','Foto KTP'),icon:const Icon(Icons.badge_outlined),label:const Text('KTP')),
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'family_card_path','Foto KK'),icon:const Icon(Icons.family_restroom),label:const Text('KK')),
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'salary_slip_path','Slip Gaji'),icon:const Icon(Icons.receipt_long),label:const Text('Slip Gaji')),
          ]),
          if(status=='pending'||status=='reviewing')Row(children:[Expanded(child:OutlinedButton(onPressed:()=>reviewVerification(r,'rejected'),child:const Text('Perlu Perbaikan'))),const SizedBox(width:8),Expanded(child:FilledButton(onPressed:()=>reviewVerification(r,'approved'),child:const Text('Setujui Data')))]),
        ])));
      }).toList()));
    }) : tab==9 ? FutureBuilder<List<Map<String,dynamic>>>(future:marketingCodes,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Kode marketing gagal dimuat.'),TextButton.icon(onPressed:()=>setState(()=>marketingCodes=loadMarketingCodes()),icon:const Icon(Icons.refresh),label:const Text('Coba lagi'))])));
      final rows=snap.data??[];
      return RefreshIndicator(onRefresh:()async{setState(()=>marketingCodes=loadMarketingCodes());await marketingCodes;},child:ListView(padding:const EdgeInsets.all(12),children:[
        const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('Bagikan kode ini kepada marketing. Pelanggan wajib memasukkan salah satu kode aktif saat membuat akun KreditKu.',style:TextStyle(fontWeight:FontWeight.w500)))),
        ...rows.map((r)=>Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.campaign_outlined)),
          title:Text((r['code']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold,letterSpacing:1.2)),
          subtitle:Text(r['is_active']==true?'Aktif • Bisa digunakan pelanggan':'Nonaktif'),
          trailing:IconButton(tooltip:'Salin kode',icon:const Icon(Icons.copy),onPressed:()async{await Clipboard.setData(ClipboardData(text:r['code'].toString()));if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Kode '+r['code'].toString()+' disalin.')));}),
        ))),
      ]));
    }) : FutureBuilder<List<Map<String,dynamic>>>(future:paymentMethods,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Metode pembayaran gagal dimuat.'));
      final rows=snap.data??[];
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Row(children:[const Expanded(child:Text('Metode pembayaran',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),FilledButton.icon(onPressed:()=>addPaymentMethod(),icon:const Icon(Icons.add),label:const Text('Tambah'))])),
        Expanded(child:ListView(children:rows.map((m)=>Card(child:ListTile(
          title:Text((m['name']??'').toString()),
          leading:(m['logo_path']??'').toString().isEmpty?const CircleAvatar(child:Icon(Icons.account_balance)):ClipRRect(borderRadius:BorderRadius.circular(6),child:Image.network(supabase.storage.from('product-images').getPublicUrl(m['logo_path'].toString()),width:52,height:52,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.account_balance))),
          subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(((m['account_name']??'').toString().isNotEmpty?'Atas nama: ${m['account_name']} • ':'')+(m['account_number']??'').toString()+' • '+((m['is_active']==true)?'Aktif':'Nonaktif')),if((m['qr_image_path']??'').toString().isNotEmpty)const Text('Kode QRIS terpasang'),if((m['payment_url']??'').toString().trim().isNotEmpty)const Text('Tautan pembayaran langsung tersedia',style:TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600))]),
          isThreeLine:true,
          trailing:PopupMenuButton<String>(onSelected:(v){if(v=='edit')addPaymentMethod(m);if(v=='toggle')togglePaymentMethod(m);if(v=='send')sendPaymentMethod(m);if(v=='delete')deletePaymentMethod(m);},itemBuilder:(ctx)=>const[
            PopupMenuItem(value:'send',child:Text('Kirim ke customer (WhatsApp)')),
            PopupMenuItem(value:'edit',child:Text('Ubah rekening / foto')),
            PopupMenuItem(value:'toggle',child:Text('Aktif / nonaktif')),
            PopupMenuItem(value:'delete',child:Text('Hapus metode pembayaran')),
          ]),
        ))).toList())),
      ]);
    })),
    bottomNavigationBar:NavigationBar(
      height:66,
      labelBehavior:NavigationDestinationLabelBehavior.alwaysShow,
      selectedIndex: const [8,0,1,3,4].contains(tab) ? [8,0,1,3,4].indexOf(tab) : 0,
      onDestinationSelected:(index)=>setState(()=>tab=[8,0,1,3,4][index]),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home_rounded),label:'Beranda'),
        NavigationDestination(icon:Icon(Icons.assignment_outlined),selectedIcon:Icon(Icons.assignment_rounded),label:'Pengajuan'),
        NavigationDestination(icon:Icon(Icons.phone_android_outlined),selectedIcon:Icon(Icons.phone_android_rounded),label:'Produk'),
        NavigationDestination(icon:Icon(Icons.payments_outlined),selectedIcon:Icon(Icons.payments_rounded),label:'Uang Muka'),
        NavigationDestination(icon:Icon(Icons.chat_bubble_outline),selectedIcon:Icon(Icons.chat_bubble_rounded),label:'Live Chat'),
      ],
    ),
  );
}


class AdminRevenueHistoryPage extends StatefulWidget {
  const AdminRevenueHistoryPage({super.key});
  @override State<AdminRevenueHistoryPage> createState()=>_AdminRevenueHistoryPageState();
}
class _AdminRevenueHistoryPageState extends State<AdminRevenueHistoryPage> {
  late Future<List<Map<String,dynamic>>> records;
  @override void initState(){super.initState();records=_load();}
  Future<List<Map<String,dynamic>>> _load() async {
    final results=await Future.wait([
      supabase.from('down_payment_submissions')
        .select('id,application_id,customer_id,payment_method,created_at,credit_applications(order_number,proposed_down_payment)')
        .eq('status','verified').order('created_at',ascending:false),
      supabase.from('payments').select('id,customer_id,amount,method,created_at')
        .eq('status','verified').order('created_at',ascending:false),
    ]);
    final rows=<Map<String,dynamic>>[];
    for(final r in List<Map<String,dynamic>>.from(results[0] as List)){
      final app=r['credit_applications'] as Map<String,dynamic>?;
      rows.add({'id':r['id'],'type':'Uang Muka','amount':app?['proposed_down_payment']??0,
        'method':r['payment_method']??'-','created_at':r['created_at'],
        'order_number':app?['order_number']??r['application_id'],'customer_id':r['customer_id']});
    }
    for(final r in List<Map<String,dynamic>>.from(results[1] as List)){
      rows.add({'id':r['id'],'type':'Cicilan','amount':r['amount']??0,
        'method':r['method']??'-','created_at':r['created_at'],
        'order_number':'-','customer_id':r['customer_id']});
    }
    rows.sort((a,b)=>DateTime.parse(b['created_at'].toString()).compareTo(DateTime.parse(a['created_at'].toString())));
    return rows;
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:records,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.cloud_off,color:Colors.red,size:40),const Text('Riwayat transaksi belum dapat dimuat.'),
        TextButton.icon(onPressed:()=>setState(()=>records=_load()),icon:const Icon(Icons.refresh),label:const Text('Coba lagi')),
      ])));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada transaksi yang lunas dan terverifikasi.'));
      num total=0;for(final r in rows){total+=(r['amount'] as num?)??0;}
      return RefreshIndicator(onRefresh:()async{setState(()=>records=_load());await records;},child:ListView(padding:const EdgeInsets.all(14),children:[
        Card(child:ListTile(leading:const Icon(Icons.account_balance_wallet,color:Color(0xFF145DA0)),
          title:const Text('Total transaksi terverifikasi'),subtitle:Text('${rows.length} transaksi'),
          trailing:Text(money(total),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF145DA0))))),
        const Padding(padding:EdgeInsets.fromLTRB(4,12,4,6),child:Text('Riwayat pembayaran lunas',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),
        ...rows.map((r){
          final date=DateTime.parse(r['created_at'].toString()).toLocal();
          return Card(child:ListTile(
            leading:CircleAvatar(backgroundColor:const Color(0xFFE8F3FF),child:Icon(r['type']=='Uang Muka'?Icons.payments_outlined:Icons.receipt_long_outlined,color:const Color(0xFF145DA0))),
            title:Text('${r['type']} • ${money(r['amount'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
            subtitle:Text('Metode: ${r['method']}\nNo. Pesanan: ${r['order_number']}\n${DateFormat('dd/MM/yyyy HH:mm').format(date)}'),
            isThreeLine:true,trailing:const Icon(Icons.check_circle,color:Colors.green),
          ));
        }),
      ]));
    });
}


const String _ahmadPortraitBase64 = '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';

class CompanyProfilePage extends StatelessWidget {
  const CompanyProfilePage({super.key});

  Widget _section(String title, String body, IconData icon) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: const Color(0xFF145DA0)), const SizedBox(width: 9),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF073D79))))]),
        const SizedBox(height: 9),
        Text(body, style: const TextStyle(fontSize: 13, height: 1.55, color: Color(0xFF34445A))),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Card(clipBehavior: Clip.antiAlias, child: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF073D79), Color(0xFF1679C8), Color(0xFF52A9E8)])),
        child: Column(children: [
          const SizedBox(height: 22),
          const KreditKuLogo(size: 70),
          const SizedBox(height: 12),
          const Text('PT KREDITKU INDO DIGITAL', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: .5)),
          const SizedBox(height: 5),
          const Text('Company Profile', style: TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 20),
          Container(width: double.infinity, color: Colors.white,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(children: [
              ClipRRect(borderRadius: BorderRadius.circular(18),
                child: Image.memory(base64Decode(_ahmadPortraitBase64), height: 250, width: 190, fit: BoxFit.cover)),
              const SizedBox(height: 13),
              const Text('AHMAD RIDWANSYAH', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF073D79))),
              const SizedBox(height: 4),
              const Text('Pemilik Usaha', style: TextStyle(fontSize: 14, color: Color(0xFF1685B9), fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('PT Kreditku Indo Digital', style: TextStyle(color: Colors.black54)),
            ]),
          ),
        ]),
      )),
      const SizedBox(height: 14),
      _section('Tentang Perusahaan',
        'PT Kreditku Indo Digital berfokus pada layanan penjualan smartphone dan kemudahan pembelian perangkat melalui skema pembayaran cicilan yang dikelola perusahaan. KreditKu hadir untuk membantu pelanggan memperoleh smartphone impian dengan proses pengajuan dan informasi pembayaran yang lebih praktis.',
        Icons.apartment_outlined),
      _section('Visi',
        'Menjadi perusahaan penyedia solusi pembelian smartphone yang terpercaya, mudah diakses, dan mengutamakan pelayanan serta transparansi kepada pelanggan.',
        Icons.visibility_outlined),
      _section('Misi',
        '• Menyediakan pilihan smartphone dari berbagai merek.\n• Memberikan informasi uang muka, tenor, dan cicilan secara jelas.\n• Menjalankan proses pengajuan dan verifikasi secara tertib.\n• Memberikan pelayanan pelanggan yang responsif dan profesional.',
        Icons.flag_outlined),
      _section('Bidang Usaha dan Layanan',
        'Penjualan berbagai merek smartphone, layanan pengajuan pembelian secara cicilan, pengelolaan uang muka dan pembayaran angsuran, serta dukungan layanan pelanggan.',
        Icons.phone_android_outlined),
      _section('Komitmen Pelayanan',
        'KreditKu berkomitmen menyampaikan rincian harga, uang muka, tenor, bunga, jadwal pembayaran, dan ketentuan transaksi sebelum pelanggan menyetujui pembelian.',
        Icons.verified_user_outlined),
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text(
        'Catatan: Alamat kantor, nomor telepon resmi, email perusahaan, dan data legalitas dapat ditambahkan setelah data resminya diberikan.',
        style: TextStyle(fontSize: 12, color: Colors.black54, height: 1.45)))),
    ],
  );
}

class KreditKuLogo extends StatelessWidget {
  final double size;
  final bool showText;
  const KreditKuLogo({super.key,this.size=64,this.showText=true});
  @override
  Widget build(BuildContext context)=>Column(mainAxisSize:MainAxisSize.min,children:[
    Container(width:size,height:size,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(size*0.24),boxShadow:[BoxShadow(color:const Color(0xFF145DA0).withOpacity(0.13),blurRadius:size*0.14,offset:Offset(0,size*0.05))]),padding:EdgeInsets.all(size*0.13),child:CustomPaint(painter:KreditKuMarkPainter())),
    if(showText) Padding(padding:const EdgeInsets.only(top:6),child:Text('kreditku',style:TextStyle(fontSize:size*0.23,fontWeight:FontWeight.w800,color:const Color(0xFF073D79),letterSpacing:0.1))),
  ]);
}

class KreditKuMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas,Size size) {
    final sx=size.width/100, sy=size.height/100;
    canvas.save(); canvas.scale(sx,sy);
    final cyan=Paint()..color=const Color(0xFF08B7E8);
    final blue=Paint()..color=const Color(0xFF0796D2);
    final navy=Paint()..color=const Color(0xFF07518F);
    final top=Path()..moveTo(8,42)..lineTo(47,3)..lineTo(94,3)..lineTo(27,70)..close();
    final mid=Path()..moveTo(43,57)..lineTo(65,35)..lineTo(94,35)..lineTo(57,72)..close();
    final lower=Path()..moveTo(43,57)..lineTo(57,72)..lineTo(94,98)..lineTo(62,98)..lineTo(29,68)..close();
    canvas.drawPath(top,cyan); canvas.drawPath(mid,blue); canvas.drawPath(lower,navy);
    canvas.restore();
  }
  @override bool shouldRepaint(covariant KreditKuMarkPainter oldDelegate)=>false;
}

class PromoBanner extends StatefulWidget {
  const PromoBanner({super.key});
  @override State<PromoBanner> createState()=>_PromoBannerState();
}
class _PromoBannerState extends State<PromoBanner> {
  final PageController controller=PageController();
  Timer? timer;
  int page=0;
  @override void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:4),(_){
      if(!mounted||!controller.hasClients)return;
      page=(page+1)%5;
      controller.animateToPage(page,duration:const Duration(milliseconds:450),curve:Curves.easeInOut);
    });
  }
  @override void dispose(){timer?.cancel();controller.dispose();super.dispose();}
  Widget _paymentBadge(IconData icon,String label)=>Container(
    width:60,height:52,padding:const EdgeInsets.symmetric(vertical:5),
    decoration:BoxDecoration(color:Colors.white.withOpacity(.96),borderRadius:BorderRadius.circular(11),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.12),blurRadius:7,offset:const Offset(0,3))]),
    child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon,color:const Color(0xFF145DA0),size:22),
      const SizedBox(height:2),
      Text(label,style:const TextStyle(color:Color(0xFF12345A),fontSize:8,fontWeight:FontWeight.w900)),
    ]),
  );
  Widget _pill(String label)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
    decoration:BoxDecoration(color:Colors.white.withOpacity(.16),borderRadius:BorderRadius.circular(9),border:Border.all(color:Colors.white38)),
    child:Text(label,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:11,letterSpacing:.3)));
  Widget _slide({required String eyebrow,required String title,required String detail,required IconData icon,required String imageUrl,required List<String> marks}){
    return Container(
      margin:const EdgeInsets.symmetric(horizontal:2,vertical:2),
      decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF073B83),Color(0xFF1478C9),Color(0xFF0C4B9A)],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(20),boxShadow:[BoxShadow(color:const Color(0xFF145DA0).withOpacity(.18),blurRadius:14,offset:const Offset(0,6))]),
      child:ClipRRect(borderRadius:BorderRadius.circular(20),child:Stack(children:[
        if(imageUrl.isNotEmpty)
          Positioned.fill(child:Image.network(imageUrl,fit:BoxFit.cover,loadingBuilder:(context,child,progress)=>progress==null?child:Container(color:const Color(0xFF0B4FA8),child:const Center(child:CircularProgressIndicator(color:Colors.white,strokeWidth:2))),errorBuilder:(c,e,s)=>Container(color:const Color(0xFF0B4FA8)))),
        if(imageUrl.isEmpty)
          Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFF073B83),Color(0xFF1478C9),Color(0xFF0C4B9A)],begin:Alignment.topLeft,end:Alignment.bottomRight)))),
        if(imageUrl.isEmpty)
          Positioned(right:12,top:18,bottom:18,child:SizedBox(width:132,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              _paymentBadge(Icons.account_balance,'BANK'),
              const SizedBox(width:7),
              _paymentBadge(Icons.qr_code_2,'QRIS'),
            ]),
            const SizedBox(height:8),
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              _paymentBadge(Icons.account_balance_wallet,'E-WALLET'),
              const SizedBox(width:7),
              _paymentBadge(Icons.credit_card,'KARTU'),
            ]),
            const SizedBox(height:7),
            const Text('PILIH YANG NYAMAN',textAlign:TextAlign.center,style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:9,letterSpacing:.6)),
          ]))),
        Positioned.fill(child:Container(color:Colors.black.withOpacity(.56))),
        Positioned(right:-22,top:-28,child:Icon(icon,size:180,color:Colors.white.withOpacity(.10))),
        Positioned(right:10,bottom:-22,child:Icon(Icons.verified_user,size:110,color:const Color(0xFFFFC247).withOpacity(.15))),
        Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(eyebrow.toUpperCase(),style:const TextStyle(color:Color(0xFFFFD36A),fontWeight:FontWeight.bold,fontSize:11,letterSpacing:1)),
          const SizedBox(height:8),
          Text(title,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:19,height:1.18)),
          const SizedBox(height:6),
          Text(detail,style:const TextStyle(color:Colors.white,fontSize:12,height:1.25)),
          const Spacer(),
          Wrap(spacing:6,runSpacing:6,children:marks.map(_pill).toList()),
        ])),
      ])),
    );
  }
  @override Widget build(BuildContext context)=>Column(children:[
    SizedBox(height:184,child:PageView(controller:controller,onPageChanged:(v)=>setState(()=>page=v),children:[
      _slide(eyebrow:'KreditKu',title:'Smartphone impian lebih dekat',detail:'Pilih handphone favorit dan lihat simulasi cicilan langsung dari aplikasi.',icon:Icons.shield_moon,imageUrl:'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?auto=format&fit=crop&w=1200&q=85',marks:['Pilihan HP','Proses terarah']),
      _slide(eyebrow:'Katalog handphone',title:'Temukan smartphone yang cocok',detail:'Jelajahi pilihan produk dan periksa harga serta rincian cicilan dengan jelas.',icon:Icons.verified,imageUrl:'https://images.unsplash.com/photo-1511707171634-5f897ff02aa9?auto=format&fit=crop&w=1200&q=85',marks:['Beragam pilihan','Info produk']),
      _slide(eyebrow:'Pembayaran praktis',title:'Bayar jadi lebih gampang!',detail:'Transfer bank, QRIS, Virtual Account, atau dompet digital. Pilih metode yang tersedia di KreditKu, lalu ikuti petunjuk pembayarannya.',icon:Icons.account_balance,imageUrl:'',marks:['Praktis & fleksibel','Metode sesuai pilihan Admin']),
      _slide(eyebrow:'Pesanan KreditKu',title:'Pesanan diproses dengan tertib',detail:'Pantau status pengajuan, pembayaran uang muka, dan pengiriman dari aplikasi.',icon:Icons.local_shipping,imageUrl:'https://images.unsplash.com/photo-1523275335684-37898b6baf30?auto=format&fit=crop&w=1200&q=85',marks:['Status pesanan','Info pengiriman']),
      _slide(eyebrow:'KreditKu',title:'Saatnya upgrade smartphone',detail:'Pilih produk yang Anda butuhkan dan ajukan cicilan sesuai ketentuan yang tersedia.',icon:Icons.phone_android,imageUrl:'https://images.unsplash.com/photo-1510557880182-3d4d3cba35a5?auto=format&fit=crop&w=1200&q=85',marks:['Pilih produk','Simulasi cicilan']),
    ])),
    const SizedBox(height:8),
    Row(mainAxisAlignment:MainAxisAlignment.center,children:List.generate(5,(i)=>AnimatedContainer(duration:const Duration(milliseconds:220),margin:const EdgeInsets.symmetric(horizontal:3),width:page==i?18:7,height:7,decoration:BoxDecoration(color:page==i?const Color(0xFF145DA0):Colors.blueGrey.shade200,borderRadius:BorderRadius.circular(8))))),
  ]);
}

Widget brandedBackground(Widget child)=>Stack(children:[
  Positioned.fill(child:Center(child:IgnorePointer(child:Opacity(opacity:0.07,child:const KreditKuLogo(size:205))))),
  Positioned.fill(child:child),
]);

String money(dynamic value) => NumberFormat.currency(locale:'id_ID',symbol:'Rp ',decimalDigits:0).format((value as num?) ?? 0);
).firstMatch(tag);
      if (match == null) {
        debugPrint('KreditKu updater: format tag rilis tidak valid: $tag');
        return;
      }
      final versionName = match.group(1)!;
      final latestBuild = int.tryParse(match.group(2)!) ?? 0;
      final current = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(current.buildNumber) ?? 0;
      if (latestBuild <= currentBuild || !context.mounted) return;
      final assets = (release['assets'] as List<dynamic>? ?? []);
      final apkAssets = assets.whereType<Map<String, dynamic>>().where((a) =>
        (a['name'] ?? '').toString().toLowerCase().endsWith('.apk'));
      if (apkAssets.isEmpty) return;
      final downloadUrl = apkAssets.first['browser_download_url']?.toString();
      if (downloadUrl == null || downloadUrl.isEmpty) return;

      _dialogShown = true;
      final shouldUpdate = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pembaruan KreditKu tersedia'),
          content: Text('Versi terbaru ' + pieces[0] + ' sudah tersedia. Perbarui aplikasi agar Anda mendapatkan versi terbaru.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Nanti')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Update Sekarang')),
          ],
        ),
      );
      if (shouldUpdate != true || !context.mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => const AlertDialog(
          content: Row(children: [
            SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
            SizedBox(width: 16),
            Expanded(child: Text('Mengunduh pembaruan KreditKu...')),
          ]),
        ),
      );
      var progressDialogOpen = true;
      try {
        final client = http.Client();
        try {
          final download = await client.get(Uri.parse(downloadUrl)).timeout(const Duration(minutes: 5));
          if (download.statusCode != 200) throw Exception('Unduhan gagal (' + download.statusCode.toString() + ').');
          final directory = await getTemporaryDirectory();
          final file = File(directory.path + '/kreditku-update-' + pieces[1] + '.apk');
          await file.writeAsBytes(download.bodyBytes, flush: true);
          if (!context.mounted) return;
          Navigator.of(context, rootNavigator: true).pop();
          progressDialogOpen = false;
          final result = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
          if (result.type != ResultType.done && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('APK sudah diunduh, tetapi pemasang belum terbuka: ' + result.message)),
            );
          }
        } finally {
          client.close();
        }
      } catch (error) {
        if (context.mounted) {
          if (progressDialogOpen) Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Pembaruan gagal diunduh. Periksa internet lalu coba lagi. (' + error.toString() + ')')),
          );
        }
      }
    } catch (_) {
      // Update checks are non-blocking; users can keep using the current app if offline.
    } finally {
      _dialogShown = false;
    }
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}
class _AuthGateState extends State<AuthGate> {
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  StreamSubscription<AuthState>? _authSubscription;
  bool _verificationPending = false;
  bool _emailVerified = false;
  bool _recoveringPassword = false;
  bool _permissionPromptStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _requestFirstInstallPermissions();
      if (mounted) await KreditKuUpdateService.checkAndPrompt(context);
    });
    _authSubscription = supabase.auth.onAuthStateChange.listen((state) async {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        if(mounted) setState(()=>_recoveringPassword=true);
      }
      if (_verificationPending && state.event == AuthChangeEvent.signedIn) {
        try { await supabase.auth.signOut(); } catch (_) {}
        if (mounted) setState(() => _emailVerified = true);
      }
    });
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleAuthLink);
    _checkInitialLink();
  }


  Future<void> _requestFirstInstallPermissions() async {
    if (_permissionPromptStarted) return;
    _permissionPromptStarted = true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('first_install_permissions_asked') == true || !mounted) return;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
      title: const Text('Izin untuk menggunakan KreditKu'),
      content: const Text('Lokasi membantu alamat/pengiriman, foto digunakan untuk dokumen pengajuan, dan kontak membantu memilih kontak darurat. Anda dapat menyetujui atau menolak setiap izin.'),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Lanjutkan'))],
    ));
    if (!mounted) return;
    await Permission.locationWhenInUse.request();
    await Permission.photos.request();
    await Permission.contacts.request();
    await prefs.setBool('first_install_permissions_asked', true);
  }

  Future<void> _checkInitialLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) await _handleAuthLink(uri);
    } catch (_) {}
  }

  Future<void> _handleAuthLink(Uri uri) async {
    if (uri.scheme != 'kreditku' || uri.host != 'auth-callback') return;
    if(uri.queryParameters['type']=='recovery') {
      if(mounted) setState(()=>_recoveringPassword=true);
      return;
    }
    _verificationPending = true;
    if (supabase.auth.currentSession != null) {
      try { await supabase.auth.signOut(); } catch (_) {}
      if (mounted) setState(() => _emailVerified = true);
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: supabase.auth.onAuthStateChange,
    builder: (context, snapshot) => _recoveringPassword && supabase.auth.currentSession != null
      ? const ResetPasswordPage()
      : supabase.auth.currentSession == null
        ? LoginPage(successMessage: _emailVerified ? 'Email berhasil diverifikasi. Silakan login.' : null)
        : const HomeRouter(),
  );
}

Future<void> showPaymentImageDialog(BuildContext context, String path, String title) async {
  final url = supabase.storage.from('product-images').getPublicUrl(path);
  await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
    title: Text(title),
    content: SizedBox(width: double.maxFinite, height: MediaQuery.of(dialogContext).size.height * 0.58,
      child: InteractiveViewer(minScale: 0.7, maxScale: 5, child: Center(child: Image.network(url, fit: BoxFit.contain,
        errorBuilder: (context, error, stack) => const Text('Gambar tidak dapat ditampilkan.'),
        loadingBuilder: (context, child, progress) => progress == null ? child : const Center(child: CircularProgressIndicator()))))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')),
      FilledButton.icon(onPressed: () async {
        try {
          final bytes = await supabase.storage.from('product-images').download(path);
          await Gal.putImageBytes(bytes, name: 'KreditKu_image');
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gambar berhasil disimpan ke galeri.')));
        } catch (_) {
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gambar belum dapat diunduh. Periksa koneksi dan izin galeri.')));
        }
      }, icon: const Icon(Icons.download), label: const Text('Unduh gambar')),
    ],
  ));
}

class LoginPage extends StatefulWidget {
  final String? successMessage;
  const LoginPage({super.key, this.successMessage});
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final fullName = TextEditingController();
  final phone = TextEditingController();
  final referralCode = TextEditingController();
  bool busy = false, registering = false;
  String? error;
  Future<void> forgotPassword() async {
    final target=email.text.trim();
    if(target.isEmpty){setState(()=>error='Masukkan email akun Anda terlebih dahulu.');return;}
    setState(()=>busy=true);
    try {
      await supabase.auth.resetPasswordForEmail(target,redirectTo:emailVerificationRedirect);
      if(mounted) setState(()=>error='Tautan untuk mengatur ulang kata sandi telah dikirim ke email Anda. Periksa kotak masuk dan folder spam.');
    } on AuthException catch(e) { if(mounted)setState(()=>error=e.message); }
    catch(_) { if(mounted)setState(()=>error='Permintaan reset kata sandi gagal. Periksa koneksi internet.'); }
    if(mounted)setState(()=>busy=false);
  }
  Future<void> login() async {
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } on AuthException catch (e) { if (mounted) setState(() => error = e.message); }
    catch (_) { if (mounted) setState(() => error = 'Tidak dapat masuk. Periksa koneksi internet.'); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> register() async {
    if (fullName.text.trim().isEmpty || password.text.length < 6) {
      setState(() => error = 'Isi nama lengkap dan gunakan kata sandi minimal 6 karakter.');
      return;
    }
    final referral = referralCode.text.trim().toUpperCase();
    if (referral.isEmpty) {
      setState(() => error = 'Kode marketing/referral wajib diisi untuk melanjutkan pendaftaran.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final validReferral = await supabase.rpc('validate_marketing_referral_code', params: {'p_code': referral});
      if (validReferral != true) {
        if (mounted) setState(() { busy = false; error = 'Kode marketing tidak valid atau sudah tidak aktif. Periksa kembali kode dari marketing Anda.'; });
        return;
      }
      final response = await supabase.auth.signUp(
        email: email.text.trim(),
        password: password.text,
        emailRedirectTo: emailVerificationRedirect,
        data: {'full_name': fullName.text.trim(), 'phone': phone.text.trim(), 'referral_code': referral},
      );
      if (mounted && response.session == null) {
        setState(() { registering = false; error = null; });
      }
    } on AuthException catch (e) {
      if (mounted) {
        final message = e.message.toLowerCase();
        setState(() => error = message.contains('already registered') || message.contains('user already')
          ? 'Email ini sudah terdaftar. Silakan masuk, atau gunakan email lain untuk akun pelanggan.'
          : e.message);
      }
    } on SocketException {
      if (mounted) setState(() => error = 'HP tidak dapat menemukan server KreditKu. Periksa jaringan internet, coba ganti Wi-Fi/data seluler, lalu coba lagi. Jika masih gagal, periksa pengaturan DNS Pribadi atau VPN.');
    } catch (e) {
      if (mounted) setState(() => error = 'Pendaftaran belum berhasil. Periksa koneksi internet lalu coba lagi. Detail: ${e.runtimeType}');
    }
    if (mounted) setState(() => busy = false);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft,end: Alignment.bottomRight,colors:[Color(0xFF092B72),Color(0xFF1769C2),Color(0xFF713CCB)])),
      child: Stack(children:[
        Positioned(right:-55,top:-45,child:Container(width:190,height:190,decoration:BoxDecoration(color:Colors.white.withOpacity(.08),shape:BoxShape.circle))),
        Positioned(left:-65,bottom:-55,child:Container(width:220,height:220,decoration:BoxDecoration(color:const Color(0xFFFFC247).withOpacity(.13),shape:BoxShape.circle))),
        Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Card(
          elevation:18,shadowColor:Colors.black38,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(28)),
          child:Padding(padding:const EdgeInsets.fromLTRB(22,26,22,22),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const KreditKuLogo(size: 76),
      const SizedBox(height: 8),
      const Text('Wujudkan Smartphone impian anda bersama kami.', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF145DA0),fontSize:15)),
      const SizedBox(height: 16),
      ClipRRect(borderRadius:BorderRadius.circular(18),child:SizedBox(height:116,width:double.infinity,child:Stack(fit:StackFit.expand,children:[
        Image.network('https://images.unsplash.com/photo-1512499617640-c74ae3a79d37?auto=format&fit=crop&w=1200&q=85',fit:BoxFit.cover,loadingBuilder:(context,child,progress)=>progress==null?child:Container(color:const Color(0xFF145DA0),child:const Center(child:CircularProgressIndicator(color:Colors.white,strokeWidth:2))),errorBuilder:(c,e,s)=>Container(color:const Color(0xFF145DA0))),
        Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,colors:[Color(0xDD082D69),Color(0x332B72C7)]))),
        const Padding(padding:EdgeInsets.all(14),child:Align(alignment:Alignment.centerLeft,child:Text('Upgrade smartphone\nimpian Anda bersama KreditKu',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:17,height:1.2)))),
      ]))),
      const SizedBox(height: 22),
      if (registering) ...[
        TextField(controller: fullName, decoration: const InputDecoration(labelText: 'Nama lengkap', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor HP', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: referralCode, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Kode marketing / referral *', hintText: 'Masukkan kode dari marketing', helperText: 'Wajib diisi agar pendaftaran dapat dilanjutkan', border: OutlineInputBorder())),
        const SizedBox(height: 12),
      ],
      TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Kata sandi minimal 6 karakter', border: OutlineInputBorder())),
      if (widget.successMessage != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.successMessage!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600))),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 18),
      FilledButton(onPressed: busy ? null : (registering ? register : login), child: Text(busy ? 'Memproses...' : registering ? 'Buat akun pelanggan' : 'Masuk')),
      if(!registering) Align(alignment:Alignment.centerRight,child:TextButton(onPressed:busy?null:forgotPassword,child:const Text('Lupa password?'))),
      TextButton(onPressed: busy ? null : () => setState(() { registering = !registering; error = null; }), child: Text(registering ? 'Sudah punya akun? Masuk' : 'Daftar sebagai pelanggan')),
      const SizedBox(height: 8),
      const Text('Harap pastikan isi seluruh data dengan benar.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 22),
      const Text('PT KREDITKU INDO DIGITAL', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 0.7, color: Color(0xFF145DA0))),
    ])))))),
      ]),
    ),
  );
  @override
  void dispose() { email.dispose(); password.dispose(); fullName.dispose(); phone.dispose(); referralCode.dispose(); super.dispose(); }
}

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key});
  @override State<ResetPasswordPage> createState()=>_ResetPasswordPageState();
}
class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final password=TextEditingController(),confirm=TextEditingController();
  bool busy=false; String? message; bool success=false;
  Future<void> save() async {
    if(password.text.length<6){setState(()=>message='Kata sandi minimal 6 karakter.');return;}
    if(password.text!=confirm.text){setState(()=>message='Konfirmasi kata sandi tidak sama.');return;}
    setState(()=>busy=true);
    try { await supabase.auth.updateUser(UserAttributes(password:password.text)); if(mounted)setState(() { message='Kata sandi berhasil diubah. Tekan tombol di bawah untuk kembali ke login.'; success=true; }); }
    on AuthException catch(e){if(mounted)setState(()=>message=e.message);}
    catch(_){if(mounted)setState(()=>message='Kata sandi belum dapat diperbarui. Coba lagi.');}
    if(mounted)setState(()=>busy=false);
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Buat kata sandi baru')),body:ListView(padding:const EdgeInsets.all(24),children:[
    const Text('Masukkan kata sandi baru untuk akun KreditKu.'),const SizedBox(height:14),
    TextField(controller:password,obscureText:true,decoration:const InputDecoration(labelText:'Kata sandi baru',border:OutlineInputBorder())),const SizedBox(height:12),
    TextField(controller:confirm,obscureText:true,decoration:const InputDecoration(labelText:'Ulangi kata sandi baru',border:OutlineInputBorder())),const SizedBox(height:14),
    if(message!=null)Text(message!,style:TextStyle(color:success?Colors.green:Colors.red)),
    const SizedBox(height:12),FilledButton(onPressed:busy||success?null:save,child:Text(busy?'Menyimpan...':success?'Berhasil':'Simpan kata sandi')),
    if(success)TextButton(onPressed:()async{await supabase.auth.signOut();},child:const Text('Kembali ke halaman masuk')),
  ]));
  @override void dispose(){password.dispose();confirm.dispose();super.dispose();}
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
      final suspended = await supabase.from('account_suspensions').select('user_id').eq('user_id',user.id).maybeSingle();
      if (!mounted) return;
      if(suspended!=null){setState(()=>role='suspended');return;}
      final row = await supabase.from('profiles').select('role').eq('id', user.id).maybeSingle();
      if (!mounted) return;
      setState(() => role = row?['role']?.toString() ?? 'customer');
    } catch (_) { if (mounted) setState(() { role = 'customer'; failure = 'Profil belum dapat dimuat. Beberapa fitur mungkin belum tersedia.'; }); }
  }
  @override
  Widget build(BuildContext context) {
    if (role == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if(role=='suspended') return Scaffold(body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.lock_outline,size:54,color:Colors.red),const SizedBox(height:12),const Text('Akun dinonaktifkan oleh Admin KreditKu.',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('Silakan hubungi Admin melalui layanan resmi KreditKu jika Anda merasa ini adalah kekeliruan.'),const SizedBox(height:16),FilledButton(onPressed:()=>supabase.auth.signOut(),child:const Text('Keluar'))]))));
    return role == 'admin' ? AdminPage(warning: failure) : CustomerPage(warning: failure);
  }
}

class CustomerPage extends StatefulWidget {
  final String? warning;
  const CustomerPage({super.key, this.warning});
  @override State<CustomerPage> createState()=>_CustomerPageState();
}
class _CustomerPageState extends State<CustomerPage> with WidgetsBindingObserver {
  int tab=0;
  late Future<List<Map<String,dynamic>>> products;
  late Future<Map<String,dynamic>?> verification;
  late Future<bool> hasOpenCredit;
  late Future<bool> hasApprovedProductApplication;
  late Future<Map<String,dynamic>?> approvedApplication;
  String selectedBrand='SEMUA';
  bool customerProductsGridView=false;
  static const brands=['SEMUA','IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'];
  RealtimeChannel? notificationChannel;
  RealtimeChannel? applicationChannel;
  RealtimeChannel? productChannel;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    products=loadProducts(); verification=loadVerification(); hasOpenCredit=loadOpenCredit(); hasApprovedProductApplication=loadApprovedProductApplication(); approvedApplication=loadActiveApprovedApplication();
    final uid=supabase.auth.currentUser!.id;
    productChannel=supabase.channel('customer-products-live-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'products',callback:(_){if(!mounted)return;setState(()=>products=loadProducts());}).subscribe();
    applicationChannel=supabase.channel('customer-applications-live-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'credit_applications',filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:uid),callback:(_){if(!mounted)return;setState(() {hasOpenCredit=loadOpenCredit();hasApprovedProductApplication=loadApprovedProductApplication();approvedApplication=loadActiveApprovedApplication();});}).subscribe();
    notificationChannel=supabase.channel('customer-floating-notifications-$uid')
      .onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'customer_notifications',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:uid),
        callback:(payload){if(!mounted)return;final row=payload.newRecord;ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior:SnackBarBehavior.floating,duration:const Duration(seconds:5),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text((row['title']??'Notifikasi KreditKu').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),Text((row['message']??'Ada pembaruan untuk akun Anda.').toString())]),action:SnackBarAction(label:'Buka',onPressed:()=>setState(()=>tab=4))));}).subscribe();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&mounted){setState(()=>products=loadProducts());}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);final ch=notificationChannel;if(ch!=null)supabase.removeChannel(ch);final ac=applicationChannel;if(ac!=null)supabase.removeChannel(ac);final pc=productChannel;if(pc!=null)supabase.removeChannel(pc);super.dispose();}
  Future<List<Map<String,dynamic>>> loadProducts() async=>List<Map<String,dynamic>>.from(await supabase.from('products').select().eq('is_active',true).gt('stock',0).order('brand'));
  Future<Map<String,dynamic>?> loadVerification() async=>await supabase.from('customer_verifications').select().eq('customer_id',supabase.auth.currentUser!.id).maybeSingle();
  Future<bool> loadApprovedProductApplication() async {
    final rows=await supabase.from('credit_applications').select('id').eq('customer_id',supabase.auth.currentUser!.id).eq('status','approved').limit(1);
    return (rows as List).isNotEmpty;
  }
  Future<Map<String,dynamic>?> loadActiveApprovedApplication() async => await supabase.from('credit_applications').select('*,down_payment_submissions(*)').eq('customer_id',supabase.auth.currentUser!.id).eq('status','approved').order('created_at',ascending:false).limit(1).maybeSingle();
  Future<bool> loadOpenCredit() async {
    final uid=supabase.auth.currentUser!.id;
    final pending=await supabase.from('credit_applications').select('id').eq('customer_id',uid).inFilter('status',['submitted','reviewing']).limit(1);
    if((pending as List).isNotEmpty)return true;
    final contracts=List<Map<String,dynamic>>.from(await supabase.from('credit_contracts').select('id,installments(amount_due,amount_paid),credit_applications(status)').eq('customer_id',uid));
    for(final contract in contracts){
      final application=contract['credit_applications'] as Map<String,dynamic>?;
      if(application?['status']=='cancelled')continue;
      final installments=List<Map<String,dynamic>>.from(contract['installments']??[]);
      if(installments.any((i)=>((i['amount_paid'] as num?)??0)<((i['amount_due'] as num?)??0)))return true;
    }
    return false;
  }
  Future<void> refresh() async{setState((){products=loadProducts();verification=loadVerification();hasOpenCredit=loadOpenCredit();hasApprovedProductApplication=loadApprovedProductApplication();approvedApplication=loadActiveApprovedApplication();});await Future.wait([products,verification,hasOpenCredit,hasApprovedProductApplication,approvedApplication]);}
  Widget _home(){
    return ListView(padding:const EdgeInsets.all(16),children:[
      const PromoBanner(),
      const SizedBox(height:16),
      const Text('Layanan KreditKu',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      const SizedBox(height:10),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,mainAxisSpacing:10,crossAxisSpacing:10,childAspectRatio:1.28,children:[
        _homeTile(Icons.assignment_outlined,'Isi Pengajuan','Verifikasi data diri',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification()))),
        _homeTile(Icons.fact_check_outlined,'Cek Status','Lihat hasil pengajuan',()=>setState(()=>tab=1)),
        _homeTile(Icons.account_balance_wallet_outlined,'Metode Pembayaran','Lihat pembayaran pengajuan',()=>setState(()=>tab=3)),
        _homeTile(Icons.account_balance_wallet_outlined,'Bayar / Cicilan','Pengajuan dan pembayaran',()=>setState(()=>tab=3)),
      ]),
      const SizedBox(height:16),
      FutureBuilder<Map<String,dynamic>?>(future:verification,builder:(context,snap){
        final row=snap.data; final status=(row?['status']??'belum').toString();
        if(status=='approved')return Card(color:Colors.green.shade50,child:const ListTile(leading:Icon(Icons.verified,color:Colors.green,size:30),title:Text('Data Anda telah terverifikasi'),subtitle:Text('Silakan pilih produk untuk melanjutkan.')));
        if(status=='pending'||status=='reviewing')return Card(child:const ListTile(leading:Icon(Icons.hourglass_top,color:Colors.orange),title:Text('Verifikasi sedang diproses'),subtitle:Text('Tim Admin sedang memeriksa data Anda.')));
        return Card(child:ListTile(leading:const Icon(Icons.info_outline),title:Text(status=='rejected'?'Data perlu diperbaiki':'Mulai pengajuan Anda'),subtitle:Text(status=='rejected'?(row?['admin_note']??'Silakan periksa kembali data Anda.').toString():'Isi pengajuan data diri agar dapat memilih produk.'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification()))));
      }),
    ]);
  }
  Widget _homeTile(IconData icon,String title,String subtitle,VoidCallback action)=>Card(clipBehavior:Clip.antiAlias,elevation:2,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),child:InkWell(borderRadius:BorderRadius.circular(18),onTap:action,child:Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFFEAF4FF),Color(0xFFFFFFFF)])),padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:44,height:44,decoration:BoxDecoration(color:const Color(0xFF145DA0),borderRadius:BorderRadius.circular(13)),child:Icon(icon,size:25,color:Colors.white)),const SizedBox(height:10),Text(title,style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF12345A))),Text(subtitle,style:const TextStyle(fontSize:11,color:Colors.black54))]))));
  Future<void> cancelApprovedApplication(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Batalkan pengajuan?'),content:const Text('Pengajuan akan ditandai dibatalkan oleh pelanggan. Setelah dibatalkan, Anda dapat memilih produk dan mengajukan kembali.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Ya, batalkan'))]));
    if(yes!=true)return;
    try{final sub=await supabase.from('down_payment_submissions').select('id').eq('application_id',row['id']).maybeSingle();if(sub!=null){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan tidak dapat dibatalkan karena konfirmasi pembayaran uang muka sudah dikirim.')));return;}await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'customer'}).eq('id',row['id']).eq('status','approved');if(mounted){await refresh();ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan dibatalkan. Anda sekarang dapat mengajukan produk kembali.')));}}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat dibatalkan. Silakan coba lagi.')));}
  }
  Widget _statusPage()=>FutureBuilder<Map<String,dynamic>?>(future:verification,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return const Center(child:Text('Status belum dapat dimuat. Periksa koneksi lalu coba lagi.'));
    final row=snap.data;
    if(row==null)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.assignment_outlined,size:48),const Text('Anda belum mengisi pengajuan verifikasi.'),FilledButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification())),child:const Text('Isi Pengajuan'))]));
    final status=(row['status']??'pending').toString();
    final approved=status=='approved', rejected=status=='rejected';
    return ListView(padding:const EdgeInsets.all(18),children:[
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[Icon(approved?Icons.verified:rejected?Icons.error_outline:Icons.hourglass_top,color:approved?Colors.green:rejected?Colors.red:Colors.orange,size:48),const SizedBox(height:8),Text(approved?'Data Anda telah terverifikasi dan disetujui':rejected?'Data perlu diperbaiki':'Pengajuan sedang diverifikasi',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:8),Text(approved?'Silakan pilih produk untuk melanjutkan.':(row['admin_note']??'Admin sedang melakukan pemeriksaan data.').toString(),textAlign:TextAlign.center)]))),
      ListTile(title:const Text('Nama lengkap'),subtitle:Text(row['full_name'].toString())),
      ListTile(title:const Text('Nomor HP'),subtitle:Text(row['phone'].toString())),
      ListTile(title:const Text('Status'),subtitle:Text(status.toUpperCase())),
      FutureBuilder<Map<String,dynamic>?>(future:approvedApplication,builder:(context,appSnap){
        if(appSnap.connectionState!=ConnectionState.done)return const Padding(padding:EdgeInsets.all(12),child:Center(child:CircularProgressIndicator()));
        final app=appSnap.data; final submissions=List<Map<String,dynamic>>.from(app?['down_payment_submissions']??[]); final paymentSubmitted=submissions.isNotEmpty;
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(approved&&app==null)FilledButton.icon(onPressed:()=>setState(()=>tab=2),icon:const Icon(Icons.phone_android),label:const Text('Pilih Produk')),
          if(approved&&app!=null)Wrap(spacing:8,runSpacing:8,children:[
            OutlinedButton.icon(onPressed:paymentSubmitted?null:()=>cancelApprovedApplication(app),icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pengajuan')),
            FilledButton.icon(onPressed:()=>setState(()=>tab=3),icon:const Icon(Icons.payment),label:const Text('Bayar Sekarang')),
          ]),
          if(approved&&paymentSubmitted)const Padding(padding:EdgeInsets.only(top:6),child:Text('Konfirmasi uang muka sudah dikirim. Pembatalan dinonaktifkan agar pembayaran yang sedang diperiksa tidak terputus.',style:TextStyle(fontSize:12,color:Colors.black54))),
        ]);
      }),      if(rejected)OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PreVerificationPage())).then((_)=>setState(()=>verification=loadVerification())),child:const Text('Perbaiki Data')),
    ]);
  });
  Widget _productsPage()=>FutureBuilder<List<Map<String,dynamic>>>(future:products,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return Center(child:TextButton(onPressed:()=>setState(()=>products=loadProducts()),child:const Text('Muat ulang katalog')));
    final rows=snap.data??[];
    final filtered=selectedBrand=='SEMUA'?rows:rows.where((p)=>(p['brand']??'').toString().toUpperCase()==selectedBrand).toList();
    return FutureBuilder<List<dynamic>>(future:Future.wait<dynamic>([verification,hasOpenCredit]),builder:(context,vs){
      if(vs.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      final v=vs.data?[0] as Map<String,dynamic>?;
      final verified=v?['status']=='approved';
      final locked=vs.data?[1] as bool? ?? false;
      return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(14),children:[
        const PromoBanner(),const SizedBox(height:12),
        Row(children:[const Expanded(child:Text('Katalog handphone',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),IconButton.filledTonal(tooltip:customerProductsGridView?'Tampilan daftar':'Tampilan dua kolom',onPressed:()=>setState(()=>customerProductsGridView=!customerProductsGridView),icon:Icon(customerProductsGridView?Icons.view_list:Icons.grid_view))]),
        Text(verified?'Lihat referensi produk dan pilih handphone yang Anda inginkan.':'Katalog dapat dilihat sebagai referensi. Pengajuan aktif setelah verifikasi awal disetujui.',style:const TextStyle(color:Colors.black54)),
        if(locked)const Card(child:ListTile(leading:Icon(Icons.lock_clock,color:Colors.orange),title:Text('Pengajuan sedang berjalan'),subtitle:Text('Pengajuan baru terbuka kembali setelah seluruh cicilan sebelumnya lunas.'))),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:selectedBrand,decoration:const InputDecoration(labelText:'Kategori merek HP',border:OutlineInputBorder()),items:brands.map((b)=>DropdownMenuItem(value:b,child:Text(b=='SEMUA'?'Semua merek':b))).toList(),onChanged:(v)=>setState(()=>selectedBrand=v??'SEMUA')),
        const SizedBox(height:10),
        if(filtered.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('Belum ada produk tersedia.',textAlign:TextAlign.center)),
        if(customerProductsGridView)
          GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:filtered.length,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:.66),itemBuilder:(context,index){
            final p=filtered[index];
            return Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Expanded(child:(p['image_path']??'').toString().isEmpty?const Icon(Icons.phone_android,size:54):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image,size:40))),
              Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${p['brand']} ${p['model']}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
                Text(money(p['cash_price']),style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.bold)),
                Text('Uang muka mulai ${money(p['down_payment'])}',style:const TextStyle(fontSize:11)),
                const SizedBox(height:5),
                SizedBox(width:double.infinity,child:FilledButton(onPressed:!verified||locked?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ApplyPage(product:p))).then((_)=>refresh()),child:Text(!verified?'Verifikasi dahulu':locked?'Cicilan berjalan':'Ajukan'))),
              ]))
            ]));
          })
        else ...filtered.map((p)=>Card(clipBehavior:Clip.antiAlias,child:Padding(padding:const EdgeInsets.all(12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          SizedBox(width:105,height:120,child:(p['image_path']??'').toString().isEmpty?const Icon(Icons.phone_android,size:52):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${p['brand']} ${p['model']}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
            Text('Harga: ${money(p['cash_price'])}'),Text('Uang muka awal: ${money(p['down_payment'])} • Bunga flat: ${p['monthly_flat_interest']}%'),
            const SizedBox(height:8),SizedBox(width:double.infinity,child:FilledButton(onPressed:!verified||locked?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ApplyPage(product:p))).then((_)=>refresh()),child:Text(!verified?'Verifikasi dahulu':locked?'Cicilan berjalan':'Pilih produk & ajukan'))),
          ]))
        ])))),
      ]));
    });
  });
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('KreditKu'),actions:[if(tab!=0)IconButton(tooltip:'Beranda',onPressed:()=>setState(()=>tab=0),icon:const Icon(Icons.home_outlined)),IconButton(tooltip:'Notifikasi',onPressed:()=>setState(()=>tab=5),icon:const Icon(Icons.notifications_outlined)),IconButton(onPressed:refresh,icon:const Icon(Icons.refresh)),IconButton(onPressed:()=>supabase.auth.signOut(),icon:const Icon(Icons.logout))]),
    body:brandedBackground(tab==0?_home():tab==1?Container(color:const Color(0xFFF4F8FD),child:_statusPage()):tab==2?_productsPage():tab==3?const CustomerHistory():tab==4?const CustomerProfile():const CustomerNotificationsPage()),
    floatingActionButton:tab==0?FloatingActionButton.extended(
      onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const LiveChatPage(isAdmin:false))),
      icon:const Icon(Icons.chat_bubble_outline),label:const Text('Chat Admin'),
    ):null,
    bottomNavigationBar:NavigationBar(
      selectedIndex: const [0,2,4,5].contains(tab) ? [0,2,4,5].indexOf(tab) : 0,
      onDestinationSelected:(index)=>setState(()=>tab=[0,2,4,5][index]),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'Beranda'),
        NavigationDestination(icon:Icon(Icons.phone_android_outlined),selectedIcon:Icon(Icons.phone_android),label:'Produk'),
        NavigationDestination(icon:Icon(Icons.person_outline),selectedIcon:Icon(Icons.person),label:'Profil'),
        NavigationDestination(icon:Icon(Icons.notifications_outlined),selectedIcon:Icon(Icons.notifications),label:'Notifikasi'),
      ],
    ),
  );
}

class PreVerificationPage extends StatefulWidget {
  const PreVerificationPage({super.key});
  @override State<PreVerificationPage> createState()=>_PreVerificationPageState();
}
class _PreVerificationPageState extends State<PreVerificationPage>{
  final name=TextEditingController(),phone=TextEditingController(),address=TextEditingController(),job=TextEditingController(),salary=TextEditingController(),emergencyName=TextEditingController(),emergencyPhone=TextEditingController();
  XFile? ktp,kk,slip;
  bool busy=false,locked=false;String? error;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{try{final p=await supabase.from('profiles').select('full_name,phone').eq('id',supabase.auth.currentUser!.id).single();name.text=(p['full_name']??'').toString();phone.text=(p['phone']??'').toString();final old=await supabase.from('customer_verifications').select().eq('customer_id',supabase.auth.currentUser!.id).maybeSingle();if(old!=null&&old['status']!='rejected'){locked=true;} if(old!=null&&old['status']=='rejected'){name.text=old['full_name']??name.text;phone.text=old['phone']??phone.text;address.text=old['residential_address']??'';job.text=old['occupation']??'';salary.text=old['monthly_salary'].toString();emergencyName.text=old['emergency_contact_name']??'';emergencyPhone.text=old['emergency_contact_phone']??'';}}catch(_){}if(mounted)setState((){});}
  Future<void> _pick(String type)async{final f=await pickApplicationPhoto(context);if(f==null)return;setState(()=>type=='ktp'?ktp=f:type=='kk'?kk=f:slip=f);}
  Future<void> _submit()async{
    if(locked){setState(()=>error='Pengajuan data diri sudah dikirim.');return;}
    if([name,phone,address,job,salary,emergencyName,emergencyPhone].any((x)=>x.text.trim().isEmpty)){setState(()=>error='Lengkapi seluruh data diri terlebih dahulu.');return;}
    final pay=double.tryParse(salary.text.replaceAll('.','').replaceAll(',',''));if(pay==null||pay<=0){setState(()=>error='Masukkan penghasilan bulanan yang valid.');return;}
    if(ktp==null||kk==null||slip==null){setState(()=>error='Foto KTP, KK, dan slip gaji wajib diunggah.');return;}
    setState(()=>busy=true);try{
      final uid=supabase.auth.currentUser!.id,stamp=DateTime.now().millisecondsSinceEpoch.toString();
      final files={'ktp':ktp!,'kk':kk!,'slip_gaji':slip!};final paths=<String,String>{};
      for(final e in files.entries){final path='$uid/preverification_${e.key}_$stamp.jpg';await supabase.storage.from('private-documents').upload(path,File(e.value.path),fileOptions:const FileOptions(contentType:'image/jpeg'));paths[e.key]=path;}
      await supabase.from('customer_verifications').upsert({'customer_id':uid,'full_name':name.text.trim(),'phone':phone.text.trim(),'residential_address':address.text.trim(),'occupation':job.text.trim(),'monthly_salary':pay,'emergency_contact_name':emergencyName.text.trim(),'emergency_contact_phone':emergencyPhone.text.trim(),'ktp_path':paths['ktp'],'family_card_path':paths['kk'],'salary_slip_path':paths['slip_gaji'],'status':'pending','admin_note':'','reviewed_by':null,'reviewed_at':null},onConflict:'customer_id');
      await supabase.from('profiles').update({'full_name':name.text.trim(),'phone':phone.text.trim()}).eq('id',uid);
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan verifikasi berhasil dikirim. Silakan cek status secara berkala.')));Navigator.pop(context);}
    }catch(e){if(mounted)setState(()=>error='Pengajuan belum berhasil dikirim. Periksa koneksi dan foto dokumen.');}
    if(mounted)setState(()=>busy=false);
  }
  @override void dispose(){for(final x in [name,phone,address,job,salary,emergencyName,emergencyPhone]){x.dispose();}super.dispose();}
  Widget _field(TextEditingController c,String label,{TextInputType type=TextInputType.text,int lines=1})=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,keyboardType:type,maxLines:lines,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  Widget _upload(String label,String type,XFile? file)=>Padding(padding:const EdgeInsets.only(bottom:9),child:OutlinedButton.icon(onPressed:busy?null:()=>_pick(type),icon:const Icon(Icons.upload_file),label:Text(file==null?'Upload $label':'$label: ${file.name}')));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Isi Pengajuan Verifikasi')),body:locked?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.lock_outline,size:54,color:Color(0xFF145DA0)),const Text('Pengajuan data diri sudah terkirim',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const Text('Menu pengajuan dikunci agar data tidak dikirim berulang. Pantau hasilnya melalui Cek Status.',textAlign:TextAlign.center),const SizedBox(height:12),FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('Kembali'))]))) : ListView(padding:const EdgeInsets.all(18),children:[
    const Text('Lengkapi data diri untuk verifikasi awal. Data alamat pengiriman, pilihan HP, uang muka, dan pembayaran diisi setelah disetujui.',style:TextStyle(color:Colors.black54)),
    const SizedBox(height:14),_field(name,'Nama lengkap'),_field(phone,'Nomor HP',type:TextInputType.phone),_field(address,'Alamat domisili',lines:2),_field(job,'Pekerjaan'),_field(salary,'Penghasilan per bulan (Rp)',type:TextInputType.number),_field(emergencyName,'Nama kontak darurat'),_field(emergencyPhone,'Nomor kontak darurat',type:TextInputType.phone),
    const Divider(height:24),const Text('Dokumen verifikasi',style:TextStyle(fontWeight:FontWeight.bold)),_upload('Foto KTP','ktp',ktp),_upload('Foto Kartu Keluarga','kk',kk),_upload('Foto slip gaji','slip',slip),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),const SizedBox(height:10),FilledButton(onPressed:busy?null:_submit,child:busy?const CircularProgressIndicator():const Text('Kirim untuk Verifikasi')),
  ]));
}
class CustomerNotificationsPage extends StatefulWidget {
  const CustomerNotificationsPage({super.key});
  @override State<CustomerNotificationsPage> createState()=>_CustomerNotificationsPageState();
}
class _CustomerNotificationsPageState extends State<CustomerNotificationsPage> {
  late Future<List<Map<String,dynamic>>> items;
  RealtimeChannel? channel;
  Future<List<Map<String,dynamic>>> load() async =>
    List<Map<String,dynamic>>.from(await supabase.from('customer_notifications').select('*')
      .eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false).limit(100));
  @override void initState(){
    super.initState();items=load();
    channel=supabase.channel('customer-notification-center-${supabase.auth.currentUser!.id}')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'customer_notifications',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'customer_id',value:supabase.auth.currentUser!.id),
        callback:(_){if(mounted)setState(()=>items=load());}).subscribe();
  }
  @override void dispose(){final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  Future<void> openMessage(Map<String,dynamic> row) async {
    if(row['read_at']==null){
      try{await supabase.from('customer_notifications').update({'read_at':DateTime.now().toIso8601String()}).eq('id',row['id']);}catch(_){}
    }
    if(!mounted)return;
    showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text((row['title']??'Pesan KreditKu').toString()),
      content:Text((row['message']??'').toString()),
      actions:[FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Mengerti'))],
    ));
    setState(()=>items=load());
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:items,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>items=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang pesan')));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada pesan. Informasi pengajuan, pembayaran, dan pengiriman akan tampil di sini.',textAlign:TextAlign.center)));
      return RefreshIndicator(onRefresh:()async{setState(()=>items=load());await items;},child:ListView(padding:const EdgeInsets.all(12),children:[
        const Padding(padding:EdgeInsets.all(8),child:Text('Pesan dan notifikasi KreditKu',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
        ...rows.map((r)=>Card(child:ListTile(
          leading:CircleAvatar(backgroundColor:r['read_at']==null?const Color(0xFFE5F1FF):Colors.grey.shade200,
            child:Icon(r['notification_type']=='shipping'?Icons.local_shipping:r['notification_type']=='payment'?Icons.payments:Icons.notifications_active,color:const Color(0xFF145DA0))),
          title:Text((r['title']??'Notifikasi').toString(),style:TextStyle(fontWeight:r['read_at']==null?FontWeight.bold:FontWeight.normal)),
          subtitle:Text((r['message']??'').toString(),maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:r['read_at']==null?const Icon(Icons.circle,size:10,color:Color(0xFF145DA0)):const Icon(Icons.chevron_right),
          onTap:()=>openMessage(r),
        ))),
      ]));
    });
}


class CustomerContractApprovalPage extends StatefulWidget {
  final Map<String,dynamic> contract;
  const CustomerContractApprovalPage({super.key,required this.contract});
  @override State<CustomerContractApprovalPage> createState()=>_CustomerContractApprovalPageState();
}
class _CustomerContractApprovalPageState extends State<CustomerContractApprovalPage> {
  final signedName=TextEditingController();
  bool consent=false,busy=false,loading=true;
  String customerName='';
  String? error;
  bool get alreadySigned=>widget.contract['contract_status']=='signed'||widget.contract['contract_status']=='legacy';
  @override void initState(){super.initState();_loadCustomer();}
  Future<void> _loadCustomer()async{
    try{final p=await supabase.from('profiles').select('full_name').eq('id',supabase.auth.currentUser!.id).single();customerName=(p['full_name']??'').toString();}catch(_){}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> _accept()async{
    if(!consent){setState(()=>error='Centang persetujuan kontrak terlebih dahulu.');return;}
    if(signedName.text.trim().toLowerCase()!=customerName.trim().toLowerCase()){
      setState(()=>error='Nama tanda tangan harus sama dengan nama lengkap pada akun Anda.');return;
    }
    setState(()=>busy=true);
    try{
      await supabase.from('credit_contracts').update({
        'contract_status':'signed','signed_name':signedName.text.trim(),
        'accepted_at':DateTime.now().toIso8601String(),'accepted_by':supabase.auth.currentUser!.id,
      }).eq('id',widget.contract['id']).eq('contract_status','pending_signature');
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan kontrak berhasil disimpan.')));Navigator.pop(context,true);}
    }on PostgrestException catch(e){if(mounted)setState(()=>error='Kontrak belum dapat disetujui: ${e.message}');}
    catch(_){if(mounted)setState(()=>error='Persetujuan kontrak gagal disimpan. Periksa koneksi lalu coba lagi.');}
    if(mounted)setState(()=>busy=false);
  }
  @override void dispose(){signedName.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final c=widget.contract;
    final snapshot=c['terms_snapshot'] is Map?Map<String,dynamic>.from(c['terms_snapshot'] as Map):<String,dynamic>{};
    final product=(snapshot['product']??((c['products']?['brand']??'').toString()+' '+(c['products']?['model']??'').toString())).toString();
    return Scaffold(appBar:AppBar(title:const Text('Kontrak Cicilan Digital')),
      body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Center(child:KreditKuLogo(size:70)),const SizedBox(height:12),
          const Center(child:Text('KONTRAK PEMBIAYAAN CICILAN',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17),textAlign:TextAlign.center)),
          const Divider(height:24),
          _line('Nomor pengajuan',(snapshot['order_number']??c['application_id']??'-').toString()),
          _line('Produk',product),_line('Harga tunai',money(c['cash_price'])),
          _line('Uang muka',money(c['down_payment'])),_line('Pokok pembiayaan',money(c['principal_after_dp'])),
          _line('Bunga flat per bulan','${c['monthly_flat_interest']}%'),
          _line('Tenor','${c['tenor_months']} bulan'),
          _line('Total bunga',money(c['total_interest'])),_line('Total pembayaran',money(c['total_payable'])),
          _line('Cicilan per bulan',money(c['monthly_installment'])),
          const Divider(height:24),
          const Text('Pernyataan persetujuan',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          const Text('Saya menyatakan telah membaca dan memahami rincian harga, uang muka, bunga, tenor, jumlah cicilan, dan total kewajiban pembayaran yang tercantum dalam kontrak ini. Saya menyetujui rincian tersebut secara sadar dan tanpa paksaan.'),
          if(alreadySigned)...[
            const SizedBox(height:14),const Chip(avatar:Icon(Icons.verified,color:Colors.green),label:Text('Telah disetujui pelanggan')),
            _line('Nama persetujuan',(c['signed_name']??'-').toString()),
            _line('Waktu persetujuan',c['accepted_at']==null?'-':DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(c['accepted_at'].toString()).toLocal())),
          ]else...[
            const SizedBox(height:12),
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui kontrak cicilan ini')),
            TextField(controller:signedName,enabled:!busy,decoration:InputDecoration(labelText:'Ketik nama lengkap sebagai tanda tangan',hintText:customerName,border:const OutlineInputBorder())),
            if(error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(error!,style:const TextStyle(color:Colors.red))),
            const SizedBox(height:14),
            SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:_accept,icon:const Icon(Icons.draw),label:Text(busy?'Menyimpan persetujuan...':'Setujui & Tanda Tangani Kontrak'))),
          ],
        ]))),
      ]));
  }
  Widget _line(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(flex:5,child:Text(label,style:const TextStyle(color:Colors.black54))),Expanded(flex:6,child:Text(value,style:const TextStyle(fontWeight:FontWeight.w600)))]));
}

class CustomerHistory extends StatefulWidget {
  const CustomerHistory({super.key});
  @override
  State<CustomerHistory> createState() => _CustomerHistoryState();
}
class _CustomerHistoryState extends State<CustomerHistory> {
  late Future<List<Map<String,dynamic>>> apps;
  RealtimeChannel? channel;
  RealtimeChannel? paymentChannel;
  RealtimeChannel? dokuChannel;
  final Map<String,String> previousStatuses = {};
  Future<List<Map<String,dynamic>>> applications() async {
    final uid=supabase.auth.currentUser!.id;
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_applications').select('*').eq('customer_id',uid).order('created_at',ascending:false));
    if(rows.isEmpty)return rows;
    final productIds=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final products=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',productIds));
    final productMap={for(final p in products)p['id'].toString():p};
    final appIds=rows.map((r)=>r['id'].toString()).toList();
    final subs=List<Map<String,dynamic>>.from(await supabase.from('down_payment_submissions').select('*').inFilter('application_id',appIds).order('created_at',ascending:false));
    List<Map<String,dynamic>> dokuPayments=[];
    try {
      dokuPayments=List<Map<String,dynamic>>.from(await supabase.from('doku_payment_transactions')
        .select('id,application_id,status,transaction_type,created_at')
        .eq('customer_id',uid).eq('transaction_type','down_payment')
        .inFilter('application_id',appIds).order('created_at',ascending:false));
    } catch (_) {}
    for(final r in rows){
      r['products']=productMap[r['product_id'].toString()];
      r['down_payment_submissions']=subs.where((d)=>d['application_id'].toString()==r['id'].toString()).toList();
      r['doku_payment_transactions']=dokuPayments.where((d)=>d['application_id'].toString()==r['id'].toString()).toList();
    }
    return rows;
  }
  Future<List<Map<String,dynamic>>> contracts() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_contracts').select('*, installments(*)').eq('customer_id',supabase.auth.currentUser!.id).order('approved_at',ascending:false));
    if(rows.isEmpty)return rows;
    final ids=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final ps=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',ids));
    final map={for(final p in ps)p['id'].toString():p};
    for(final r in rows){r['products']=map[r['product_id'].toString()];}
    return rows;
  }
  Future<Map<String,dynamic>> _loadCicilanData() async {
    final result=await Future.wait([
      contracts(),
      supabase.from('down_payment_submissions').select('application_id,status,created_at,payment_method').eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false),
      supabase.from('payments').select('*').eq('customer_id',supabase.auth.currentUser!.id).order('created_at',ascending:false),
    ]);
    final all=List<Map<String,dynamic>>.from(result[0] as List);
    final downPayments=List<Map<String,dynamic>>.from(result[1] as List);
    final paymentRows=List<Map<String,dynamic>>.from(result[2] as List);
    final verifiedApps=downPayments.where((p)=>p['status']=='verified').map((p)=>p['application_id'].toString()).toSet();
    return {'contracts':all,'active_contracts':all.where((c)=>verifiedApps.contains(c['application_id'].toString())).toList(),'down_payments':downPayments,'payments':paymentRows};
  }
  Future<void> showDigitalReceipt({required String title,required String receiptNo,required String amount,required String method,required String date,required String status}) async {
    final receipt='KUITANSI DIGITAL KREDITKU\n'+title+'\nNo. kuitansi: '+receiptNo+'\nNominal: '+amount+'\nMetode: '+method+'\nTanggal: '+date+'\nStatus: '+status+'\nTerima kasih telah melakukan pembayaran.';
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Row(children:[Icon(Icons.receipt_long,color:Color(0xFF145DA0)),SizedBox(width:8),Text('Kuitansi Digital')]),
      content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Center(child:KreditKuLogo(size:54)),const SizedBox(height:12),
        Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),const Divider(),
        _receiptLine('No. kuitansi',receiptNo),_receiptLine('Nominal',amount),
        _receiptLine('Metode',method),_receiptLine('Tanggal',date),_receiptLine('Status',status),
        const Divider(),const Text('Pembayaran tercatat di sistem KreditKu.',style:TextStyle(color:Colors.black54,fontSize:12)),
      ])),
      actions:[
        TextButton.icon(onPressed:()=>Clipboard.setData(ClipboardData(text:receipt)),icon:const Icon(Icons.copy),label:const Text('Salin kuitansi')),
        FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup')),
      ],
    ));
  }
  Widget _receiptLine(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:108,child:Text(label,style:const TextStyle(color:Colors.black54))),Expanded(child:SelectableText(value,style:const TextStyle(fontWeight:FontWeight.w600)))]));
  @override
  void initState() {
    super.initState();
    apps = applications();
    channel = supabase.channel('customer-applications-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'credit_applications',
        callback: (payload) {
          final id = (payload.newRecord['id'] ?? payload.oldRecord['id'] ?? '').toString();
          final next = (payload.newRecord['status'] ?? '').toString();
          final before = previousStatuses[id];
          if (mounted) {
            setState(() => apps = applications());
            if (next == 'approved' && before != 'approved') {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) showDialog<void>(context: context, builder: (ctx) => AlertDialog(
                  title: const Text('Pengajuan disetujui'),
                  content: const Text('Selamat, pengajuan cicilan Anda telah disetujui. Silakan lakukan pembayaran uang muka agar produk segera dikirim.'),
                  actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mengerti'))],
                ));
              });
            }
          }
        }).subscribe();
    paymentChannel = supabase.channel('customer-down-payment-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'down_payment_submissions',
        callback: (_) { if (mounted) setState(() => apps = applications()); }).subscribe();
    dokuChannel = supabase.channel('customer-doku-payment-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'doku_payment_transactions',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'customer_id', value: supabase.auth.currentUser!.id),
        callback: (_) { if (mounted) setState(() => apps = applications()); }).subscribe();
  }
  @override
  void dispose() {
    final c = channel;
    if (c != null) supabase.removeChannel(c);
    final p = paymentChannel;
    if (p != null) supabase.removeChannel(p);
    final d = dokuChannel;
    if (d != null) supabase.removeChannel(d);
    super.dispose();
  }
  Future<void> cancelApplication(Map<String,dynamic> row) async {
    final yes = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Batalkan pengajuan?'),
      content:const Text('Pengajuan yang sudah disetujui hanya dapat dibatalkan sebelum konfirmasi pembayaran uang muka dikirim.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Ya, batalkan'))],
    ));
    if(yes!=true)return;
    try {
      await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'customer'}).eq('id',row['id']).eq('status','approved');
      if(mounted){setState(()=>apps=applications());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan berhasil dibatalkan.')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat dibatalkan.'))); }
  }
  Future<void> payDownPayment(Map<String,dynamic> row) async {
    try {
      final contract=await supabase.from('credit_contracts').select('*, installments(*)').eq('application_id',row['id']).maybeSingle();
      if(contract==null){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Kontrak cicilan belum tersedia. Hubungi Admin KreditKu.')));
        return;
      }
      if(contract['contract_status']!='signed'&&contract['contract_status']!='legacy'){
        if(!mounted)return;
        await Navigator.push(context,MaterialPageRoute(builder:(_)=>CustomerContractApprovalPage(contract:Map<String,dynamic>.from(contract))));
        if(!mounted)return;
        final refreshed=await supabase.from('credit_contracts').select('contract_status').eq('id',contract['id']).maybeSingle();
        if(refreshed?['contract_status']!='signed'&&refreshed?['contract_status']!='legacy'){
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Silakan setujui kontrak cicilan terlebih dahulu sebelum membayar uang muka.')));
          return;
        }
      }
      await _startDokuPayment(transactionType:'down_payment',applicationId:row['id'].toString());
    } on PostgrestException catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pembayaran belum dapat dibuat: ${e.message}')));
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pembayaran belum dapat dibuat: ${e.toString().replaceFirst('Exception: ','')}')));
    }
  }

  Future<void> _startDokuPayment({required String transactionType,String? applicationId,String? installmentId,String? downPaymentSubmissionId}) async {
    try {
      final response=await supabase.functions.invoke('doku-create-payment',body:{
        'transaction_type':transactionType,
        if(applicationId!=null)'application_id':applicationId,
        if(installmentId!=null)'installment_id':installmentId,
        if(downPaymentSubmissionId!=null)'down_payment_submission_id':downPaymentSubmissionId,
      });
      final payload=response.data is Map?Map<String,dynamic>.from(response.data as Map):<String,dynamic>{};
      if(response.status>=400||payload['error']!=null) throw Exception((payload['error']??'Pembayaran DOKU Checkout belum dapat dibuat.').toString());
      final tx=Map<String,dynamic>.from(payload['transaction'] as Map);
      final checkoutUrl=(tx['payment_url']??'').toString();
      final uri=Uri.tryParse(checkoutUrl);
      if(uri==null||uri.scheme!='https'||uri.host.isEmpty) throw Exception('Tautan pembayaran DOKU tidak valid.');
      final opened=await launchUrl(uri,mode:LaunchMode.externalApplication);
      if(!opened) throw Exception('Halaman DOKU Checkout tidak dapat dibuka. Periksa koneksi internet lalu coba lagi.');
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Halaman DOKU Checkout dibuka. Setelah membayar, kembali ke KreditKu untuk melihat status pembayaran.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ',''))));
    }
  }

  Future<void> _showInstallmentPaymentMethods(Map<String,dynamic> contract,Map<String,dynamic> installment) async {
    await _startDokuPayment(transactionType:'installment',installmentId:installment['id'].toString());
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 2, child: Column(children: [
    const TabBar(tabs: [Tab(text:'Pengajuan'), Tab(text:'Cicilan')]),
    Expanded(child: TabBarView(children: [
      FutureBuilder<List<Map<String,dynamic>>>(future: apps, builder:(context,snap) {
        if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off,size:42),const Text('Data pengajuan belum dapat dimuat.'),Text(snap.error.toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:Colors.red)),TextButton.icon(onPressed:()=>setState(()=>apps=applications()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang'))])));
        final rows=snap.data??[];
        if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan.'));
        for (final r in rows) { previousStatuses[r['id'].toString()] = (r['status'] ?? '').toString(); }
        return RefreshIndicator(onRefresh:() async { setState(() => apps=applications()); await apps; }, child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r) {
          final productName=(r['products']?['brand']??'').toString()+' '+(r['products']?['model']??'').toString();
          final submissions=List<Map<String,dynamic>>.from(r['down_payment_submissions']??[]);
          final submission=submissions.isEmpty?null:submissions.first;
          final dokuPayments=List<Map<String,dynamic>>.from(r['doku_payment_transactions']??[]);
          final dokuPaid=dokuPayments.any((p)=>p['status']=='paid');
          final submissionVerified=submissions.any((p)=>p['status']=='verified');
          final downPaymentPaid=dokuPaid||submissionVerified;
          final approved=r['status']=='approved';
          return Card(child:InkWell(
            borderRadius:BorderRadius.circular(12),
            onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
              title:Text(productName),
              content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('No. Pesanan: ${r['order_number'] ?? '-'}',style:const TextStyle(fontWeight:FontWeight.bold)),
                Text('Status pengajuan: ${statusLabel(r['status'],r['cancellation_source'])}'),
                Text('Uang muka: ${money(r['proposed_down_payment'])}'),
                Text('Tenor: ${r['tenor_months']} bulan'),
                Text('Kurir: ${r['shipping_method']??'JNE (Reguler)'}'),
                Text('Status pengiriman: ${r['shipping_status']??'Di proses'}'),
                const Divider(),
                const Text('Alamat pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
                Text('${r['shipping_street']??'-'} No. ${r['shipping_house_number']??'-'}, RT/RW ${r['shipping_rt_rw']??'-'}'),
                Text('Kel. ${r['shipping_kelurahan']??'-'}, Kec. ${r['shipping_kecamatan']??'-'}'),
                Text('${r['shipping_city']??'-'} ${r['shipping_postal_code']??''}'),
              ])),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))],
            )),
            child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(productName,style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
            const SizedBox(height:4),Text('No. Pesanan: ${r['order_number'] ?? '-'}',style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w700)),
            const SizedBox(height:5),Text('Uang muka ${money(r['proposed_down_payment'])} • ${r['tenor_months']} bulan'),
            Text('Status pengajuan: ${statusLabel(r['status'],r['cancellation_source'])}',style:const TextStyle(fontWeight:FontWeight.w600)),
            Text('Kurir: ${r['shipping_method']??'JNE (Reguler)'} • Pengiriman: ${r['shipping_status']??'Di proses'}',style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600)),
            if(approved) ...[
              const SizedBox(height:8),
              const Text('Selamat pengajuan cicilan Anda telah disetujui. Silakan lakukan pembayaran uang muka agar produk segera dikirim.',style:TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600)),
              const SizedBox(height:10),
              Wrap(spacing:8,runSpacing:8,children:[
                OutlinedButton.icon(onPressed:submission==null?()=>cancelApplication(r):null,icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pengajuan')),
                FilledButton.icon(onPressed:downPaymentPaid?null:()=>payDownPayment(r),icon:const Icon(Icons.payment),label:Text(downPaymentPaid?'Pembayaran Lunas':'Bayar Sekarang')),
              ]),
              if(downPaymentPaid)const Padding(padding:EdgeInsets.only(top:6),child:Text('Pembayaran uang muka telah dikonfirmasi lunas oleh sistem. Tombol pembayaran dinonaktifkan.',style:TextStyle(fontSize:12,color:Colors.green,fontWeight:FontWeight.w600))),
              if(submission!=null&&!downPaymentPaid) ...[
                const SizedBox(height:8),
                Text(submission['status']=='rejected'?'Pembayaran uang muka perlu diperiksa kembali':'Konfirmasi pembayaran uang muka terkirim • Menunggu penyelesaian atau konfirmasi sistem. Tombol Bayar Sekarang tetap aktif.',style:const TextStyle(fontWeight:FontWeight.w600)),
                if(submission['payment_method']=='DOKU Checkout'&&submission['status']=='pending_review')
                  Align(alignment:Alignment.centerLeft,child:TextButton.icon(
                    onPressed:()=>setState(()=>apps=applications()),
                    icon:const Icon(Icons.refresh),label:const Text('Perbarui Status Pembayaran'),
                  )),
              ],
            ] else Text(statusLabel(r['status'],r['cancellation_source']))          ]))),
          );
        }).toList()));
      }),
      FutureBuilder<Map<String,dynamic>>(future: _loadCicilanData(), builder:(context,snap) {
        if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snap.hasError)return const Center(child:Text('Data cicilan dan pembayaran belum dapat dimuat. Tarik layar ke bawah untuk mencoba lagi.'));
        final data=snap.data??{};
        final contracts=List<Map<String,dynamic>>.from(data['contracts']??[]);
        final activeContracts=List<Map<String,dynamic>>.from(data['active_contracts']??[]);
        final downPayments=List<Map<String,dynamic>>.from(data['down_payments']??[]);
        final paymentRows=List<Map<String,dynamic>>.from(data['payments']??[]);
        final hasContent=contracts.isNotEmpty||downPayments.isNotEmpty||paymentRows.isNotEmpty;
        if(!hasContent)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada kontrak atau riwayat pembayaran. Informasi akan tampil setelah pengajuan disetujui.',textAlign:TextAlign.center)));
        return RefreshIndicator(onRefresh:() async {setState(()=>apps=applications());},child:ListView(padding:const EdgeInsets.all(12),children:[
          if(contracts.isNotEmpty)...[
            const Padding(padding:EdgeInsets.all(4),child:Text('Kontrak cicilan digital',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...contracts.map((contract){
              final signed=contract['contract_status']=='signed'||contract['contract_status']=='legacy';
              return Card(child:ListTile(
                leading:Icon(signed?Icons.verified_user:Icons.draw,color:signed?Colors.green:const Color(0xFF145DA0)),
                title:Text((contract['products']?['brand']??'').toString()+' '+(contract['products']?['model']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
                subtitle:Text(signed?'Kontrak telah disetujui pelanggan':'Menunggu persetujuan kontrak • '+money(contract['monthly_installment'])+' per bulan'),
                trailing:const Icon(Icons.chevron_right),
                onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CustomerContractApprovalPage(contract:contract))).then((_) {if(mounted)setState(()=>apps=applications());}),
              ));
            }),
          ],
          if(activeContracts.isNotEmpty)...[
            const Padding(padding:EdgeInsets.fromLTRB(4,14,4,8),child:Text('Jadwal cicilan aktif',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...activeContracts.map((c) {
              final installments=List<Map<String,dynamic>>.from(c['installments']??[])..sort((x,y)=>(x['installment_number'] as int).compareTo(y['installment_number'] as int));
              return Card(child:ExpansionTile(title:Text((c['products']?['brand']??'').toString()+' '+(c['products']?['model']??'').toString()),subtitle:Text(money(c['monthly_installment'])+' per bulan'),children:[
                ListTile(title:Text('Total: '+money(c['total_payable'])),subtitle:Text('Uang muka: '+money(c['down_payment'])+' • Tenor '+c['tenor_months'].toString()+' bulan')),
                ...installments.map((i)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[ListTile(dense:true,title:Text('Cicilan '+i['installment_number'].toString()+' • Jatuh tempo '+i['due_date'].toString()),subtitle:Text('Tagihan '+money(i['amount_due'])+' • Dibayar '+money(i['amount_paid']))),if(((i['amount_due'] as num?)??0)>((i['amount_paid'] as num?)??0))Padding(padding:const EdgeInsets.fromLTRB(16,0,16,10),child:Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:()=>_showInstallmentPaymentMethods(c,i),icon:const Icon(Icons.payment),label:const Text('Lihat Metode Bayar'))))])),
              ]));
            }),
          ],
          if(downPayments.isNotEmpty||paymentRows.isNotEmpty)...[
            const Padding(padding:EdgeInsets.fromLTRB(4,16,4,8),child:Text('Riwayat pembayaran & kuitansi',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
            ...downPayments.map((p){
              Map<String,dynamic>? contract;
              for(final item in contracts){if(item['application_id'].toString()==p['application_id'].toString()){contract=item;break;}}
              final verified=p['status']=='verified';
              final created=DateTime.parse(p['created_at'].toString()).toLocal();
              final receiptNo='DP-'+p['application_id'].toString().substring(0,8).toUpperCase();
              return Card(child:ListTile(
                leading:Icon(Icons.receipt_long,color:verified?Colors.green:Colors.orange),
                title:const Text('Pembayaran uang muka'),
                subtitle:Text((p['payment_method']??'-').toString()+' • '+DateFormat('dd/MM/yyyy HH:mm').format(created)+' • '+(verified?'Terverifikasi':'Menunggu verifikasi')),
                trailing:verified?IconButton(tooltip:'Lihat kuitansi',icon:const Icon(Icons.visibility_outlined),onPressed:()=>showDigitalReceipt(title:'Pembayaran uang muka',receiptNo:receiptNo,amount:money(contract?['down_payment']),method:(p['payment_method']??'-').toString(),date:DateFormat('dd/MM/yyyy HH:mm').format(created),status:'Terverifikasi')):const Icon(Icons.hourglass_top),
              ));
            }),
            ...paymentRows.map((p){
              final verified=p['status']=='verified';
              final date=DateTime.parse(p['created_at'].toString()).toLocal();
              return Card(child:ListTile(
                leading:Icon(Icons.receipt_long,color:verified?Colors.green:Colors.orange),
                title:Text('Pembayaran cicilan • '+money(p['amount'])),
                subtitle:Text((p['method']??'-').toString()+' • '+DateFormat('dd/MM/yyyy HH:mm').format(date)+' • '+(verified?'Terverifikasi':p['status']=='rejected'?'Ditolak':'Menunggu verifikasi')),
                trailing:verified?IconButton(tooltip:'Lihat kuitansi',icon:const Icon(Icons.visibility_outlined),onPressed:()=>showDigitalReceipt(title:'Pembayaran cicilan',receiptNo:'KK-'+p['id'].toString().substring(0,8).toUpperCase(),amount:money(p['amount']),method:(p['method']??'-').toString(),date:DateFormat('dd/MM/yyyy HH:mm').format(date),status:'Terverifikasi')):const Icon(Icons.hourglass_top),
              ));
            }),
          ],
        ]));
      }),
    ])),
  ]));
}

String statusLabel(dynamic status,[dynamic statusSource]) {
  switch (status?.toString()) {
    case 'submitted': return 'Menunggu review';
    case 'reviewing': return 'Sedang direview';
    case 'approved': return 'Disetujui';
    case 'rejected': return 'Ditolak';
    case 'cancelled': return statusSource=='customer' ? 'Dibatalkan oleh pelanggan' : statusSource=='system' ? 'Dibatalkan oleh system' : 'Dibatalkan';
    default: return (status ?? '-').toString();
  }
}

class CustomerProfile extends StatefulWidget {
  const CustomerProfile({super.key});
  @override State<CustomerProfile> createState()=>_CustomerProfileState();
}
class _CustomerProfileState extends State<CustomerProfile> {
  final shippingAddress=TextEditingController();
  Future<Map<String,dynamic>?> load() async => await supabase.from('profiles').select('full_name,phone,role,created_at,terms_accepted,terms_accepted_at,referral_code,referred_by_code,shipping_address').eq('id',supabase.auth.currentUser!.id).maybeSingle();
  Future<void> saveShippingAddress() async {try{await supabase.from('profiles').update({'shipping_address':shippingAddress.text.trim()}).eq('id',supabase.auth.currentUser!.id);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alamat pengiriman berhasil disimpan.')));}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alamat belum dapat disimpan. Coba lagi.')));}}
  @override void dispose(){shippingAddress.dispose();super.dispose();}
  Future<void> acceptTerms() async {try{await supabase.from('profiles').update({'terms_accepted':true,'terms_accepted_at':DateTime.now().toIso8601String()}).eq('id',supabase.auth.currentUser!.id);if(mounted)setState((){});}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan belum tersimpan. Coba lagi.')));}}
  @override Widget build(BuildContext context) => FutureBuilder<Map<String,dynamic>?>(future:load(),builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError || snap.data==null)return const Center(child:Text('Profil belum dapat dimuat.'));
    final p=snap.data!; final user=supabase.auth.currentUser;
    if(shippingAddress.text.isEmpty)shippingAddress.text=(p['shipping_address']??'').toString();
    return ListView(padding:const EdgeInsets.all(20),children:[
      const CircleAvatar(radius:38,child:Icon(Icons.person,size:42)),const SizedBox(height:14),
      Text((p['full_name']??'Customer').toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
      const SizedBox(height:18),Card(child:Column(children:[ListTile(leading:const Icon(Icons.person),title:const Text('Nama lengkap'),subtitle:Text((p['full_name']??'-').toString())),ListTile(leading:const Icon(Icons.phone),title:const Text('Nomor HP'),subtitle:Text((p['phone']??'-').toString())),ListTile(leading:const Icon(Icons.email),title:const Text('Email'),subtitle:Text(user?.email??'-')),ListTile(leading:const Icon(Icons.verified_user),title:const Text('Jenis akun'),subtitle:Text((p['role']??'customer').toString()=='admin'?'Admin':'Customer'))])),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.card_giftcard,color:Color(0xFF145DA0)),title:const Text('Kode referral Anda'),subtitle:SelectableText((p['referral_code']??'-').toString()),)),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Alamat Pengiriman',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
        const SizedBox(height:6),const Text('Isi alamat sesuai alamat pada KTP Anda.'),const SizedBox(height:10),
        TextField(controller:shippingAddress,maxLines:3,decoration:const InputDecoration(labelText:'Alamat pengiriman sesuai KTP',hintText:'Jalan, RT/RW, Kelurahan, Kecamatan, Kota, Kode Pos',border:OutlineInputBorder())),
        const SizedBox(height:10),Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:saveShippingAddress,icon:const Icon(Icons.save),label:const Text('Simpan alamat'))),
      ]))),
        const Text('Syarat dan ketentuan pembayaran',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
        const SizedBox(height:8),
        const Text('Harap selalu bayar cicilan anda tepat waktu jatuh tempo.'),
        const SizedBox(height:6),
        const Text('Keterlambatan pembayaran akan di kenakan denda 0.3 % dari nominal cicilan.'),
        const SizedBox(height:6),
        const Text('Segala bentuk peralihan aset yang masih dalam masa kredit adalah tindakan yang di larang dan melawan hukum yang berlaku di indonesia.'),
        const SizedBox(height:12),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:p['terms_accepted']==true,onChanged:p['terms_accepted']==true?null:(v)=>acceptTerms(),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui syarat dan ketentuan yang berlaku')),
        if(p['terms_accepted']==true) const Text('Persetujuan telah tersimpan dan terkunci; tidak dapat dibatalkan.',style:TextStyle(color:Colors.green,fontSize:12)),
      ]))),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.support_agent,color:Color(0xFF145DA0)),title:const Text('Live Chat Admin KreditKu'),subtitle:const Text('Chat langsung dengan Admin melalui aplikasi.'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const LiveChatPage(isAdmin:false))))),
      const SizedBox(height:22),
      const Padding(padding:EdgeInsets.symmetric(vertical:18),child:Column(children:[
        Text('PT KREDITKU INDO DIGITAL',textAlign:TextAlign.center,style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,letterSpacing:0.5,color:Color(0xFF145DA0))),
      ])),
    ]);
  });
}


Future<XFile?> pickApplicationPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(context: context, builder: (ctx) => SafeArea(child: Wrap(children: [
    ListTile(leading: const Icon(Icons.camera_alt), title: const Text('Ambil foto dengan kamera'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
    ListTile(leading: const Icon(Icons.photo_library), title: const Text('Upload dari galeri'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
  ])));
  if (source == null) return null;
  try { return await ImagePicker().pickImage(source: source, imageQuality: 85); }
  catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto tidak dapat dibuka. Periksa izin kamera atau galeri pada HP Anda.'))); return null; }
}

class ApplyPage extends StatefulWidget {
  final Map<String,dynamic> product;
  const ApplyPage({super.key,required this.product});
  @override State<ApplyPage> createState()=>_ApplyPageState();
}
class _ApplyPageState extends State<ApplyPage>{
  late final TextEditingController dp;
  final note=TextEditingController();
  final shipStreet=TextEditingController(),shipHouse=TextEditingController(),shipRtRw=TextEditingController(),shipKelurahan=TextEditingController(),shipKecamatan=TextEditingController(),shipCity=TextEditingController(),shipPostal=TextEditingController();
  int tenor=12;String? shippingMethod,selectedPaymentMethod;List<Map<String,dynamic>> paymentMethods=[];bool loadingPaymentMethods=true;bool busy=false,agreedTerms=false,shippingInsurance=false;String? error;
  static const shippingMethods=['JNE (Reguler)','JNT (Reguler)','Lion parcel'];
  List<int> get tenors=>List<int>.from(widget.product['available_tenors']??[3,6,9,12,18,24]);
  double get cash=>(widget.product['cash_price'] as num).toDouble();
  double get dpPercent=>double.tryParse(dp.text)??20;
  double get down=>cash*dpPercent/100;
  double get principal=>(cash-down).clamp(0,double.infinity);
  double get interest=>principal*((widget.product['monthly_flat_interest'] as num).toDouble()/100)*tenor;
  double get monthly=>(principal+interest)/tenor;
  @override void initState(){super.initState();final initial=cash<=0?20:((widget.product['down_payment'] as num).toDouble()/cash*100).clamp(1,100);dp=TextEditingController(text:initial.toStringAsFixed(0));tenor=tenors.contains(12)?12:tenors.first;dp.addListener(() { if (mounted) setState(() {}); });_loadPaymentMethods();}
  Future<void> _loadPaymentMethods()async{try{final rows=List<Map<String,dynamic>>.from(await supabase.from('payment_methods').select('id,name,account_name,account_number').eq('is_active',true).order('created_at'));if(mounted)setState(()=>paymentMethods=rows);}catch(_){}if(mounted)setState(()=>loadingPaymentMethods=false);}
  Future<void> send()async{
    if(!agreedTerms){setState(()=>error='Setujui syarat dan ketentuan terlebih dahulu.');return;}
    if(shippingMethod==null){setState(()=>error='Pilih ekspedisi pengiriman terlebih dahulu.');return;}
    if(loadingPaymentMethods||paymentMethods.isEmpty||selectedPaymentMethod==null){setState(()=>error='Pilih metode pembayaran yang tersedia. Jika belum ada, minta Admin menambahkan metode pembayaran terlebih dahulu.');return;}
    if(!shippingInsurance){setState(()=>error='Asuransi pengiriman wajib dicentang.');return;}
    if(dpPercent<1||dpPercent>100){setState(()=>error='Uang muka harus antara 1 sampai 100 persen.');return;}
    if([shipStreet,shipHouse,shipRtRw,shipKelurahan,shipKecamatan,shipCity,shipPostal].any((x)=>x.text.trim().isEmpty)){setState(()=>error='Lengkapi seluruh alamat pengiriman.');return;}
    setState(() { busy=true; error=null; });
    try{
      final uid=supabase.auth.currentUser!.id;
      final app=await supabase.from('credit_applications').insert({
        'customer_id':uid,'product_id':widget.product['id'],'tenor_months':tenor,'proposed_down_payment':down,
        'customer_note':note.text.trim(),'shipping_street':shipStreet.text.trim(),'shipping_house_number':shipHouse.text.trim(),
        'shipping_rt_rw':shipRtRw.text.trim(),'shipping_kelurahan':shipKelurahan.text.trim(),'shipping_kecamatan':shipKecamatan.text.trim(),
        'shipping_city':shipCity.text.trim(),'shipping_postal_code':shipPostal.text.trim(),'shipping_method':shippingMethod,
        'shipping_insurance':shippingInsurance,'payment_method_id':selectedPaymentMethod,'shipping_status':'Di proses','terms_accepted':true,'status':'submitted'
      }).select('order_number').single();
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pengajuan pembelian berhasil dikirim. Nomor pesanan: ${app['order_number']}')));
      Navigator.pop(context);
    }on PostgrestException catch(e){if(mounted)setState(()=>error='Pengajuan gagal: ${e.message}');}
    catch(_){if(mounted)setState(()=>error='Pengajuan belum berhasil dikirim. Periksa koneksi internet.');}
    if(mounted)setState(()=>busy=false);
  }
  Widget _field(TextEditingController c,String label,{TextInputType type=TextInputType.text})=>Padding(padding:const EdgeInsets.only(bottom:9),child:TextField(controller:c,keyboardType:type,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Detail Pembelian')),body:ListView(padding:const EdgeInsets.all(18),children:[
    Text('${widget.product['brand']} ${widget.product['model']}',style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
    Text('Harga HP: '+money(widget.product['cash_price'])),
    const SizedBox(height:12),
    TextField(controller:dp,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Uang muka (%)',helperText:'Masukkan persentase uang muka dari harga HP',border:OutlineInputBorder())),
    const SizedBox(height:8),Text('Nominal uang muka: '+money(down)),Text('Sisa pokok: '+money(principal)),
    const SizedBox(height:16),const Text('Alamat lengkap pengiriman',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    _field(shipStreet,'Nama jalan'),_field(shipHouse,'Nomor rumah'),_field(shipRtRw,'RT/RW'),_field(shipKelurahan,'Kelurahan'),_field(shipKecamatan,'Kecamatan'),_field(shipCity,'Kota/Kabupaten'),_field(shipPostal,'Kode Pos',type:TextInputType.number),
    DropdownButtonFormField<String>(value:shippingMethod,decoration:const InputDecoration(labelText:'Metode pengiriman',border:OutlineInputBorder()),items:shippingMethods.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:busy?null:(v)=>setState(()=>shippingMethod=v)),
    if(shippingMethod!=null)const Padding(padding:EdgeInsets.only(top:6),child:Text('Pengiriman ini Gratis Ongkir',style:TextStyle(color:Colors.green,fontWeight:FontWeight.bold))),
    const SizedBox(height:12),
    if(loadingPaymentMethods)const Center(child:CircularProgressIndicator()) else if(paymentMethods.isEmpty)const Text('Metode pembayaran belum tersedia. Silakan hubungi Admin.',style:TextStyle(color:Colors.red)) else DropdownButtonFormField<String>(value:selectedPaymentMethod,decoration:const InputDecoration(labelText:'Metode pembayaran',border:OutlineInputBorder()),items:paymentMethods.map((m)=>DropdownMenuItem(value:m['id'].toString(),child:Text((m['name']??'Metode pembayaran').toString()))).toList(),onChanged:busy?null:(v)=>setState(()=>selectedPaymentMethod=v)),
    CheckboxListTile(contentPadding:EdgeInsets.zero,value:shippingInsurance,onChanged:busy?null:(v)=>setState(()=>shippingInsurance=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Asuransi pengiriman (Wajib)')),
    const SizedBox(height:10),
    DropdownButtonFormField<int>(value:tenor,decoration:const InputDecoration(labelText:'Tenor cicilan',border:OutlineInputBorder()),items:tenors.map((v)=>DropdownMenuItem(value:v,child:Text('$v bulan'))).toList(),onChanged:busy?null:(v)=>setState(()=>tenor=v??tenor)),
    const SizedBox(height:12),Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Simulasi cicilan',style:TextStyle(fontWeight:FontWeight.bold)),Text('Total bunga flat: '+money(interest)),Text('Total pembayaran: '+money(principal+interest)),const Divider(),Text(money(monthly)+' / bulan',style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
    ]))),
    TextField(controller:note,maxLines:3,decoration:const InputDecoration(labelText:'Catatan (opsional)',border:OutlineInputBorder())),
    CheckboxListTile(contentPadding:EdgeInsets.zero,value:agreedTerms,onChanged:busy?null:(v)=>setState(()=>agreedTerms=v??false),controlAffinity:ListTileControlAffinity.leading,title:const Text('Saya menyetujui syarat dan ketentuan yang berlaku')),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    FilledButton(onPressed:busy?null:send,child:Text(busy?'Mengirim...':'Kirim pengajuan pembelian')),
  ]));
  @override void dispose(){dp.dispose();note.dispose();for(final x in [shipStreet,shipHouse,shipRtRw,shipKelurahan,shipKecamatan,shipCity,shipPostal]){x.dispose();}super.dispose();}
}

class CustomerPaymentMethods extends StatefulWidget {
  const CustomerPaymentMethods({super.key});
  @override State<CustomerPaymentMethods> createState()=>_CustomerPaymentMethodsState();
}
class _CustomerPaymentMethodsState extends State<CustomerPaymentMethods> {
  final PageController controller=PageController();
  Timer? timer;
  int page=0;
  static const slides=[
    {'title':'Berbagai pilihan pembayaran','detail':'Kenali metode pembayaran digital dan perbankan yang umum digunakan di Indonesia.','url':''},
    {'title':'Transfer bank dan Virtual Account','detail':'Pembayaran melalui bank-bank besar di Indonesia.','url':'https://cdnpro.eraspace.com/media/wysiwyg/footer/payment-footer-maret-2025.png'},
    {'title':'QRIS dan dompet digital','detail':'Pilihan pembayaran praktis melalui QRIS dan dompet digital.','url':'https://sibagi.com/_next/static/media/dashboard-metode-pembayaran.edb0848d.png'},
    {'title':'Kartu dan kanal pembayaran lainnya','detail':'Kenali pilihan kartu, e-wallet, dan kanal pembayaran ritel.','url':''},
  ];
  @override void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:5),(_){
      if(!mounted||!controller.hasClients)return;
      page=(page+1)%slides.length;
      controller.animateToPage(page,duration:const Duration(milliseconds:450),curve:Curves.easeInOut);
    });
  }
  @override void dispose(){timer?.cancel();controller.dispose();super.dispose();}
  Widget _paymentIllustration(int index){
    final icon=index==0?Icons.account_balance:Icons.credit_card;
    final heading=index==0?'Transfer Bank & Virtual Account':'Kartu & Pembayaran Digital';
    final labels=index==0?['BCA','BRI','BNI','Mandiri','Virtual Account']:['Kartu Debit','Kartu Kredit','E-Wallet','QRIS'];
    return Container(width:double.infinity,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFEAF3FF),Color(0xFFF7FAFF)],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xFFD5E5F7))),padding:const EdgeInsets.all(18),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Container(width:92,height:92,decoration:const BoxDecoration(color:Color(0xFF145DA0),shape:BoxShape.circle),child:Icon(icon,color:Colors.white,size:52)),
      const SizedBox(height:12),Text(heading,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17,color:Color(0xFF145DA0))),const SizedBox(height:12),
      Wrap(alignment:WrapAlignment.center,spacing:7,runSpacing:7,children:labels.map((v)=>Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:7),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(9),border:Border.all(color:const Color(0xFFBFD5EE))),child:Text(v,style:const TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF24496F))))).toList()),
    ]));
  }
  @override Widget build(BuildContext context)=>Column(children:[
    const Padding(padding:EdgeInsets.fromLTRB(16,18,16,10),child:Column(children:[
      Text('Metode pembayaran di Indonesia',textAlign:TextAlign.center,style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
      SizedBox(height:5),
      Text('Geser atau tunggu slide berganti untuk melihat berbagai pilihan pembayaran.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54)),
    ])),
    Expanded(child:PageView.builder(controller:controller,itemCount:slides.length,onPageChanged:(v)=>setState(()=>page=v),itemBuilder:(context,index){
      final item=slides[index];
      return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,16),child:Card(clipBehavior:Clip.antiAlias,elevation:2,child:Column(children:[
        Container(width:double.infinity,padding:const EdgeInsets.all(15),color:const Color(0xFF145DA0),child:Text(item['title']!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.bold))),
        Expanded(child:Padding(padding:const EdgeInsets.all(12),child:Center(child:item['url']!.isEmpty?_paymentIllustration(index):Image.network(item['url']!,fit:BoxFit.contain,width:double.infinity,loadingBuilder:(c,w,p)=>p==null?w:const Center(child:CircularProgressIndicator()),errorBuilder:(c,e,st)=>_paymentIllustration(index))))),
        Padding(padding:const EdgeInsets.fromLTRB(16,4,16,16),child:Text(item['detail']!,textAlign:TextAlign.center,style:const TextStyle(fontSize:13,color:Colors.black87))),
      ])));
    })),
    Padding(padding:const EdgeInsets.only(bottom:14),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:List.generate(slides.length,(i)=>AnimatedContainer(duration:const Duration(milliseconds:200),margin:const EdgeInsets.symmetric(horizontal:3),width:page==i?20:7,height:7,decoration:BoxDecoration(color:page==i?const Color(0xFF145DA0):Colors.blueGrey.shade200,borderRadius:BorderRadius.circular(8)))))),
  ]);
}


class AdminAccountsPage extends StatefulWidget {
  const AdminAccountsPage({super.key});
  @override State<AdminAccountsPage> createState()=>_AdminAccountsPageState();
}
class _AdminAccountsPageState extends State<AdminAccountsPage> {
  late Future<List<Map<String,dynamic>>> rows;
  Future<List<Map<String,dynamic>>> load() async {
    final users=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone,created_at').eq('role','customer').order('created_at',ascending:false));
    final suspended=List<Map<String,dynamic>>.from(await supabase.from('account_suspensions').select('user_id,reason,created_at'));
    final map={for(final r in suspended)r['user_id'].toString():r};
    for(final u in users){u['suspension']=map[u['id'].toString()];}
    return users;
  }
  @override void initState(){super.initState();rows=load();}
  Future<void> changeStatus(Map<String,dynamic> user) async {
    final current=user['suspension'];
    if(current!=null){
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Aktifkan kembali akun?'),
        content:Text('Akun ${(user['full_name']??'Customer').toString()} akan dapat masuk kembali ke KreditKu.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Aktifkan'))],
      ));
      if(yes!=true)return;
      try{await supabase.from('account_suspensions').delete().eq('user_id',user['id']);if(mounted){setState(()=>rows=load());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun berhasil diaktifkan kembali.')));}}
      catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun belum dapat diaktifkan kembali.')));}
      return;
    }
    final reason=TextEditingController();
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Nonaktifkan akun pelanggan?'),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Akun ${(user['full_name']??'Customer').toString()} tidak dapat login setelah dinonaktifkan. Riwayat transaksi tetap disimpan.'),
        const SizedBox(height:10),TextField(controller:reason,maxLines:3,decoration:const InputDecoration(labelText:'Alasan / bukti pelanggaran',border:OutlineInputBorder())),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Nonaktifkan'))],
    ));
    if(yes!=true){reason.dispose();return;}
    if(reason.text.trim().isEmpty){reason.dispose();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Isi alasan penonaktifan terlebih dahulu.')));return;}
    try{
      await supabase.from('account_suspensions').insert({'user_id':user['id'],'reason':reason.text.trim(),'created_by':supabase.auth.currentUser!.id});
      if(mounted){setState(()=>rows=load());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun dinonaktifkan. Riwayat pelanggan tetap tersimpan.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Akun tidak dapat dinonaktifkan. Periksa izin Admin.')));}
    reason.dispose();
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:rows,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
    if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>rows=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang akun')));
    final users=snap.data??[];
    if(users.isEmpty)return const Center(child:Text('Belum ada akun pelanggan.'));
    return RefreshIndicator(onRefresh:()async{setState(()=>rows=load());await rows;},child:ListView(padding:const EdgeInsets.all(12),children:[
      const Padding(padding:EdgeInsets.all(8),child:Text('Kelola akun pelanggan. Akun yang dinonaktifkan tidak dapat login, tetapi riwayat transaksi tetap disimpan.',style:TextStyle(color:Colors.black54))),
      ...users.map((u){final disabled=u['suspension']!=null;return Card(child:ListTile(
        leading:CircleAvatar(child:Icon(disabled?Icons.block:Icons.person)),
        title:Text((u['full_name']??'Pelanggan').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        subtitle:Text('${u['phone']??'-'}\n${disabled?'NONAKTIF • ${u['suspension']['reason']}':'Aktif'}'),
        isThreeLine:true,
        trailing:PopupMenuButton<String>(onSelected:(_)=>changeStatus(u),itemBuilder:(_)=>[PopupMenuItem(value:'status',child:Text(disabled?'Aktifkan akun':'Nonaktifkan akun'))]),
      ));}),
    ]));
  });
}

class AdminLiveChatPage extends StatefulWidget {
  const AdminLiveChatPage({super.key});
  @override State<AdminLiveChatPage> createState()=>_AdminLiveChatPageState();
}
class _AdminLiveChatPageState extends State<AdminLiveChatPage> {
  late Future<List<Map<String,dynamic>>> conversations;
  RealtimeChannel? channel;
  Future<List<Map<String,dynamic>>> load() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('chat_conversations').select('*').order('last_message_at',ascending:false));
    if(rows.isEmpty)return rows;
    final ids=rows.map((r)=>r['customer_id'].toString()).toSet().toList();
    final profiles=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',ids));
    final byId={for(final p in profiles)p['id'].toString():p};
    for(final r in rows){r['customer']=byId[r['customer_id'].toString()];}
    return rows;
  }
  @override void initState(){
    super.initState();
    conversations=load();
    channel=supabase.channel('admin-live-chat-inbox')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'chat_conversations',callback:(_){if(mounted)setState(()=>conversations=load());})
      .subscribe();
  }
  @override void dispose(){final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:conversations,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:TextButton.icon(onPressed:()=>setState(()=>conversations=load()),icon:const Icon(Icons.refresh),label:const Text('Muat ulang chat')));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Belum ada pesan dari pelanggan. Chat pelanggan akan muncul di sini.',textAlign:TextAlign.center)));
      return RefreshIndicator(onRefresh:()async{setState(()=>conversations=load());await conversations;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final p=r['customer']??{};
        final name=(p['full_name']??'Pelanggan').toString();
        return Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.person)),
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text((r['last_message']??'Mulai percakapan').toString(),maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChatPage(isAdmin:true,conversationId:r['id'].toString(),customerName:name))).then((_){if(mounted)setState(()=>conversations=load());}),
        ));
      }).toList()));
    });
}

class LiveChatPage extends StatefulWidget {
  final bool isAdmin;
  final String? conversationId;
  final String? customerName;
  const LiveChatPage({super.key,required this.isAdmin,this.conversationId,this.customerName});
  @override State<LiveChatPage> createState()=>_LiveChatPageState();
}
class _LiveChatPageState extends State<LiveChatPage> {
  final TextEditingController input=TextEditingController();
  final ScrollController scroll=ScrollController();
  final String uid=supabase.auth.currentUser!.id;
  String? threadId;
  bool loading=true,sending=false;
  String? failure;
  List<Map<String,dynamic>> messages=[];
  RealtimeChannel? channel;

  @override void initState(){super.initState();_prepare();}
  Future<void> _prepare() async {
    try {
      String id;
      if(widget.isAdmin){
        id=widget.conversationId!;
      }else{
        final existing=await supabase.from('chat_conversations').select('id').eq('customer_id',uid).maybeSingle();
        if(existing!=null){
          id=existing['id'].toString();
        }else{
          try{
            final created=await supabase.from('chat_conversations').insert({'customer_id':uid}).select('id').single();
            id=created['id'].toString();
          }catch(_){
            final retry=await supabase.from('chat_conversations').select('id').eq('customer_id',uid).single();
            id=retry['id'].toString();
          }
        }
      }
      threadId=id;
      await _loadMessages();
      channel=supabase.channel('live-chat-$id')
        .onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',table:'chat_messages',
          filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'conversation_id',value:id),
          callback:(_){_loadMessages();})
        .subscribe();
      if(mounted)setState(()=>loading=false);
    }catch(e){
      if(mounted)setState(() { loading=false; failure='Chat belum dapat dibuka. Periksa koneksi dan izin database.'; });
    }
  }
  Future<void> _loadMessages() async {
    final id=threadId??widget.conversationId;
    if(id==null)return;
    try{
      final rows=List<Map<String,dynamic>>.from(await supabase.from('chat_messages').select('*').eq('conversation_id',id).order('created_at'));
      if(mounted){setState(()=>messages=rows);WidgetsBinding.instance.addPostFrameCallback((_){if(scroll.hasClients)scroll.animateTo(scroll.position.maxScrollExtent,duration:const Duration(milliseconds:180),curve:Curves.easeOut);});}
    }catch(_){}
  }
  Future<void> _send() async {
    final value=input.text.trim();
    final id=threadId;
    if(value.isEmpty||id==null||sending)return;
    setState(()=>sending=true);
    try{
      final profile=await supabase.from('profiles').select('role').eq('id',uid).single();
      final role=(profile['role']??'customer').toString();
      await supabase.from('chat_messages').insert({'conversation_id':id,'sender_id':uid,'sender_role':role,'message':value});
      input.clear();
      await _loadMessages();
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesan belum terkirim. Silakan coba lagi.')));
    }
    if(mounted)setState(()=>sending=false);
  }
  @override void dispose(){input.dispose();scroll.dispose();final c=channel;if(c!=null)supabase.removeChannel(c);super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.isAdmin?'Chat • '+(widget.customerName??'Pelanggan'):'Live Chat Admin KreditKu')),
    body:loading?const Center(child:CircularProgressIndicator()):failure!=null?Center(child:Text(failure!)):Column(children:[
      Container(width:double.infinity,padding:const EdgeInsets.all(10),color:const Color(0xFFEAF3FC),child:Text(widget.isAdmin?'Percakapan langsung dengan pelanggan.':'Anda sedang terhubung langsung dengan Admin KreditKu.',textAlign:TextAlign.center,style:const TextStyle(color:Color(0xFF145DA0)))),
      Expanded(child:messages.isEmpty?const Center(child:Text('Belum ada pesan. Mulai percakapan di bawah.')):ListView.builder(controller:scroll,padding:const EdgeInsets.all(12),itemCount:messages.length,itemBuilder:(context,index){
        final row=messages[index];
        final mine=row['sender_id'].toString()==uid;
        return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:Container(
          constraints:BoxConstraints(maxWidth:MediaQuery.of(context).size.width*.78),
          margin:const EdgeInsets.symmetric(vertical:4),
          padding:const EdgeInsets.symmetric(horizontal:13,vertical:10),
          decoration:BoxDecoration(color:mine?const Color(0xFFDCEEFF):Colors.white,borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.black12)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(mine?(widget.isAdmin?'Admin':'Anda'):(widget.isAdmin?'Pelanggan':'Admin KreditKu'),style:const TextStyle(fontSize:11,fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
            const SizedBox(height:3),Text((row['message']??'').toString()),
            const SizedBox(height:3),Text(DateFormat('dd/MM HH:mm').format(DateTime.parse(row['created_at'].toString()).toLocal()),style:const TextStyle(fontSize:10,color:Colors.black54)),
          ]),
        ));
      })),
      SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(10,6,10,10),child:Row(children:[
        Expanded(child:TextField(controller:input,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Tulis pesan...',border:OutlineInputBorder(),contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:10)),onSubmitted:(_)=>_send())),
        const SizedBox(width:8),
        IconButton.filled(onPressed:sending?null:_send,icon:sending?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send)),
      ]))),
    ]),
  );
}

class AdminPage extends StatefulWidget {
  final String? warning;
  const AdminPage({super.key, this.warning});
  @override
  State<AdminPage> createState() => _AdminPageState();
}
class _AdminPageState extends State<AdminPage> with WidgetsBindingObserver {
  late Future<List<Map<String,dynamic>>> applications;
  late Future<List<Map<String,dynamic>>> products;
  late Future<List<Map<String,dynamic>>> paymentMethods;
  late Future<List<Map<String,dynamic>>> downPayments;
  late Future<List<Map<String,dynamic>>> verifications;
  late Future<List<Map<String,dynamic>>> marketingCodes;
  late Future<Map<String,num>> revenue;
  RealtimeChannel? paymentChannel;
  int tab = 8;
  bool showArchivedApplications=false;
  String selectedAdminBrand='SEMUA';
  bool productsGridView=false;
  RealtimeChannel? applicationChannel;
  RealtimeChannel? downPaymentChannel;
  RealtimeChannel? productChannel;
  Timer? dashboardClock;
  DateTime dashboardNow=DateTime.now();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    dashboardClock=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState(()=>dashboardNow=DateTime.now());});
    applications = loadApplications(); products = loadProducts(); paymentMethods = loadPaymentMethods(); downPayments=loadDownPayments(); verifications=loadVerifications(); marketingCodes=loadMarketingCodes(); revenue=loadRevenue();
    productChannel = supabase.channel('admin-products-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'products',callback:(_){if(mounted)setState((){products=loadProducts();applications=loadApplications();});})
      .subscribe();
    applicationChannel = supabase.channel('admin-applications-live')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'credit_applications',
        callback: (_) { if (mounted) setState(() => applications = loadApplications()); })
      .subscribe();
    downPaymentChannel = supabase.channel('admin-down-payment-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'down_payment_submissions',callback:(_){if(mounted)setState((){downPayments=loadDownPayments();revenue=loadRevenue();});})
      .subscribe();
    paymentChannel = supabase.channel('admin-installment-payments-live')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'payments',callback:(_){if(mounted)setState(()=>revenue=loadRevenue());})
      .subscribe();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&mounted){setState((){products=loadProducts();applications=loadApplications();});}
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final pc=productChannel;
    if(pc!=null)supabase.removeChannel(pc);
    final c = applicationChannel;
    if (c != null) supabase.removeChannel(c);
    final d = downPaymentChannel;
    if (d != null) supabase.removeChannel(d);
    final p = paymentChannel;
    if (p != null) supabase.removeChannel(p);
    dashboardClock?.cancel();
    super.dispose();
  }
  Future<List<Map<String,dynamic>>> loadApplications() async {
    final rows=List<Map<String,dynamic>>.from(await supabase.from('credit_applications').select('*').eq('is_archived',showArchivedApplications).order('created_at',ascending:false));
    if(rows.isEmpty)return rows;
    final productIds=rows.map((r)=>r['product_id'].toString()).toSet().toList();
    final ps=List<Map<String,dynamic>>.from(await supabase.from('products').select('id,brand,model').inFilter('id',productIds));
    final pmap={for(final p in ps)p['id'].toString():p};
    final userIds=rows.map((r)=>r['customer_id'].toString()).toSet().toList();
    final users=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',userIds));
    final umap={for(final u in users)u['id'].toString():u};
    for(final r in rows){r['products']=pmap[r['product_id'].toString()];r['customer']=umap[r['customer_id'].toString()];}
    return rows;
  }
  Future<List<Map<String,dynamic>>> loadProducts() async => List<Map<String,dynamic>>.from(await supabase.from('products').select().order('created_at', ascending: false));
  Future<List<Map<String,dynamic>>> loadPaymentMethods() async => List<Map<String,dynamic>>.from(await supabase.from('payment_methods').select().order('created_at', ascending: false));
  Future<List<Map<String,dynamic>>> loadMarketingCodes() async => List<Map<String,dynamic>>.from(await supabase.from('marketing_referral_codes').select('code,is_active,created_at').order('code'));
  Future<List<Map<String,dynamic>>> loadVerifications() async { final rows=List<Map<String,dynamic>>.from(await supabase.from('customer_verifications').select('*').order('created_at',ascending:false)); if(rows.isEmpty)return rows; final ids=rows.map((r)=>r['customer_id'].toString()).toList(); final ps=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').inFilter('id',ids)); final map={for(final p in ps)p['id'].toString():p}; for(final r in rows){r['profile']=map[r['customer_id'].toString()];} return rows; }
  Future<List<Map<String,dynamic>>> loadDownPayments() async => List<Map<String,dynamic>>.from(await supabase.from('down_payment_submissions').select('*, credit_applications(id, product_id, proposed_down_payment, products(brand,model))').eq('is_archived',false).order('created_at',ascending:false));
  Future<Map<String,num>> loadRevenue() async {
    final results=await Future.wait([
      supabase.from('down_payment_submissions').select('application_id,credit_applications(proposed_down_payment)').eq('status','verified'),
      supabase.from('payments').select('amount').eq('status','verified'),
    ]);
    num downPaymentTotal=0, installmentTotal=0;
    for(final row in List<Map<String,dynamic>>.from(results[0] as List)){
      final app=row['credit_applications'] as Map<String,dynamic>?;
      downPaymentTotal+=(app?['proposed_down_payment'] as num?)??0;
    }
    for(final row in List<Map<String,dynamic>>.from(results[1] as List)){
      installmentTotal+=(row['amount'] as num?)??0;
    }
    return {'down_payment':downPaymentTotal,'installments':installmentTotal,'total':downPaymentTotal+installmentTotal};
  }
  Future<void> refresh() async { setState(() { applications = loadApplications(); products = loadProducts(); paymentMethods = loadPaymentMethods(); downPayments=loadDownPayments(); verifications=loadVerifications(); marketingCodes=loadMarketingCodes(); revenue=loadRevenue(); }); }
  Future<void> reviewVerification(Map<String,dynamic> row,String status) async {
    final note=TextEditingController();
    if(status=='rejected'){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Alasan data perlu diperbaiki'),content:TextField(controller:note,maxLines:3,decoration:const InputDecoration(labelText:'Catatan untuk pelanggan')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Kirim'))]));
      if(ok!=true){note.dispose();return;}
    }
    try{
      await supabase.from('customer_verifications').update({'status':status,'admin_note':note.text.trim(),'reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      final approved=status=='approved';
      await supabase.from('customer_notifications').insert({'customer_id':row['customer_id'],'title':approved?'Verifikasi disetujui':'Verifikasi perlu diperbaiki','message':approved?'Selamat, data Anda telah terverifikasi dan disetujui. Silakan pilih produk untuk melanjutkan.':'Data verifikasi Anda perlu diperbaiki. Catatan Admin: ${note.text.trim()}','notification_type':approved?'success':'warning'});
      if(mounted){setState(()=>verifications=loadVerifications());ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(approved?'Verifikasi disetujui.':'Catatan perbaikan dikirim.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Status verifikasi gagal diperbarui.')));}
    note.dispose();
  }
  Future<void> openVerificationDocument(Map<String,dynamic> row,String field,String title)async{
    try{final url=await supabase.storage.from('private-documents').createSignedUrl(row[field].toString(),120);if(!mounted)return;showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:Image.network(url,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Text('Dokumen tidak dapat ditampilkan.')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))]));}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Dokumen tidak dapat dibuka.')));}
  }
  Future<void> verifyDownPayment(Map<String,dynamic> row) async {
    try {
      await supabase.from('down_payment_submissions').update({'status':'verified','verified_by':supabase.auth.currentUser!.id,'verified_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      final application=await supabase.from('credit_applications').select('customer_id').eq('id',row['application_id']).single();
      await supabase.from('customer_notifications').insert({'customer_id':application['customer_id'],'application_id':row['application_id'],'title':'Pembayaran uang muka telah diverifikasi','message':'Pembayaran uang muka anda telah di verifikasi dan telah kami terima. Kami akan memproses dan mengirimkan pesanan anda segera.','notification_type':'payment'});
      if(mounted){setState(()=>downPayments=loadDownPayments());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pembayaran uang muka berhasil diverifikasi.')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal memverifikasi pembayaran uang muka.'))); }
  }
  Future<void> archiveApplication(Map<String,dynamic> row) async {
    final restoring=showArchivedApplications;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(restoring?'Kembalikan pengajuan?':'Sembunyikan pengajuan dari daftar?'),
      content:Text(restoring
        ?'Pengajuan '+(row['order_number']??'').toString()+' akan ditampilkan kembali pada daftar utama.'
        :'Pengajuan '+(row['order_number']??'').toString()+' akan dipindahkan ke arsip. Riwayat dan data transaksi tetap tersimpan.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(restoring?'Kembalikan':'Arsipkan'))],
    ));
    if(yes!=true)return;
    try{
      await supabase.from('credit_applications').update({'is_archived':!restoring}).eq('id',row['id']);
      if(mounted){refresh();ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(restoring?'Pengajuan dikembalikan.':'Pengajuan dipindahkan ke arsip.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan belum dapat diarsipkan.')));}
  }
  Future<void> deleteDownPayment(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Hapus konfirmasi uang muka?'),
      content:const Text('Notifikasi konfirmasi uang muka akan disembunyikan dari daftar Admin. Catatan pembayaran yang sudah diverifikasi tetap disimpan dan tidak mengurangi saldo penghasilan.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Hapus'))],
    ));
    if(yes!=true)return;
    try{
      await supabase.from('down_payment_submissions').update({'is_archived':true}).eq('id',row['id']);
      if(mounted){setState(()=>downPayments=loadDownPayments());ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Notifikasi uang muka disembunyikan. Saldo dan riwayat transaksi tetap tersimpan.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Konfirmasi uang muka belum dapat dihapus.')));}
  }
  Future<void> setStatus(Map<String,dynamic> row, String status) async {
    try {
      await supabase.from('credit_applications').update({'status':status,'reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Status pengajuan diperbarui.'))); refresh(); }
    } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gagal memperbarui. Periksa izin database.'))); }
  }
  Future<void> setShippingStatus(Map<String,dynamic> row, String status) async {
    try {
      await supabase.from('credit_applications').update({'shipping_status':status}).eq('id',row['id']);
      row['shipping_status']=status;
      if(mounted){setState(()=>applications=loadApplications());ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Status pengiriman diperbarui: $status')));}
    } catch (_) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal memperbarui status pengiriman.'))); }
  }
  Future<void> sendCustomerMessage(Map<String,dynamic> row,String message) async {
    final clean=message.trim();
    if(clean.isEmpty){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Isi pesan terlebih dahulu.')));return;}
    try{
      await supabase.from('customer_notifications').insert({
        'customer_id':row['customer_id'],'application_id':row['id'],
        'title':'Pesan dari Customer Service','message':clean,'notification_type':'message',
      });
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesan berhasil dikirim ke Customer.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Pesan gagal dikirim: ${e is PostgrestException?e.message:'Periksa koneksi dan izin Admin.'}')));
    }
  }
  Future<void> viewKtp(Map<String,dynamic> row) async => viewDocument(row,'ktp');
  Future<void> viewDocument(Map<String,dynamic> row,String type) async {
    try {
      final doc = await supabase.from('private_documents').select('storage_object_path').eq('application_id', row['id']).eq('document_type',type).maybeSingle();
      if (doc == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Foto KTP belum tersedia.')));
        return;
      }
      final url = await supabase.storage.from('private-documents').createSignedUrl(doc['storage_object_path'].toString(), 120);
      if (!mounted) return;
      showDialog(context:context,builder:(ctx)=>AlertDialog(title:Text(type=='ktp'?'Foto KTP pelanggan':type=='family_card'?'Foto Kartu Keluarga':'Foto Slip Gaji'),content:Image.network(url,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Text('Foto tidak dapat ditampilkan.')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup'))]));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('KTP tidak dapat dibuka. Periksa bucket dan kebijakan Storage.')));
    }
  }
  Future<void> approve(Map<String,dynamic> row) async {
    String? createdContractId;
    try {
      final product = await supabase.from('products').select().eq('id', row['product_id']).single();
      final cash = (product['cash_price'] as num).toDouble();
      final down = (row['proposed_down_payment'] as num).toDouble();
      final principal = cash - down;
      final tenor = row['tenor_months'] as int;
      final rate = (product['monthly_flat_interest'] as num).toDouble();
      final interest = principal * rate / 100 * tenor;
      final total = principal + interest;
      final monthly = double.parse((total / tenor).toStringAsFixed(2));
      final contract = await supabase.from('credit_contracts').insert({
        'application_id': row['id'], 'customer_id': row['customer_id'],
        'product_id': row['product_id'], 'cash_price': cash, 'down_payment': down,
        'principal_after_dp': principal, 'monthly_flat_interest': rate,
        'tenor_months': tenor, 'total_interest': interest,
        'total_payable': total, 'monthly_installment': monthly,
        'contract_status':'pending_signature',
        'terms_snapshot':{
          'order_number':row['order_number'],
          'product':(product['brand']??'').toString()+' '+(product['model']??'').toString(),
          'cash_price':cash,'down_payment':down,'principal_after_dp':principal,
          'monthly_flat_interest':rate,'tenor_months':tenor,'total_interest':interest,
          'total_payable':total,'monthly_installment':monthly,
          'created_at':DateTime.now().toIso8601String(),
        },
      }).select('id').single();
      createdContractId = contract['id'].toString();
      final now = DateTime.now();
      final schedule = <Map<String,dynamic>>[];
      for (var n = 1; n <= tenor; n++) {
        final due = DateTime(now.year, now.month + n, 1);
        final amount = n == tenor ? total - monthly * (tenor - 1) : monthly;
        schedule.add({'contract_id':contract['id'],'installment_number':n,
          'due_date':due.toIso8601String().substring(0,10),
          'amount_due':double.parse(amount.toStringAsFixed(2))});
      }
      await supabase.from('installments').insert(schedule);
      await supabase.from('credit_applications').update({
        'status':'approved','reviewed_by':supabase.auth.currentUser!.id,
        'reviewed_at':DateTime.now().toIso8601String(),
      }).eq('id',row['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pengajuan disetujui dan kontrak cicilan dibuat.')));
        refresh();
      }
    } catch (_) {
      if (createdContractId != null) {
        try { await supabase.from('credit_contracts').delete().eq('id', createdContractId); } catch (_) {}
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Persetujuan gagal. Kontrak sementara dibatalkan; periksa izin tabel kontrak dan cicilan.')));
    }
  }

  Future<void> cancelApplicationBySystem(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Batalkan pesanan pelanggan?'),content:Text('Pesanan ${row['order_number']??'-'} akan ditandai “Dibatalkan oleh system”. Pelanggan dapat mengajukan kembali. Pembatalan tidak dapat dilakukan jika uang muka sudah diverifikasi.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Kembali')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Batalkan pesanan'))]));
    if(yes!=true)return;
    try{final sub=await supabase.from('down_payment_submissions').select('id,status').eq('application_id',row['id']).maybeSingle();if(sub?['status']=='verified'){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan tidak dapat dibatalkan karena uang muka sudah diverifikasi.')));return;}await supabase.from('credit_applications').update({'status':'cancelled','cancellation_source':'system','reviewed_by':supabase.auth.currentUser!.id,'reviewed_at':DateTime.now().toIso8601String()}).eq('id',row['id']).eq('status','approved');if(sub!=null)await supabase.from('down_payment_submissions').delete().eq('id',sub['id']);await supabase.from('customer_notifications').insert({'customer_id':row['customer_id'],'application_id':row['id'],'title':'Pesanan dibatalkan oleh Admin','message':'Pesanan Anda dibatalkan oleh Admin KreditKu. Anda dapat mengajukan kembali melalui aplikasi KreditKu.','notification_type':'warning'});if(mounted){refresh();ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan dibatalkan oleh system. Pelanggan dapat mengajukan kembali.')));}}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pesanan gagal dibatalkan. Periksa koneksi dan izin database.')));}
  }
  Future<void> openApplication(Map<String,dynamic> row) async {
    final messageController=TextEditingController();
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Detail pengajuan pelanggan'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text((row['products']?['brand']??'').toString()+' '+(row['products']?['model']??'').toString(),style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Text('No. Pesanan: ${row['order_number']??'-'}',style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
          Text('Status saat ini: ${statusLabel(row['status'],row['cancellation_source'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('Kurir: ${row['shipping_method']??'JNE (Reguler)'}'),
          Text('Status pengiriman: ${row['shipping_status']??'Di proses'}',style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF145DA0))),
          const SizedBox(height:8),
          const Text('Perbarui status pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
          Wrap(spacing:6,runSpacing:6,children:[
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Di proses'),child:const Text('Di proses')),
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Di kirim'),child:const Text('Di kirim')),
            OutlinedButton(onPressed:()=>setShippingStatus(row,'Telah sampai tujuan'),child:const Text('Telah sampai tujuan')),
          ]),
          const Divider(),
          Text('Uang muka: ${money(row['proposed_down_payment'])}'),
          Text('Tenor: ${row['tenor_months']} bulan'),
          Text('Alamat domisili: ${row['residential_address']??'-'}'),
          const SizedBox(height:8),const Text('Alamat lengkap pengiriman',style:TextStyle(fontWeight:FontWeight.bold)),
          Text('Jalan: ${row['shipping_street']??'-'}'),Text('No. rumah: ${row['shipping_house_number']??'-'}'),Text('RT/RW: ${row['shipping_rt_rw']??'-'}'),
          Text('Kelurahan: ${row['shipping_kelurahan']??'-'}'),Text('Kecamatan: ${row['shipping_kecamatan']??'-'}'),Text('Kota/Kabupaten: ${row['shipping_city']??'-'}'),Text('Kode pos: ${row['shipping_postal_code']??'-'}'),
          Text('Pekerjaan: ${row['occupation']??'-'}'),
          Text('Gaji per bulan: ${money(row['monthly_salary'])}'),
          Text('Kontak darurat: ${row['emergency_contact_name']??'-'} (${row['emergency_contact_phone']??'-'})'),
          if ((row['customer_note']??'').toString().isNotEmpty) Text('Catatan pelanggan: ${row['customer_note']}'),
          const SizedBox(height:12),
          const Text('Dokumen pelanggan',style:TextStyle(fontWeight:FontWeight.bold)),
          Wrap(spacing:6,runSpacing:4,children:[
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'ktp'),icon:const Icon(Icons.badge),label:const Text('KTP')),
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'family_card'),icon:const Icon(Icons.family_restroom),label:const Text('Kartu Keluarga')),
            OutlinedButton.icon(onPressed:()=>viewDocument(row,'salary_slip'),icon:const Icon(Icons.receipt_long),label:const Text('Slip gaji')),
          ]),
          const SizedBox(height:12),
          const Text('Pesan untuk Customer',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          TextField(controller:messageController,maxLines:3,decoration:const InputDecoration(hintText:'Tulis informasi atau pesan untuk pelanggan...',border:OutlineInputBorder())),
          const SizedBox(height:12),
          const Text('Keputusan Admin',style:TextStyle(fontWeight:FontWeight.bold)),
          const Text('Pilih salah satu tombol di bawah untuk memperbarui status pelanggan.'),
        ],
      ))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Tutup')),
        OutlinedButton.icon(onPressed:() async {final msg=messageController.text;Navigator.pop(ctx);await sendCustomerMessage(row,msg);},icon:const Icon(Icons.send),label:const Text('Kirim pesan')),
        FilledButton.tonal(onPressed:() async { Navigator.pop(ctx); await setStatus(row,'reviewing'); },child:const Text('Dalam Review')),
        FilledButton(onPressed:() async { Navigator.pop(ctx); await approve(row); },child:const Text('Setujui')),
        FilledButton.tonal(onPressed:() async { Navigator.pop(ctx); await setStatus(row,'rejected'); },child:const Text('Tolak')),
        if(row['status']=='approved')OutlinedButton.icon(onPressed:() async {Navigator.pop(ctx);await cancelApplicationBySystem(row);},icon:const Icon(Icons.cancel_outlined),label:const Text('Batalkan Pesanan')),
      ],
    ));
    messageController.dispose();
  }

  Future<void> addPaymentMethod([Map<String,dynamic>? existing]) async {
    final name = TextEditingController(text:(existing?['name']??'').toString());
    final holder = TextEditingController(text:(existing?['account_name']??'').toString());
    final number = TextEditingController(text:(existing?['account_number']??'').toString());
    final instructions = TextEditingController(text:(existing?['instructions']??'').toString());
    final paymentUrl = TextEditingController(text:(existing?['payment_url']??'').toString());
    XFile? logoPhoto, qrPhoto;
    final ok = await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:Text(existing == null ? 'Tambah metode pembayaran' : 'Ubah metode pembayaran'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Nama metode (Bank BCA, QRIS, Tunai)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:holder,decoration:const InputDecoration(labelText:'Nama pemilik rekening (opsional)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:number,decoration:const InputDecoration(labelText:'Nomor rekening / ID pembayaran (opsional)',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:instructions,maxLines:3,decoration:const InputDecoration(labelText:'Instruksi pembayaran untuk pelanggan',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:paymentUrl,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Tautan pembayaran langsung (opsional)',hintText:'https://...',border:OutlineInputBorder())),
        const SizedBox(height:10),
        OutlinedButton.icon(onPressed:() async {final p=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:88);if(p!=null)setDialogState(()=>logoPhoto=p);},icon:const Icon(Icons.image),label:Text(logoPhoto==null?'Unggah logo / foto bank':'Logo dipilih: ${logoPhoto!.name}')),
        if(logoPhoto!=null)Image.file(File(logoPhoto!.path),height:65,fit:BoxFit.contain),
        OutlinedButton.icon(onPressed:() async {final p=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:90);if(p!=null)setDialogState(()=>qrPhoto=p);},icon:const Icon(Icons.qr_code_2),label:Text(qrPhoto==null?'Unggah foto kode QRIS':'QRIS dipilih: ${qrPhoto!.name}')),
        if(qrPhoto!=null)Image.file(File(qrPhoto!.path),height:150,fit:BoxFit.contain),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Simpan'))],
    )));
    if(ok==true) {
      try {
        String? logoPath=existing?['logo_path']?.toString();
        String? qrPath=existing?['qr_image_path']?.toString();
        Future<String> uploadPaymentImage(XFile file,String kind) async {
          final ext=file.name.toLowerCase().endsWith('.png')?'png':'jpg';
          final path='payment-media/${DateTime.now().millisecondsSinceEpoch}_${kind}.$ext';
          await supabase.storage.from('product-images').upload(path,File(file.path),fileOptions:FileOptions(contentType:ext=='png'?'image/png':'image/jpeg'));
          return path;
        }
        if(logoPhoto!=null)logoPath=await uploadPaymentImage(logoPhoto!,'logo');
        if(qrPhoto!=null)qrPath=await uploadPaymentImage(qrPhoto!,'qris');
        final data={'name':name.text.trim(),'account_name':holder.text.trim(),'account_number':number.text.trim(),'instructions':instructions.text.trim(),'payment_url':paymentUrl.text.trim(),'logo_path':logoPath,'qr_image_path':qrPath,'updated_at':DateTime.now().toIso8601String(),'is_active':true};
        if(name.text.trim().isEmpty) throw Exception('Nama metode wajib diisi');
        if(existing==null) { await supabase.from('payment_methods').insert(data); }
        else { await supabase.from('payment_methods').update(data).eq('id',existing['id']); }
        if(mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Metode pembayaran berhasil disimpan.'))); setState(()=>paymentMethods=loadPaymentMethods()); }
      } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal menyimpan metode pembayaran. Periksa izin database.'))); }
    }
    for(final c in [name,holder,number,instructions,paymentUrl]) { c.dispose(); }
  }
  Future<void> deletePaymentMethod(Map<String,dynamic> row) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Hapus metode pembayaran?'),content:Text('Metode "${row['name']}" akan dihapus dari daftar pembayaran pelanggan.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Hapus'))]));
    if(yes!=true)return;
    try{await supabase.from('payment_methods').delete().eq('id',row['id']);if(mounted)setState(()=>paymentMethods=loadPaymentMethods());}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Metode pembayaran tidak dapat dihapus.')));}
  }
  Future<void> togglePaymentMethod(Map<String,dynamic> row) async {
    try {
      await supabase.from('payment_methods').update({'is_active':!(row['is_active']==true),'updated_at':DateTime.now().toIso8601String()}).eq('id',row['id']);
      if(mounted) setState(()=>paymentMethods=loadPaymentMethods());
    } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Tidak dapat mengubah status metode pembayaran.'))); }
  }
  Future<void> sendPaymentMethod(Map<String,dynamic> method) async {
    try {
      final customers=List<Map<String,dynamic>>.from(await supabase.from('profiles').select('id,full_name,phone').eq('role','customer').order('full_name'));
      if(!mounted)return;
      if(customers.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Belum ada akun pelanggan.'))); return; }
      final chosen=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Kirim metode pembayaran'),
        content:SizedBox(width:360,child:ListView(shrinkWrap:true,children:customers.map((c)=>ListTile(
          title:Text((c['full_name']??'Pelanggan').toString()),
          subtitle:Text((c['phone']??'Nomor HP belum diisi').toString()),
          onTap:()=>Navigator.pop(ctx,c),
        )).toList())),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Batal'))],
      ));
      if(chosen==null)return;
      var phone=(chosen['phone']??'').toString().replaceAll(RegExp(r'[^0-9]'),'');
      if(phone.startsWith('0')) phone='62'+phone.substring(1);
      else if(!phone.startsWith('62')) phone='62'+phone;
      if(phone.length<10) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Nomor HP pelanggan belum valid.'))); return; }
      final message='Informasi pembayaran KreditKu\n\nMetode: ${method['name']}\nAtas nama: ${method['account_name']}\nNomor / ID: ${method['account_number']}\nInstruksi: ${method['instructions']}\n\nSilakan konfirmasi pembayaran melalui aplikasi KreditKu.';
      final uri=Uri.parse('https://wa.me/'+phone+'?text='+Uri.encodeComponent(message));
      final launched=await launchUrl(uri,mode:LaunchMode.externalApplication);
      if(!launched && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('WhatsApp tidak dapat dibuka pada perangkat ini.')));
    } catch (_) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal mengambil data pelanggan.'))); }
  }

  Future<void> addProduct([Map<String,dynamic>? existing]) async {
    final brand=TextEditingController(text:(existing?['brand']??'SAMSUNG').toString().toUpperCase());
    final model=TextEditingController(text:(existing?['model']??'').toString());
    final brandOptions=['IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'];
    if(!brandOptions.contains(brand.text))brandOptions.add(brand.text);
    final price=TextEditingController(text:(existing?['cash_price']??'').toString());
    final dp=TextEditingController(text:(existing?['down_payment']??0).toString());
    final rate=TextEditingController(text:(existing?['monthly_flat_interest']??0).toString());
    final stock=TextEditingController(text:(existing?['stock']??0).toString());
    final description=TextEditingController(text:(existing?['description']??'').toString());
    final tenors=TextEditingController(text:((existing?['available_tenors'] as List?)??[3,6,9,12,18,24]).join(','));
    bool active = existing == null ? true : existing['is_active'] != false;
    XFile? photo;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:Text(existing==null?'Tambah HP':'Edit seluruh data produk'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        OutlinedButton.icon(onPressed:() async {final picked=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:85);if(picked!=null)setDialogState(()=>photo=picked);},icon:const Icon(Icons.add_a_photo),label:Text(photo==null?'Pilih / ganti foto produk':'Foto dipilih: ${photo!.name}')),
        if(photo!=null) Padding(padding:const EdgeInsets.only(bottom:10),child:ClipRRect(borderRadius:BorderRadius.circular(10),child:Image.file(File(photo!.path),height:130,fit:BoxFit.contain)))
        else if((existing?['image_path']??'').toString().isNotEmpty) Padding(padding:const EdgeInsets.only(bottom:10),child:Image.network(supabase.storage.from('product-images').getPublicUrl(existing!['image_path'].toString()),height:130,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
        DropdownButtonFormField<String>(value:brand.text,decoration:const InputDecoration(labelText:'Kategori merek HP',border:OutlineInputBorder()),items:brandOptions.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setDialogState(()=>brand.text=v??brand.text)),
        field(model,'Model'),field(price,'Harga tunai'),field(dp,'Uang muka standar'),field(rate,'Bunga flat per bulan (%)'),field(stock,'Stok'),
        TextField(controller:description,maxLines:3,decoration:const InputDecoration(labelText:'Deskripsi produk',border:OutlineInputBorder())),
        const SizedBox(height:8),
        TextField(controller:tenors,decoration:const InputDecoration(labelText:'Pilihan tenor (bulan), pisahkan koma',hintText:'3,6,9,12,18,24',border:OutlineInputBorder())),
        if(existing!=null) StatefulBuilder(builder:(ctx,setActive)=>SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Produk aktif / tampil di Customer'),value:active,onChanged:(v)=>setActive(()=>active=v))),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(existing==null?'Simpan produk':'Simpan perubahan'))],
    )));
    if(ok==true) {
      try {
        String? imagePath=existing?['image_path']?.toString();
        if(photo!=null) {
          final ext=photo!.name.toLowerCase().endsWith('.png')?'png':photo!.name.toLowerCase().endsWith('.webp')?'webp':'jpg';
          imagePath='${supabase.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.$ext';
          await supabase.storage.from('product-images').upload(imagePath,File(photo!.path),fileOptions:FileOptions(contentType:ext=='png'?'image/png':ext=='webp'?'image/webp':'image/jpeg'));
        }
        final parsedTenors=tenors.text.split(',').map((v)=>int.parse(v.trim())).where((v)=>v>0).toList();
        if(parsedTenors.isEmpty)throw Exception('Pilihan tenor belum valid');
        final data={'brand':brand.text.trim(),'model':model.text.trim(),'description':description.text.trim(),'cash_price':double.parse(price.text),'down_payment':double.parse(dp.text),'monthly_flat_interest':double.parse(rate.text),'available_tenors':parsedTenors,'stock':int.parse(stock.text),'image_path':imagePath,'is_active':active};
        if(brand.text.trim().isEmpty||model.text.trim().isEmpty||price.text.trim().isEmpty) throw Exception('Lengkapi data produk');
        if(existing==null) {await supabase.from('products').insert(data);}
        else {await supabase.from('products').update(data).eq('id',existing['id']);}
        if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(existing==null?'Produk berhasil ditambahkan.':'Seluruh data produk berhasil diperbarui.')));setState(()=>products=loadProducts());}
      } catch(e) {if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gagal menyimpan produk. Periksa semua isian dan izin database.')));}
    }
    for(final x in [brand,model,price,dp,rate,stock,description,tenors]){x.dispose();}
  }
  Widget field(TextEditingController c,String label)=>Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:c,keyboardType: (label=='Merek' || label=='Model') ? TextInputType.text : const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  Widget _adminDashboard()=>ListView(padding:const EdgeInsets.all(16),children:[
    Card(clipBehavior:Clip.antiAlias,child:Container(width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:16,vertical:14),decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFFEAF8FF),Color(0xFFFFFFFF)],begin:Alignment.topLeft,end:Alignment.bottomRight)),child:Row(children:[
      const KreditKuLogo(size:66),const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Kreditku Indo Digital',maxLines:2,overflow:TextOverflow.visible,style:TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:Color(0xFF073D79),height:1.15)),
        SizedBox(height:5),Text('Dashboard Admin',style:TextStyle(fontSize:13,fontWeight:FontWeight.w700,color:Color(0xFF1685B9))),
        Text('Ringkasan pembayaran dan pengelolaan',style:TextStyle(fontSize:11,color:Colors.black54)),
        SizedBox(height:5),
        Text(DateFormat('dd/MM/yyyy • HH:mm:ss').format(dashboardNow),style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:Color(0xFF145DA0))),
      ])),
    ]))),

    const SizedBox(height:12),
    FutureBuilder<Map<String,num>>(future:revenue,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Card(child:Padding(padding:EdgeInsets.all(18),child:Center(child:CircularProgressIndicator())));
      if(snap.hasError)return Card(child:ListTile(leading:const Icon(Icons.cloud_off,color:Colors.red),title:const Text('Saldo pembayaran belum dapat dimuat'),subtitle:const Text('Tarik layar ke bawah atau tekan muat ulang.')));
      final data=snap.data??{};
      return Card(clipBehavior:Clip.antiAlias,child:InkWell(
        borderRadius:BorderRadius.circular(14),
        onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AdminRevenueHistoryPage())),
        child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFF0B4FA8),Color(0xFF2386D8)],begin:Alignment.topLeft,end:Alignment.bottomRight)),padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Row(children:[Icon(Icons.account_balance_wallet,color:Colors.white),SizedBox(width:8),Text('Saldo Penghasilan',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w600)),Spacer(),Icon(Icons.open_in_new,color:Colors.white70,size:18)]),
          const SizedBox(height:10),Text(money(data['total']),style:const TextStyle(color:Colors.white,fontSize:28,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),const Text('Ketuk untuk melihat riwayat transaksi uang muka dan cicilan.',style:TextStyle(color:Colors.white70,fontSize:11)),
        ]))));
    }),
    const SizedBox(height:12),
    const Text('Menu pengelolaan',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold,color:Color(0xFF12345A))),
    const SizedBox(height:8),
    GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.35,children:[
      _adminMenu(Icons.account_balance_outlined,'Metode Pembayaran','Atur rekening dan QRIS',7),
      _adminMenu(Icons.payments_outlined,'Konfirmasi Uang Muka','Verifikasi pembayaran',3),
      _adminMenu(Icons.verified_user_outlined,'Verifikasi Pelanggan','Periksa data pelanggan',6),
      _adminMenu(Icons.support_agent_outlined,'Akun CS','Kelola akun Customer Service',5),
      _adminMenu(Icons.qr_code_2,'Kode Marketing','Lihat dan bagikan kode referral',9),
      _adminMenu(Icons.business_outlined,'Company Profile','Profil resmi perusahaan dan pemilik',10),
      _adminMenu(Icons.receipt_long_outlined,'Riwayat Transaksi','Lihat pembayaran yang telah lunas',11),
    ]),
    const SizedBox(height:8),Card(child:ListTile(leading:const Icon(Icons.refresh),title:const Text('Muat ulang data'),subtitle:const Text('Perbarui saldo dan informasi dashboard'),onTap:refresh)),
  ]);
  Widget _adminMenu(IconData icon,String title,String detail,int target)=>Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>setState(()=>tab=target),child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFFEAF4FF),Colors.white])),padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Icon(icon,size:30,color:const Color(0xFF145DA0)),const SizedBox(height:8),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),Text(detail,style:const TextStyle(fontSize:11,color:Colors.black54))]))));
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tab==8?'Kreditku Indo Digital':tab==10?'Company Profile - Kreditku Indo Digital':tab==11?'Riwayat Transaksi - Kreditku Indo Digital':tab==2?'Kreditku Indo Digital - Metode Pembayaran':tab==3?'Kreditku Indo Digital - Transaksi Pembayaran':tab==9?'Kreditku Indo Digital - Kode Marketing':showArchivedApplications?'Kreditku Indo Digital - Arsip':'Kreditku Indo Digital - Admin'),actions:[IconButton(tooltip:'Beranda Admin',onPressed:()=>setState(()=>tab=8),icon:const Icon(Icons.home_outlined)),if(tab==0)IconButton(tooltip:showArchivedApplications?'Lihat pengajuan aktif':'Lihat arsip pengajuan',onPressed:()=>setState((){showArchivedApplications=!showArchivedApplications;applications=loadApplications();}),icon:Icon(showArchivedApplications?Icons.inbox_outlined:Icons.archive_outlined)),IconButton(onPressed:()=>supabase.auth.signOut(),icon:const Icon(Icons.logout))]),
    body:brandedBackground(tab==8 ? _adminDashboard() : tab==10 ? const CompanyProfilePage() : tab==11 ? const AdminRevenueHistoryPage() : tab==0 ? FutureBuilder<List<Map<String,dynamic>>>(future:applications,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off,size:42),const Text('Data pengajuan belum dapat dimuat.'),Text(snap.error.toString(),textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:Colors.red)),TextButton.icon(onPressed:refresh,icon:const Icon(Icons.refresh),label:const Text('Muat ulang'))])));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan pelanggan.'));
      return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(12),children:[
        const Padding(padding:EdgeInsets.fromLTRB(4,4,4,12),child:Text('Ketuk pengajuan untuk melihat data dan mengambil keputusan.',style:TextStyle(color:Colors.black54))),
        ...rows.map((r)=>Card(child:ListTile(
          contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:8),
          title:Text((r['products']?['brand']??'').toString()+' '+(r['products']?['model']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Padding(padding:const EdgeInsets.only(top:5),child:Text('No. Pesanan: ${r['order_number']??'-'}\nUang muka ${money(r['proposed_down_payment'])} • ${r['tenor_months']} bulan\nStatus: ${statusLabel(r['status'],r['cancellation_source'])}')),
          isThreeLine:true,
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[PopupMenuButton<String>(tooltip:'Kelola pengajuan',onSelected:(_)=>archiveApplication(r),itemBuilder:(_)=>[PopupMenuItem(value:'archive',child:Text(showArchivedApplications?'Kembalikan dari arsip':'Arsipkan pengajuan'))]),const Icon(Icons.chevron_right)]),
          onTap:()=>openApplication(r),
        ))),
      ]));
    }):tab==1 ? FutureBuilder<List<Map<String,dynamic>>>(future:products,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Produk gagal dimuat.'));
      final rows=snap.data??[];
      final filteredProducts=selectedAdminBrand=='SEMUA'?rows:rows.where((p)=>(p['brand']??'').toString().toUpperCase()==selectedAdminBrand).toList();
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Column(children:[
          Row(children:[const Expanded(child:Text('Katalog HP',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),IconButton.filledTonal(tooltip:productsGridView?'Tampilan daftar':'Tampilan grid',onPressed:()=>setState(()=>productsGridView=!productsGridView),icon:Icon(productsGridView?Icons.view_list:Icons.grid_view)),const SizedBox(width:6),FilledButton.icon(onPressed:addProduct,icon:const Icon(Icons.add),label:const Text('Tambah'))]),
          Align(alignment:Alignment.centerLeft,child:Text(productsGridView?'Tampilan: dua produk berjajar':'Tampilan: daftar ke bawah',style:const TextStyle(fontSize:12,color:Colors.black54))),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(value:selectedAdminBrand,decoration:const InputDecoration(labelText:'Filter kategori',border:OutlineInputBorder()),items:['SEMUA','IPHONE','SAMSUNG','XIAOMI','VIVO','OPPO','HUAWEI','INFINIX','HONOR','TECNO','REALME','MOTOROLA','IQOO','ASUS','ZTE'].map((v)=>DropdownMenuItem(value:v,child:Text(v=='SEMUA'?'Semua merek':v))).toList(),onChanged:(v)=>setState(()=>selectedAdminBrand=v??'SEMUA'))
        ])),
        Expanded(child:productsGridView
          ? GridView.builder(padding:const EdgeInsets.all(10),gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:.72),itemCount:filteredProducts.length,itemBuilder:(context,index){
              final p=filteredProducts[index];
              return Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>addProduct(p),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Expanded(child:(p['image_path']??'').toString().isEmpty?const Center(child:Icon(Icons.phone_android,size:52)):Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image,size:42))),
                Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('${p['brand']??''} ${p['model']??''}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
                  const SizedBox(height:4),Text(money(p['cash_price']),style:const TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.bold)),
                  Text('Stok ${p['stock']} • ${p['is_active']==true?'Aktif':'Nonaktif'}',style:const TextStyle(fontSize:11,color:Colors.black54)),
                  Align(alignment:Alignment.centerRight,child:IconButton(visualDensity:VisualDensity.compact,onPressed:()=>addProduct(p),icon:const Icon(Icons.edit_outlined)))
                ]))
              ])));
            })
          : ListView(padding:const EdgeInsets.symmetric(horizontal:12),children:filteredProducts.map((p)=>Card(child:ListTile(
              leading:(p['image_path']??'').toString().isEmpty?const CircleAvatar(child:Icon(Icons.phone_android)):ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.network(supabase.storage.from('product-images').getPublicUrl(p['image_path'].toString()),width:64,height:64,fit:BoxFit.cover,errorBuilder:(c,e,s)=>const Icon(Icons.broken_image))),
              title:Text((p['brand']??'').toString()+' '+(p['model']??'').toString()),
              subtitle:Text(money(p['cash_price'])+' • Stok '+p['stock'].toString()+' • Bunga '+p['monthly_flat_interest'].toString()+'% • ${p['is_active']==true?'Aktif':'Nonaktif'}'),
              trailing:IconButton(tooltip:'Edit seluruh data produk',icon:const Icon(Icons.edit),onPressed:()=>addProduct(p)),
              onTap:()=>addProduct(p),
            ))).toList())),
      ]);
    }):tab==3 ? FutureBuilder<List<Map<String,dynamic>>>(future:downPayments,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Konfirmasi uang muka gagal dimuat.'));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada konfirmasi pembayaran uang muka.'));
      return RefreshIndicator(onRefresh:() async {setState(()=>downPayments=loadDownPayments());await downPayments;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final app=r['credit_applications']??{};
        final prod=app['products']??{};
        final name='${prod['brand']??'HP'} ${prod['model']??''}';
        final pending=r['status']=='pending_review';
        return Card(child:ListTile(
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text('Customer: ${r['customer_id']}\\nUang muka: ${money(app['proposed_down_payment'])}\\nMetode: ${r['payment_method']}\\nStatus: ${pending?'Menunggu verifikasi':r['status']=='verified'?'Terverifikasi':'Ditolak'}'),
          isThreeLine:true,
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[if(pending)FilledButton(onPressed:()=>verifyDownPayment(r),child:const Text('Verifikasi'))else const Icon(Icons.check_circle,color:Colors.green),PopupMenuButton<String>(tooltip:'Kelola konfirmasi uang muka',onSelected:(_)=>deleteDownPayment(r),itemBuilder:(_)=>const[PopupMenuItem(value:'delete',child:Text('Hapus konfirmasi uang muka'))])]),
        ));
      }).toList()));
    }):tab==4 ? const AdminLiveChatPage() : tab==5 ? const AdminAccountsPage() : tab==6 ? FutureBuilder<List<Map<String,dynamic>>>(future:verifications,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Data verifikasi gagal dimuat.'));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada pengajuan verifikasi pelanggan.'));
      return RefreshIndicator(onRefresh:()async{setState(()=>verifications=loadVerifications());await verifications;},child:ListView(padding:const EdgeInsets.all(12),children:rows.map((r){
        final p=r['profile']??{};final status=(r['status']??'pending').toString();
        return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text((r['full_name']??p['full_name']??'Pelanggan').toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
          Text((r['phone']??p['phone']??'').toString()),Text('Pekerjaan: ${r['occupation']} • Gaji: ${money(r['monthly_salary'])}'),
          Text('Status: ${status.toUpperCase()}'),if((r['admin_note']??'').toString().isNotEmpty)Text('Catatan: ${r['admin_note']}'),
          Wrap(spacing:6,children:[
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'ktp_path','Foto KTP'),icon:const Icon(Icons.badge_outlined),label:const Text('KTP')),
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'family_card_path','Foto KK'),icon:const Icon(Icons.family_restroom),label:const Text('KK')),
            TextButton.icon(onPressed:()=>openVerificationDocument(r,'salary_slip_path','Slip Gaji'),icon:const Icon(Icons.receipt_long),label:const Text('Slip Gaji')),
          ]),
          if(status=='pending'||status=='reviewing')Row(children:[Expanded(child:OutlinedButton(onPressed:()=>reviewVerification(r,'rejected'),child:const Text('Perlu Perbaikan'))),const SizedBox(width:8),Expanded(child:FilledButton(onPressed:()=>reviewVerification(r,'approved'),child:const Text('Setujui Data')))]),
        ])));
      }).toList()));
    }) : tab==9 ? FutureBuilder<List<Map<String,dynamic>>>(future:marketingCodes,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Kode marketing gagal dimuat.'),TextButton.icon(onPressed:()=>setState(()=>marketingCodes=loadMarketingCodes()),icon:const Icon(Icons.refresh),label:const Text('Coba lagi'))])));
      final rows=snap.data??[];
      return RefreshIndicator(onRefresh:()async{setState(()=>marketingCodes=loadMarketingCodes());await marketingCodes;},child:ListView(padding:const EdgeInsets.all(12),children:[
        const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('Bagikan kode ini kepada marketing. Pelanggan wajib memasukkan salah satu kode aktif saat membuat akun KreditKu.',style:TextStyle(fontWeight:FontWeight.w500)))),
        ...rows.map((r)=>Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.campaign_outlined)),
          title:Text((r['code']??'').toString(),style:const TextStyle(fontWeight:FontWeight.bold,letterSpacing:1.2)),
          subtitle:Text(r['is_active']==true?'Aktif • Bisa digunakan pelanggan':'Nonaktif'),
          trailing:IconButton(tooltip:'Salin kode',icon:const Icon(Icons.copy),onPressed:()async{await Clipboard.setData(ClipboardData(text:r['code'].toString()));if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Kode '+r['code'].toString()+' disalin.')));}),
        ))),
      ]));
    }) : FutureBuilder<List<Map<String,dynamic>>>(future:paymentMethods,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return const Center(child:Text('Metode pembayaran gagal dimuat.'));
      final rows=snap.data??[];
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Row(children:[const Expanded(child:Text('Metode pembayaran',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),FilledButton.icon(onPressed:()=>addPaymentMethod(),icon:const Icon(Icons.add),label:const Text('Tambah'))])),
        Expanded(child:ListView(children:rows.map((m)=>Card(child:ListTile(
          title:Text((m['name']??'').toString()),
          leading:(m['logo_path']??'').toString().isEmpty?const CircleAvatar(child:Icon(Icons.account_balance)):ClipRRect(borderRadius:BorderRadius.circular(6),child:Image.network(supabase.storage.from('product-images').getPublicUrl(m['logo_path'].toString()),width:52,height:52,fit:BoxFit.contain,errorBuilder:(c,e,s)=>const Icon(Icons.account_balance))),
          subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(((m['account_name']??'').toString().isNotEmpty?'Atas nama: ${m['account_name']} • ':'')+(m['account_number']??'').toString()+' • '+((m['is_active']==true)?'Aktif':'Nonaktif')),if((m['qr_image_path']??'').toString().isNotEmpty)const Text('Kode QRIS terpasang'),if((m['payment_url']??'').toString().trim().isNotEmpty)const Text('Tautan pembayaran langsung tersedia',style:TextStyle(color:Color(0xFF145DA0),fontWeight:FontWeight.w600))]),
          isThreeLine:true,
          trailing:PopupMenuButton<String>(onSelected:(v){if(v=='edit')addPaymentMethod(m);if(v=='toggle')togglePaymentMethod(m);if(v=='send')sendPaymentMethod(m);if(v=='delete')deletePaymentMethod(m);},itemBuilder:(ctx)=>const[
            PopupMenuItem(value:'send',child:Text('Kirim ke customer (WhatsApp)')),
            PopupMenuItem(value:'edit',child:Text('Ubah rekening / foto')),
            PopupMenuItem(value:'toggle',child:Text('Aktif / nonaktif')),
            PopupMenuItem(value:'delete',child:Text('Hapus metode pembayaran')),
          ]),
        ))).toList())),
      ]);
    })),
    bottomNavigationBar:NavigationBar(
      height:66,
      labelBehavior:NavigationDestinationLabelBehavior.alwaysShow,
      selectedIndex: const [8,0,1,3,4].contains(tab) ? [8,0,1,3,4].indexOf(tab) : 0,
      onDestinationSelected:(index)=>setState(()=>tab=[8,0,1,3,4][index]),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home_rounded),label:'Beranda'),
        NavigationDestination(icon:Icon(Icons.assignment_outlined),selectedIcon:Icon(Icons.assignment_rounded),label:'Pengajuan'),
        NavigationDestination(icon:Icon(Icons.phone_android_outlined),selectedIcon:Icon(Icons.phone_android_rounded),label:'Produk'),
        NavigationDestination(icon:Icon(Icons.payments_outlined),selectedIcon:Icon(Icons.payments_rounded),label:'Uang Muka'),
        NavigationDestination(icon:Icon(Icons.chat_bubble_outline),selectedIcon:Icon(Icons.chat_bubble_rounded),label:'Live Chat'),
      ],
    ),
  );
}


class AdminRevenueHistoryPage extends StatefulWidget {
  const AdminRevenueHistoryPage({super.key});
  @override State<AdminRevenueHistoryPage> createState()=>_AdminRevenueHistoryPageState();
}
class _AdminRevenueHistoryPageState extends State<AdminRevenueHistoryPage> {
  late Future<List<Map<String,dynamic>>> records;
  @override void initState(){super.initState();records=_load();}
  Future<List<Map<String,dynamic>>> _load() async {
    final results=await Future.wait([
      supabase.from('down_payment_submissions')
        .select('id,application_id,customer_id,payment_method,created_at,credit_applications(order_number,proposed_down_payment)')
        .eq('status','verified').order('created_at',ascending:false),
      supabase.from('payments').select('id,customer_id,amount,method,created_at')
        .eq('status','verified').order('created_at',ascending:false),
    ]);
    final rows=<Map<String,dynamic>>[];
    for(final r in List<Map<String,dynamic>>.from(results[0] as List)){
      final app=r['credit_applications'] as Map<String,dynamic>?;
      rows.add({'id':r['id'],'type':'Uang Muka','amount':app?['proposed_down_payment']??0,
        'method':r['payment_method']??'-','created_at':r['created_at'],
        'order_number':app?['order_number']??r['application_id'],'customer_id':r['customer_id']});
    }
    for(final r in List<Map<String,dynamic>>.from(results[1] as List)){
      rows.add({'id':r['id'],'type':'Cicilan','amount':r['amount']??0,
        'method':r['method']??'-','created_at':r['created_at'],
        'order_number':'-','customer_id':r['customer_id']});
    }
    rows.sort((a,b)=>DateTime.parse(b['created_at'].toString()).compareTo(DateTime.parse(a['created_at'].toString())));
    return rows;
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(
    future:records,builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.cloud_off,color:Colors.red,size:40),const Text('Riwayat transaksi belum dapat dimuat.'),
        TextButton.icon(onPressed:()=>setState(()=>records=_load()),icon:const Icon(Icons.refresh),label:const Text('Coba lagi')),
      ])));
      final rows=snap.data??[];
      if(rows.isEmpty)return const Center(child:Text('Belum ada transaksi yang lunas dan terverifikasi.'));
      num total=0;for(final r in rows){total+=(r['amount'] as num?)??0;}
      return RefreshIndicator(onRefresh:()async{setState(()=>records=_load());await records;},child:ListView(padding:const EdgeInsets.all(14),children:[
        Card(child:ListTile(leading:const Icon(Icons.account_balance_wallet,color:Color(0xFF145DA0)),
          title:const Text('Total transaksi terverifikasi'),subtitle:Text('${rows.length} transaksi'),
          trailing:Text(money(total),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF145DA0))))),
        const Padding(padding:EdgeInsets.fromLTRB(4,12,4,6),child:Text('Riwayat pembayaran lunas',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),
        ...rows.map((r){
          final date=DateTime.parse(r['created_at'].toString()).toLocal();
          return Card(child:ListTile(
            leading:CircleAvatar(backgroundColor:const Color(0xFFE8F3FF),child:Icon(r['type']=='Uang Muka'?Icons.payments_outlined:Icons.receipt_long_outlined,color:const Color(0xFF145DA0))),
            title:Text('${r['type']} • ${money(r['amount'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
            subtitle:Text('Metode: ${r['method']}\nNo. Pesanan: ${r['order_number']}\n${DateFormat('dd/MM/yyyy HH:mm').format(date)}'),
            isThreeLine:true,trailing:const Icon(Icons.check_circle,color:Colors.green),
          ));
        }),
      ]));
    });
}


const String _ahmadPortraitBase64 = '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';

class CompanyProfilePage extends StatelessWidget {
  const CompanyProfilePage({super.key});

  Widget _section(String title, String body, IconData icon) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: const Color(0xFF145DA0)), const SizedBox(width: 9),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF073D79))))]),
        const SizedBox(height: 9),
        Text(body, style: const TextStyle(fontSize: 13, height: 1.55, color: Color(0xFF34445A))),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Card(clipBehavior: Clip.antiAlias, child: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF073D79), Color(0xFF1679C8), Color(0xFF52A9E8)])),
        child: Column(children: [
          const SizedBox(height: 22),
          const KreditKuLogo(size: 70),
          const SizedBox(height: 12),
          const Text('PT KREDITKU INDO DIGITAL', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: .5)),
          const SizedBox(height: 5),
          const Text('Company Profile', style: TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 20),
          Container(width: double.infinity, color: Colors.white,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(children: [
              ClipRRect(borderRadius: BorderRadius.circular(18),
                child: Image.memory(base64Decode(_ahmadPortraitBase64), height: 250, width: 190, fit: BoxFit.cover)),
              const SizedBox(height: 13),
              const Text('AHMAD RIDWANSYAH', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF073D79))),
              const SizedBox(height: 4),
              const Text('Pemilik Usaha', style: TextStyle(fontSize: 14, color: Color(0xFF1685B9), fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('PT Kreditku Indo Digital', style: TextStyle(color: Colors.black54)),
            ]),
          ),
        ]),
      )),
      const SizedBox(height: 14),
      _section('Tentang Perusahaan',
        'PT Kreditku Indo Digital berfokus pada layanan penjualan smartphone dan kemudahan pembelian perangkat melalui skema pembayaran cicilan yang dikelola perusahaan. KreditKu hadir untuk membantu pelanggan memperoleh smartphone impian dengan proses pengajuan dan informasi pembayaran yang lebih praktis.',
        Icons.apartment_outlined),
      _section('Visi',
        'Menjadi perusahaan penyedia solusi pembelian smartphone yang terpercaya, mudah diakses, dan mengutamakan pelayanan serta transparansi kepada pelanggan.',
        Icons.visibility_outlined),
      _section('Misi',
        '• Menyediakan pilihan smartphone dari berbagai merek.\n• Memberikan informasi uang muka, tenor, dan cicilan secara jelas.\n• Menjalankan proses pengajuan dan verifikasi secara tertib.\n• Memberikan pelayanan pelanggan yang responsif dan profesional.',
        Icons.flag_outlined),
      _section('Bidang Usaha dan Layanan',
        'Penjualan berbagai merek smartphone, layanan pengajuan pembelian secara cicilan, pengelolaan uang muka dan pembayaran angsuran, serta dukungan layanan pelanggan.',
        Icons.phone_android_outlined),
      _section('Komitmen Pelayanan',
        'KreditKu berkomitmen menyampaikan rincian harga, uang muka, tenor, bunga, jadwal pembayaran, dan ketentuan transaksi sebelum pelanggan menyetujui pembelian.',
        Icons.verified_user_outlined),
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text(
        'Catatan: Alamat kantor, nomor telepon resmi, email perusahaan, dan data legalitas dapat ditambahkan setelah data resminya diberikan.',
        style: TextStyle(fontSize: 12, color: Colors.black54, height: 1.45)))),
    ],
  );
}

class KreditKuLogo extends StatelessWidget {
  final double size;
  final bool showText;
  const KreditKuLogo({super.key,this.size=64,this.showText=true});
  @override
  Widget build(BuildContext context)=>Column(mainAxisSize:MainAxisSize.min,children:[
    Container(width:size,height:size,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(size*0.24),boxShadow:[BoxShadow(color:const Color(0xFF145DA0).withOpacity(0.13),blurRadius:size*0.14,offset:Offset(0,size*0.05))]),padding:EdgeInsets.all(size*0.13),child:CustomPaint(painter:KreditKuMarkPainter())),
    if(showText) Padding(padding:const EdgeInsets.only(top:6),child:Text('kreditku',style:TextStyle(fontSize:size*0.23,fontWeight:FontWeight.w800,color:const Color(0xFF073D79),letterSpacing:0.1))),
  ]);
}

class KreditKuMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas,Size size) {
    final sx=size.width/100, sy=size.height/100;
    canvas.save(); canvas.scale(sx,sy);
    final cyan=Paint()..color=const Color(0xFF08B7E8);
    final blue=Paint()..color=const Color(0xFF0796D2);
    final navy=Paint()..color=const Color(0xFF07518F);
    final top=Path()..moveTo(8,42)..lineTo(47,3)..lineTo(94,3)..lineTo(27,70)..close();
    final mid=Path()..moveTo(43,57)..lineTo(65,35)..lineTo(94,35)..lineTo(57,72)..close();
    final lower=Path()..moveTo(43,57)..lineTo(57,72)..lineTo(94,98)..lineTo(62,98)..lineTo(29,68)..close();
    canvas.drawPath(top,cyan); canvas.drawPath(mid,blue); canvas.drawPath(lower,navy);
    canvas.restore();
  }
  @override bool shouldRepaint(covariant KreditKuMarkPainter oldDelegate)=>false;
}

class PromoBanner extends StatefulWidget {
  const PromoBanner({super.key});
  @override State<PromoBanner> createState()=>_PromoBannerState();
}
class _PromoBannerState extends State<PromoBanner> {
  final PageController controller=PageController();
  Timer? timer;
  int page=0;
  @override void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:4),(_){
      if(!mounted||!controller.hasClients)return;
      page=(page+1)%5;
      controller.animateToPage(page,duration:const Duration(milliseconds:450),curve:Curves.easeInOut);
    });
  }
  @override void dispose(){timer?.cancel();controller.dispose();super.dispose();}
  Widget _paymentBadge(IconData icon,String label)=>Container(
    width:60,height:52,padding:const EdgeInsets.symmetric(vertical:5),
    decoration:BoxDecoration(color:Colors.white.withOpacity(.96),borderRadius:BorderRadius.circular(11),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.12),blurRadius:7,offset:const Offset(0,3))]),
    child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon,color:const Color(0xFF145DA0),size:22),
      const SizedBox(height:2),
      Text(label,style:const TextStyle(color:Color(0xFF12345A),fontSize:8,fontWeight:FontWeight.w900)),
    ]),
  );
  Widget _pill(String label)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
    decoration:BoxDecoration(color:Colors.white.withOpacity(.16),borderRadius:BorderRadius.circular(9),border:Border.all(color:Colors.white38)),
    child:Text(label,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:11,letterSpacing:.3)));
  Widget _slide({required String eyebrow,required String title,required String detail,required IconData icon,required String imageUrl,required List<String> marks}){
    return Container(
      margin:const EdgeInsets.symmetric(horizontal:2,vertical:2),
      decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF073B83),Color(0xFF1478C9),Color(0xFF0C4B9A)],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(20),boxShadow:[BoxShadow(color:const Color(0xFF145DA0).withOpacity(.18),blurRadius:14,offset:const Offset(0,6))]),
      child:ClipRRect(borderRadius:BorderRadius.circular(20),child:Stack(children:[
        if(imageUrl.isNotEmpty)
          Positioned.fill(child:Image.network(imageUrl,fit:BoxFit.cover,loadingBuilder:(context,child,progress)=>progress==null?child:Container(color:const Color(0xFF0B4FA8),child:const Center(child:CircularProgressIndicator(color:Colors.white,strokeWidth:2))),errorBuilder:(c,e,s)=>Container(color:const Color(0xFF0B4FA8)))),
        if(imageUrl.isEmpty)
          Positioned.fill(child:Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFF073B83),Color(0xFF1478C9),Color(0xFF0C4B9A)],begin:Alignment.topLeft,end:Alignment.bottomRight)))),
        if(imageUrl.isEmpty)
          Positioned(right:12,top:18,bottom:18,child:SizedBox(width:132,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              _paymentBadge(Icons.account_balance,'BANK'),
              const SizedBox(width:7),
              _paymentBadge(Icons.qr_code_2,'QRIS'),
            ]),
            const SizedBox(height:8),
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              _paymentBadge(Icons.account_balance_wallet,'E-WALLET'),
              const SizedBox(width:7),
              _paymentBadge(Icons.credit_card,'KARTU'),
            ]),
            const SizedBox(height:7),
            const Text('PILIH YANG NYAMAN',textAlign:TextAlign.center,style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:9,letterSpacing:.6)),
          ]))),
        Positioned.fill(child:Container(color:Colors.black.withOpacity(.56))),
        Positioned(right:-22,top:-28,child:Icon(icon,size:180,color:Colors.white.withOpacity(.10))),
        Positioned(right:10,bottom:-22,child:Icon(Icons.verified_user,size:110,color:const Color(0xFFFFC247).withOpacity(.15))),
        Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(eyebrow.toUpperCase(),style:const TextStyle(color:Color(0xFFFFD36A),fontWeight:FontWeight.bold,fontSize:11,letterSpacing:1)),
          const SizedBox(height:8),
          Text(title,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:19,height:1.18)),
          const SizedBox(height:6),
          Text(detail,style:const TextStyle(color:Colors.white,fontSize:12,height:1.25)),
          const Spacer(),
          Wrap(spacing:6,runSpacing:6,children:marks.map(_pill).toList()),
        ])),
      ])),
    );
  }
  @override Widget build(BuildContext context)=>Column(children:[
    SizedBox(height:184,child:PageView(controller:controller,onPageChanged:(v)=>setState(()=>page=v),children:[
      _slide(eyebrow:'KreditKu',title:'Smartphone impian lebih dekat',detail:'Pilih handphone favorit dan lihat simulasi cicilan langsung dari aplikasi.',icon:Icons.shield_moon,imageUrl:'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?auto=format&fit=crop&w=1200&q=85',marks:['Pilihan HP','Proses terarah']),
      _slide(eyebrow:'Katalog handphone',title:'Temukan smartphone yang cocok',detail:'Jelajahi pilihan produk dan periksa harga serta rincian cicilan dengan jelas.',icon:Icons.verified,imageUrl:'https://images.unsplash.com/photo-1511707171634-5f897ff02aa9?auto=format&fit=crop&w=1200&q=85',marks:['Beragam pilihan','Info produk']),
      _slide(eyebrow:'Pembayaran praktis',title:'Bayar jadi lebih gampang!',detail:'Transfer bank, QRIS, Virtual Account, atau dompet digital. Pilih metode yang tersedia di KreditKu, lalu ikuti petunjuk pembayarannya.',icon:Icons.account_balance,imageUrl:'',marks:['Praktis & fleksibel','Metode sesuai pilihan Admin']),
      _slide(eyebrow:'Pesanan KreditKu',title:'Pesanan diproses dengan tertib',detail:'Pantau status pengajuan, pembayaran uang muka, dan pengiriman dari aplikasi.',icon:Icons.local_shipping,imageUrl:'https://images.unsplash.com/photo-1523275335684-37898b6baf30?auto=format&fit=crop&w=1200&q=85',marks:['Status pesanan','Info pengiriman']),
      _slide(eyebrow:'KreditKu',title:'Saatnya upgrade smartphone',detail:'Pilih produk yang Anda butuhkan dan ajukan cicilan sesuai ketentuan yang tersedia.',icon:Icons.phone_android,imageUrl:'https://images.unsplash.com/photo-1510557880182-3d4d3cba35a5?auto=format&fit=crop&w=1200&q=85',marks:['Pilih produk','Simulasi cicilan']),
    ])),
    const SizedBox(height:8),
    Row(mainAxisAlignment:MainAxisAlignment.center,children:List.generate(5,(i)=>AnimatedContainer(duration:const Duration(milliseconds:220),margin:const EdgeInsets.symmetric(horizontal:3),width:page==i?18:7,height:7,decoration:BoxDecoration(color:page==i?const Color(0xFF145DA0):Colors.blueGrey.shade200,borderRadius:BorderRadius.circular(8))))),
  ]);
}

Widget brandedBackground(Widget child)=>Stack(children:[
  Positioned.fill(child:Center(child:IgnorePointer(child:Opacity(opacity:0.07,child:const KreditKuLogo(size:205))))),
  Positioned.fill(child:child),
]);

String money(dynamic value) => NumberFormat.currency(locale:'id_ID',symbol:'Rp ',decimalDigits:0).format((value as num?) ?? 0);
