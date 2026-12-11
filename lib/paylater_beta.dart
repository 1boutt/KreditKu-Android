import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PayLaterMerchantDirectory extends StatelessWidget {
  const PayLaterMerchantDirectory({super.key});
  static final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  static const _merchants = <_Merchant>[
    _Merchant('Erafone', 'ERA', Color(0xFFD32F2F), 'Katalog demo perangkat dari pilihan Erafone.'),
    _Merchant('Erablue', 'EB', Color(0xFF1976D2), 'Katalog demo perangkat dari pilihan Erablue.'),
    _Merchant('Topsell', 'TOP', Color(0xFFE53935), 'Katalog demo perangkat dari pilihan Topsell.'),
    _Merchant('Sentraponsel', 'SP', Color(0xFF1565C0), 'Katalog demo perangkat dari pilihan Sentraponsel.'),
    _Merchant('Xiaomi Online Store', 'mi', Color(0xFFFF6900), 'Katalog demo perangkat Xiaomi.'),
  ];
  static const _catalog = <_DemoProduct>[
    _DemoProduct('iPhone 15 128GB', 'Erafone', 12999000),
    _DemoProduct('Samsung Galaxy A56 5G', 'Erafone', 5999000),
    _DemoProduct('Samsung Galaxy S25 FE', 'Erablue', 8999000),
    _DemoProduct('iPhone 16 128GB', 'Erablue', 14999000),
    _DemoProduct('Redmi Note 14 Pro 5G', 'Topsell', 4499000),
    _DemoProduct('POCO X7 Pro', 'Topsell', 4999000),
    _DemoProduct('Vivo V50', 'Sentraponsel', 6499000),
    _DemoProduct('OPPO Reno13 5G', 'Sentraponsel', 7999000),
    _DemoProduct('Xiaomi 15', 'Xiaomi Online Store', 11999000),
    _DemoProduct('Redmi 14C', 'Xiaomi Online Store', 1699000),
  ];

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFF4F7FB),
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [Color(0xFF082B55), Color(0xFF087E9B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('PAYLATER PARTNER', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
          SizedBox(height: 8),
          Text('Pilih merchant favorit Anda', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          SizedBox(height: 6),
          Text('Jelajahi katalog demo dan hitung simulasi cicilan sebelum mengajukan.', style: TextStyle(color: Colors.white, height: 1.4)),
        ]),
      ),
      const SizedBox(height: 14),
      FutureBuilder<Map<String, dynamic>?>(
        future: Supabase.instance.client.from('paylater_accounts')
          .select('credit_limit,used_limit,status')
          .eq('customer_id', Supabase.instance.client.auth.currentUser!.id)
          .maybeSingle(),
        builder: (context, snapshot) {
          final row = snapshot.data;
          final limit = (row?['credit_limit'] as num?)?.toDouble() ?? 0;
          final used = (row?['used_limit'] as num?)?.toDouble() ?? 0;
          final available = limit - used;
          final active = (row?['status'] ?? 'active') == 'active';
          return Card(child: ListTile(
            leading: const CircleAvatar(backgroundColor: Color(0xFFE8F1FA),
              child: Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF145DA0))),
            title: const Text('Limit PayLater'),
            subtitle: Text(snapshot.connectionState != ConnectionState.done
              ? 'Memuat limit Anda...'
              : snapshot.hasError ? 'Limit belum dapat dimuat.'
              : row == null ? 'Limit akan ditetapkan Admin setelah persetujuan.'
              : 'Limit: ${_money.format(limit)} • Terpakai: ${_money.format(used)}'),
            trailing: Text(snapshot.connectionState != ConnectionState.done ? '...' :
              row == null ? 'Menunggu' : !active ? 'Ditangguhkan' : _money.format(available < 0 ? 0 : available),
              style: TextStyle(fontSize: 10, color: row == null ? Colors.orange : !active ? Colors.red : Colors.green,
                fontWeight: FontWeight.w700)),
          ));
        },
      ),
      const SizedBox(height: 10),
      const Text('Daftar Merchant', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      ..._merchants.map((merchant) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _MerchantDemoStore(
            merchant: merchant, products: _catalog.where((p) => p.merchant == merchant.name).toList(),
          ))),
          child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
            Container(width: 52, height: 52, decoration: BoxDecoration(color: merchant.color, borderRadius: BorderRadius.circular(15)),
              alignment: Alignment.center, child: Text(merchant.mark, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15))),
            const SizedBox(width: 13),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(merchant.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 3),
              Text(merchant.description, style: const TextStyle(color: Colors.black54, fontSize: 12)),
              const SizedBox(height: 5),
              const Text('Katalog simulasi • Bukan stok live', style: TextStyle(color: Colors.deepOrange, fontSize: 10, fontWeight: FontWeight.w700)),
            ])),
            const Icon(Icons.chevron_right),
          ])),
        ),
      )),
      const SizedBox(height: 8),
      const Text('Catatan: harga, ketersediaan stok, checkout merchant, dan pengiriman belum terhubung ke sistem resmi mitra. Informasi pada katalog ini hanya contoh untuk uji tampilan.',
        style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4)),
    ]),
  );
}

