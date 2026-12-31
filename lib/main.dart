import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GainFamilyApp());
}

class GainFamilyApp extends StatelessWidget {
  const GainFamilyApp({super.key});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF101B35);
    const gold = Color(0xFFF2BD55);
    return MaterialApp(
      title: 'Gain Family',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF4F6FA),
        colorScheme: ColorScheme.fromSeed(
          seedColor: navy,
          primary: navy,
          secondary: gold,
          surface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
      ),
      home: const GainHomePage(),
    );
  }
}

class GainHomePage extends StatefulWidget {
  const GainHomePage({super.key});

  @override
  State<GainHomePage> createState() => _GainHomePageState();
}

class _GainHomePageState extends State<GainHomePage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const _SignalsPage(),
      const _HistoryPage(),
      const _AccountPage(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            _BrandMark(),
            SizedBox(width: 11),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GAIN FAMILY',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
                Text('FOREX SIGNALS',
                    style: TextStyle(fontSize: 9, letterSpacing: 2, color: Color(0xFFD5DCEB))),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifikasi',
            onPressed: () => _showInfo(context, 'Notifikasi akan aktif setelah server sinyal terhubung.'),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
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
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(
            colors: [Color(0xFFF7D98C), Color(0xFFE6A936)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Icon(Icons.candlestick_chart_rounded, color: Color(0xFF17213A), size: 24),
      );
}

class _SignalsPage extends StatelessWidget {
  const _SignalsPage();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              colors: [Color(0xFF101B35), Color(0xFF24385F)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('PUSAT SINYAL', style: TextStyle(color: Color(0xFFF2BD55), fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 11)),
              SizedBox(height: 12),
              Text('XAUUSD', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
              SizedBox(height: 5),
              Text('Gold / US Dollar', style: TextStyle(color: Color(0xFFD5DCEB))),
              SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.cloud_off_rounded, color: Color(0xFFF2BD55), size: 17),
                  SizedBox(width: 7),
                  Text('Server belum terhubung', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Row(
          children: [
            Expanded(child: _InfoTile(label: 'BROKER', value: 'Exness')),
            SizedBox(width: 10),
            Expanded(child: _InfoTile(label: 'METODE', value: 'BBMA Oma Ally')),
          ],
        ),
        const SizedBox(height: 22),
        const Text('Sinyal terbaru', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE4E8F0))),
          child: const Column(
            children: [
              Icon(Icons.sensors_off_rounded, size: 38, color: Color(0xFF9AA5B8)),
              SizedBox(height: 12),
              Text('Belum ada sinyal aktif', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              SizedBox(height: 6),
              Text(
                'Sinyal akan tampil otomatis setelah koneksi data harga Exness dan mesin analisis cloud diaktifkan. Aplikasi tidak menampilkan sinyal contoh atau harga simulasi.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF6D778A), height: 1.45, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text('Timeframe analisis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        const Row(
          children: [
            Expanded(child: _TimeframeChip(value: 'H4', description: 'Arah utama')),
            SizedBox(width: 8),
            Expanded(child: _TimeframeChip(value: 'H1', description: 'Konfirmasi')),
            SizedBox(width: 8),
            Expanded(child: _TimeframeChip(value: 'M15', description: 'Area entry')),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Informasi: sinyal merupakan informasi analisis pasar, bukan jaminan keuntungan. Selalu gunakan manajemen risiko.',
          style: TextStyle(color: Color(0xFF7A8495), fontSize: 11, height: 1.45),
        ),
      ],
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;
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
  final String value;
  final String description;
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

class _HistoryPage extends StatelessWidget {
  const _HistoryPage();

  @override
  Widget build(BuildContext context) => const _EmptySection(
        icon: Icons.history_rounded,
        title: 'Riwayat sinyal',
        message: 'Riwayat BUY, SELL, TP, SL, dan sinyal yang ditutup akan muncul setelah server Gain Family aktif.',
      );
}

class _AccountPage extends StatelessWidget {
  const _AccountPage();

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Akun Gain Family', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF17213A))),
          const SizedBox(height: 14),
          _AccountRow(icon: Icons.verified_user_outlined, title: 'Status keanggotaan', value: 'Belum diverifikasi'),
          _AccountRow(icon: Icons.link_rounded, title: 'Afiliasi Exness', value: 'Pemeriksaan server belum aktif'),
          _AccountRow(icon: Icons.account_balance_wallet_outlined, title: 'Saldo trading minimum', value: 'USD 10'),
          _AccountRow(icon: Icons.workspace_premium_outlined, title: 'Langganan', value: 'Belum diaktifkan'),
          const SizedBox(height: 14),
          const Text(
            'Pemeriksaan IB, saldo akun trading, masa uji coba 7 hari, dan langganan akan dilakukan di server. Jangan masukkan password trading Exness ke aplikasi ini.',
            style: TextStyle(color: Color(0xFF6D778A), fontSize: 12, height: 1.5),
          ),
        ],
      );
}

class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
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

class _EmptySection extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const _EmptySection({required this.icon, required this.title, required this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: const Color(0xFF9AA5B8)),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 7),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF6D778A), height: 1.45)),
          ]),
        ),
      );
}

void _showInfo(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