class _MerchantDemoStore extends StatelessWidget {
  final _Merchant merchant;
  final List<_DemoProduct> products;
  const _MerchantDemoStore({required this.merchant, required this.products});
  static final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FB),
    appBar: AppBar(title: Text(merchant.name)),
    body: ListView(padding: const EdgeInsets.all(14), children: [
      Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: merchant.color, borderRadius: BorderRadius.circular(18)),
        child: Text('${merchant.name}\nKatalog PayLater (Demo)', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, height: 1.5))),
      const SizedBox(height: 10),
      const Text('Harga contoh untuk simulasi. Konfirmasi harga dan stok langsung kepada merchant sebelum transaksi.',
        style: TextStyle(color: Colors.deepOrange, fontSize: 12)),
      const SizedBox(height: 10),
      if (products.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('Katalog demo merchant ini sedang disiapkan.'))),
      ...products.map((product) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          contentPadding: const EdgeInsets.all(12),
          leading: Container(width: 54, height: 60, decoration: BoxDecoration(color: const Color(0xFFEAF1F8), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.phone_iphone, size: 30, color: Color(0xFF145DA0))),
          title: Text(product.name, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Padding(padding: const EdgeInsets.only(top: 5), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_money.format(product.price)),
            const Text('Harga demo • Stok belum diverifikasi', style: TextStyle(fontSize: 10, color: Colors.deepOrange)),
          ])),
          trailing: FilledButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _PayLaterSimulator(product: product))), child: const Text('Simulasi')),
        ),
      )),
    ]),
  );
}

class _PayLaterSimulator extends StatefulWidget {
  final _DemoProduct product;
  const _PayLaterSimulator({required this.product});
  @override State<_PayLaterSimulator> createState() => _PayLaterSimulatorState();
}

class _PayLaterSimulatorState extends State<_PayLaterSimulator> {
  int tenor = 3;
  static final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  @override
  Widget build(BuildContext context) {
    final price = widget.product.price;
    final dp = (price * .25).round();
    final principal = price - dp;
    final monthlyInterest = (principal * .035).round();
    final monthlyPrincipal = (principal / tenor).round();
    final monthlyPayment = monthlyPrincipal + monthlyInterest;
    final totalInstallment = monthlyPayment * tenor;
    final total = dp + totalInstallment;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(title: const Text('Simulasi PayLater')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Produk pilihan (Demo)', style: TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 5),
          Text(widget.product.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          const SizedBox(height: 8),
          _line('Harga contoh', _money.format(price)),
          _line('Uang muka 25%', _money.format(dp)),
          _line('Pokok PayLater 75%', _money.format(principal)),
        ]))),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Pilih tenor', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [3, 6, 9, 12].map((n) => ChoiceChip(label: Text('$n bulan'), selected: tenor == n, onSelected: (_) => setState(() => tenor = n))).toList()),
          const Divider(height: 24),
          _line('Bunga flat per bulan (3,5%)', _money.format(monthlyInterest)),
          _line('Angsuran pokok per bulan', _money.format(monthlyPrincipal)),
          _line('Estimasi cicilan per bulan', _money.format(monthlyPayment), bold: true),
          _line('Total cicilan', _money.format(totalInstallment)),
          _line('Total termasuk uang muka', _money.format(total), bold: true),
        ]))),
        const SizedBox(height: 10),
        const Card(color: Color(0xFFFFF4E5), child: Padding(padding: EdgeInsets.all(14), child: Text(
          'Ini hanya simulasi. Limit PayLater, persetujuan kredit, harga final, dan transaksi belum aktif. Pembayaran DP melalui Tipzy baru dapat dilakukan setelah pesanan dan limit disetujui melalui sistem Admin.',
          style: TextStyle(fontSize: 12, height: 1.45),
        ))),
      ]),
    );
  }
  Widget _line(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.normal))),
      Text(value, textAlign: TextAlign.end, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
    ]),
  );
}

class _Merchant {
  final String name, mark, description;
  final Color color;
  const _Merchant(this.name, this.mark, this.color, this.description);
}
class _DemoProduct {
  final String name, merchant;
  final int price;
  const _DemoProduct(this.name, this.merchant, this.price);
}
