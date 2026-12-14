import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef MerchantProductAction = Future<void> Function(Map<String, dynamic> product, String merchantName);
typedef MerchantOrderPaymentAction = Future<void> Function(BuildContext routeContext, String orderId);
typedef MerchantCreditAction = Future<void> Function(String merchantName);
typedef MerchantRefundAction = Future<bool> Function(String merchantName, String orderType, String orderId, String orderNumber);

class PayLaterMerchantDirectory extends StatelessWidget {
  final MerchantProductAction onOpenProduct;
  final MerchantOrderPaymentAction onPayCashOrder;
  final MerchantCreditAction onOpenCreditOrders;
  final MerchantRefundAction onRefundOrder;
  const PayLaterMerchantDirectory({super.key, required this.onOpenProduct, required this.onPayCashOrder, required this.onOpenCreditOrders, required this.onRefundOrder});
  static const _merchants = <_Merchant>[
    _Merchant('Erafone', 'ERA', Color(0xFFD32F2F), 'Pilihan smartphone favorit dengan pembayaran MyPay PayLater.'),
    _Merchant('Erablue', 'EB', Color(0xFF1976D2), 'Semua katalog produk MyPay tersedia di sini.'),
    _Merchant('Topsell', 'TOP', Color(0xFFE53935), 'Semua katalog produk MyPay tersedia di sini.'),
    _Merchant('Sentraponsel', 'SP', Color(0xFF1565C0), 'Semua katalog produk MyPay tersedia di sini.'),
    _Merchant('Xiaomi Online Store', 'mi', Color(0xFFFF6900), 'Temukan Xiaomi, Redmi, dan POCO, lalu bayar dengan MyPay PayLater.'),
  ];
  Future<List<Map<String, dynamic>>> _loadProducts() async {
    final db = Supabase.instance.client;
    final products = List<Map<String, dynamic>>.from(
      await db.from('products').select().eq('is_active', true).order('brand').order('model'));
    final orders = await db.from('cash_purchase_orders')
      .select('product_id')
      .inFilter('payment_status', ['paid', 'verified', 'completed', 'dp_paid']);
    final soldCounts = <String, int>{};
    for (final row in orders) {
      final id = (row['product_id'] ?? '').toString();
      if (id.isNotEmpty) soldCounts[id] = (soldCounts[id] ?? 0) + 1;
    }
    return products.map((p) => {...p, '_sold_count': soldCounts[(p['id'] ?? '').toString()] ?? 0}).toList();
  }
  static List<Map<String, dynamic>> _merchantProducts(String merchant, List<Map<String, dynamic>> all) {
    if (merchant == 'Xiaomi Online Store') {
      const allowed = {'XIAOMI', 'REDMI', 'POCO'};
      return all.where((p) => allowed.contains((p['brand'] ?? '').toString().toUpperCase())).toList();
    }
    final shuffled = List<Map<String, dynamic>>.from(all);
    shuffled.shuffle(math.Random());
    return shuffled;
  }
  @override Widget build(BuildContext context) => Container(
    color: const Color(0xFFF4F7FB),
    child: FutureBuilder<List<Map<String, dynamic>>>(future: _loadProducts(), builder: (context, snapshot) {
      final products = snapshot.data ?? [];
      final money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [Color(0xFF082B55), Color(0xFF087E9B)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('MYPAY • PARTNER STORE', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
            SizedBox(height: 8), Text('Belanja HP impianmu, bayar nanti dengan MyPay', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            SizedBox(height: 6), Text('Belanja sekarang, bayar dengan MyPay PayLater. Pilih HP impianmu dan nikmati cicilan praktis bersama MyPay.', style: TextStyle(color: Colors.white, height: 1.4)),
          ])),
        const SizedBox(height: 14),
        FutureBuilder<List<dynamic>>(future: Future.wait([
          Supabase.instance.client.from('paylater_accounts').select('credit_limit,used_limit,status')
            .eq('customer_id', Supabase.instance.client.auth.currentUser!.id).maybeSingle(),
          Supabase.instance.client.from('customer_verifications').select('status')
            .eq('customer_id', Supabase.instance.client.auth.currentUser!.id).maybeSingle(),
        ]),
          builder: (context, accountSnap) {
            final row = accountSnap.data == null ? null : accountSnap.data![0] as Map<String, dynamic>?;
            final verification = accountSnap.data == null ? null : accountSnap.data![1] as Map<String, dynamic>?;
            final approved = verification?['status'] == 'approved';
            final limit = approved ? ((row?['credit_limit'] as num?)?.toDouble() ?? 0) : 0.0;
            final used = approved ? ((row?['used_limit'] as num?)?.toDouble() ?? 0) : 0.0;
            final available = (limit - used).clamp(0, double.infinity);
            final active = approved && (row?['status'] ?? 'active') == 'active';
            return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('LIMIT PAYLATER ANDA', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF145DA0), fontSize: 12)),
              const SizedBox(height: 5),
              Text(accountSnap.connectionState != ConnectionState.done ? 'Memuat limit...' : money.format(available),
                style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF102A4C))),
              const SizedBox(height: 4),
              Text(!approved ? 'Limit awal Rp 0. Admin akan menetapkan limit setelah data disetujui.' : 'Total ${money.format(limit)} • Terpakai ${money.format(used)}',
                style: const TextStyle(fontSize: 11, color: Colors.black54)),
              if (approved && !active) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Akun PayLater sedang ditangguhkan.', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700))),
            ])));
          }),
        const SizedBox(height: 12),
        Row(children: [const Expanded(child: Text('Beli Online Handphone impian mu di sini dan bayar dengan mypay', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          if (snapshot.connectionState == ConnectionState.waiting) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))]),
        const SizedBox(height: 8),
        if (snapshot.hasError) const Card(child: ListTile(leading: Icon(Icons.cloud_off, color: Colors.red), title: Text('Katalog belum dapat dimuat'), subtitle: Text('Periksa koneksi internet lalu muat ulang.'))),
        ..._merchants.map((merchant) {
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () async {
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (dialogContext) => AlertDialog(
                    content: Row(children: [
                      const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
                      const SizedBox(width: 16),
                      Expanded(child: Text('Tunggu, Anda sedang di alihkan ke halaman ${merchant.name}')),
                    ]),
                  ),
                );
                await Future<void>.delayed(const Duration(seconds: 4));
                if (!context.mounted) return;
                Navigator.of(context, rootNavigator: true).pop();
                await Navigator.push(context, MaterialPageRoute(builder: (_) => _MerchantDemoStore(
                  merchant: merchant,
                  products: _merchantProducts(merchant.name, products),
                  onOpenProduct: onOpenProduct,
                  onPayCashOrder: onPayCashOrder,
                  onOpenCreditOrders: onOpenCreditOrders,
                  onRefundOrder: onRefundOrder,
                )));
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Container(
                    width: 52, height: 52, padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: merchant.color.withValues(alpha: .18))),
                    alignment: Alignment.center,
                    child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(
                      merchant.logoUrl, width: 44, height: 44, fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Text(merchant.mark, style: TextStyle(color: merchant.color, fontWeight: FontWeight.w900)))),
                  ),
                  const SizedBox(width: 13),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(merchant.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 3),
                    Text(merchant.description, style: const TextStyle(color: Colors.black54, fontSize: 12)),
                    const SizedBox(height: 5),
                    
                  ])),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        const Text('Belanja sekarang, bayar dengan MyPay PayLater. Harga dan ketersediaan stok di atas mengikuti data katalog mitra yang tersimpan di MyPay.',
          style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4)),
      ]);
    }),
  );
}

class _MerchantDemoStore extends StatefulWidget {
  final _Merchant merchant;
  final List<Map<String, dynamic>> products;
  final MerchantProductAction onOpenProduct;
  final MerchantOrderPaymentAction onPayCashOrder;
  final MerchantCreditAction onOpenCreditOrders;
  final MerchantRefundAction onRefundOrder;
  const _MerchantDemoStore({required this.merchant, required this.products, required this.onOpenProduct, required this.onPayCashOrder, required this.onOpenCreditOrders, required this.onRefundOrder});
  @override State<_MerchantDemoStore> createState() => _MerchantDemoStoreState();
}
class _MerchantDemoStoreState extends State<_MerchantDemoStore> with WidgetsBindingObserver {
  late Future<List<Map<String, dynamic>>> orders;
  RealtimeChannel? _ordersChannel;
  bool _ordersRefreshInProgress = false;
  String transactionFilter = 'Semua';
  String selectedBrandFilter = 'Semua';
  String transactionQuery = '';
  String transactionTypeFilter = 'Semua';
  int selectedMerchantTab = 0;
  final TextEditingController transactionSearch = TextEditingController();
  static final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  @override void initState() {
    super.initState();
    orders = _loadOrders();
    WidgetsBinding.instance.addObserver(this);
    // No periodic polling: keep the transaction screen stable. Realtime,
    // app resume, and pull-to-refresh update the data without a loading flash.
    final db = Supabase.instance.client;
    final uid = db.auth.currentUser?.id;
    if (uid != null) {
      _ordersChannel = db.channel('merchant-orders-${widget.merchant.name}-$uid')
        ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'cash_purchase_orders',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'customer_id', value: uid),
          callback: (_) { if (mounted) unawaited(_refreshOrders()); })
        ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'credit_applications',          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'customer_id', value: uid),
          callback: (_) { if (mounted) unawaited(_refreshOrders()); })
        ..subscribe();
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (selectedMerchantTab == 2 || selectedMerchantTab == 3)) {
      unawaited(_refreshOrders());
    }
  }

  Future<void> _refreshOrders() async {
    if (!mounted || _ordersRefreshInProgress) return;
    _ordersRefreshInProgress = true;
    try {
      // Fetch in the background; do not replace the FutureBuilder's data with
      // a new pending Future, which would flash a full-screen loader.
      final refreshedRows = await _loadOrders();
      if (mounted) setState(() => orders = Future.value(refreshedRows));
    } catch (error) {
      debugPrint('Merchant transaction refresh failed: $error');
    } finally {
      _ordersRefreshInProgress = false;
    }
  }

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final db = Supabase.instance.client;
    final uid = db.auth.currentUser?.id;
    if (uid == null) return <Map<String, dynamic>>[];

    // Muat masing-masing sumber secara terpisah. Kegagalan satu tabel
    // (misalnya izin/RLS atau variasi skema) tidak boleh mematikan seluruh layar.
    var creditRows = <Map<String, dynamic>>[];
    var cashRows = <Map<String, dynamic>>[];
    Object? creditError;
    Object? cashError;
    try {
      creditRows = List<Map<String, dynamic>>.from(
        await db.from('credit_applications').select('*').eq('customer_id', uid),
      );
    } catch (e) {
      creditError = e;
      debugPrint('Merchant credit orders load failed: $e');
    }
    try {
      cashRows = List<Map<String, dynamic>>.from(
        await db.from('cash_purchase_orders').select('*').eq('customer_id', uid),
      );
    } catch (e) {
      cashError = e;
      debugPrint('Merchant cash orders load failed: $e');
    }
    if (creditError != null && cashError != null) {
      throw StateError('Riwayat pesanan tidak dapat diakses dari kedua sumber data.');
    }

    bool belongsToThisMerchant(Map<String, dynamic> row) {
      final savedName = (row['merchant_name'] ?? '').toString().trim().toLowerCase();
      return savedName == widget.merchant.name.trim().toLowerCase();
    }

    final credit = creditRows
      .where((row) => row['is_archived'] != true && belongsToThisMerchant(row))
      .toList();
    final cash = cashRows.where(belongsToThisMerchant).toList();

    if (credit.isNotEmpty) {
      try {
        final productIds = credit.map((r) => r['product_id'].toString()).toSet().toList();
        final products = List<Map<String, dynamic>>.from(
          await db.from('products').select('id,brand,model').inFilter('id', productIds));
        final byId = {for (final p in products) p['id'].toString(): p};
        for (final row in credit) {
          row['products'] = byId[row['product_id'].toString()];
        }
      } catch (e) {
        debugPrint('Merchant product names load failed: $e');
      }
    }

    final rows = <Map<String, dynamic>>[];
    for (final row in credit) rows.add({...row, '_kind': 'credit'});
    for (final row in cash) rows.add({...row, '_kind': 'cash'});
    rows.sort((a, b) {
      final dateA = DateTime.tryParse((a['created_at'] ?? '').toString()) ?? DateTime(1970);
      final dateB = DateTime.tryParse((b['created_at'] ?? '').toString()) ?? DateTime(1970);
      return dateB.compareTo(dateA);
    });

    if (rows.isNotEmpty) {
      try {
        final ids = rows.map((r) => r['id'].toString()).toList();
        final refunds = List<Map<String, dynamic>>.from(
          await db.from('refund_requests')
            .select('id,order_type,order_id,status')
            .inFilter('order_id', ids)
            .inFilter('order_type', ['cash', 'credit']));
        for (final row in rows) {
          final type = row['_kind'] == 'cash' ? 'cash' : 'credit';
          final found = refunds.where((x) =>
            x['order_type'] == type && x['order_id'].toString() == row['id'].toString()).toList();
          row['refund_request'] = found.isEmpty ? null : found.first;
        }
      } catch (e) {
        debugPrint('Merchant refund list load failed: $e');
      }
    }
    return rows;
  }
  String _productName(Map<String, dynamic> row) => row['_kind'] == 'cash'
    ? '${row['product_brand'] ?? ''} ${row['product_model'] ?? ''}'.trim()
    : '${row['products']?['brand'] ?? ''} ${row['products']?['model'] ?? ''}'.trim();
  String _cleanOrderStatus(dynamic value) => (value ?? '')
      .toString().trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');

  String _fulfillmentLabel(Map<String, dynamic> row) {
    final raw = row['shipping_status'] ?? row['fulfillment_status'] ??
        row['order_status'] ?? '';
    final value = _cleanOrderStatus(raw);
    if (value.contains('selesai') || value.contains('completed') ||
        value.contains('complete') || value.contains('delivered') ||
        value.contains('diterima') || value.contains('received')) {
      return 'Pesanan Selesai';
    }
    if (value.contains('kirim') || value.contains('shipped') ||
        value.contains('shipping') || value.contains('perjalanan') ||
        value.contains('in transit') || value.contains('dalam pengiriman')) {
      return 'Pesanan Dikirim';
    }
    if (value.contains('proses') || value.contains('process') ||
        value.contains('packing') || value.contains('packed') ||
        value.contains('prepar')) {
      return 'Pesanan Diproses';
    }
    return 'Pesanan Diproses';
  }

  String _status(Map<String, dynamic> row) {
    if (row['_kind'] == 'cash') {
      final payment = _cleanOrderStatus(row['payment_status'] ?? 'unpaid');
      final payLater = _cleanOrderStatus(row['purchase_type']) == 'paylater';
      if (payment.contains('cancel')) return 'Dibatalkan';
      // Semua metode pembayaran tetap menunggu sampai gateway/admin
      // mengonfirmasi pembayaran. dp_paid adalah konfirmasi khusus uang muka.
      final confirmedPayment = const ['paid', 'dp paid', 'confirmed', 'success',
        'succeeded', 'settled', 'completed'].contains(payment);
      if (!confirmedPayment) {
        return payLater ? 'Menunggu Pembayaran Uang Muka' : 'Menunggu Pembayaran';
      }
      return _fulfillmentLabel(row);
    }

    final application = _cleanOrderStatus(row['status'] ?? 'submitted');
    if (application == 'rejected') return 'Pengajuan Ditolak';
    if (application.contains('cancel')) return 'Dibatalkan';
    if (application == 'reviewing') return 'Sedang Ditinjau';
    if (application == 'approved') {
      final payment = _cleanOrderStatus(row['payment_status']);
      if (payment.isNotEmpty &&
          !['paid', 'dp paid', 'confirmed', 'success', 'succeeded', 'settled', 'completed'].contains(payment)) {
        return 'Menunggu Pembayaran';
      }
      return _fulfillmentLabel(row);
    }
    return 'Menunggu Persetujuan';
  }

  num _amount(dynamic value) {
    if (value is num) return value;
    return num.tryParse((value ?? '').toString()) ?? 0;
  }

  String _formatMoney(dynamic value) => _money.format(_amount(value));

  int _progressStage(Map<String, dynamic> row) {
    final status = _status(row).toLowerCase();
    if (status.contains('batal') || status.contains('ditolak') ||        status.contains('gagal')) return -1;
    if (status.contains('selesai')) return 3;
    if (status.contains('dikirim')) return 2;
    if (status.contains('diproses')) return 1;
    return 0;
  }

  Widget _orderProgress(Map<String, dynamic> row) {
    final stage = _progressStage(row);
    if (stage < 0) return const SizedBox.shrink();
    const labels = ['Pembayaran', 'Diproses', 'Dikirim', 'Selesai'];
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        children: List.generate(labels.length, (index) => Expanded(
          child: Column(children: [
            Container(
              width: 18, height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: index <= stage ? const Color(0xFF16865B) : const Color(0xFFE0E5EB),
              ),
              child: index < stage ? const Icon(Icons.check, size: 12, color: Colors.white) : null,
            ),
            const SizedBox(height: 4),
            Text(labels[index], textAlign: TextAlign.center,
              style: TextStyle(fontSize: 9, fontWeight: index == stage ? FontWeight.w800 : FontWeight.w500,
                color: index <= stage ? const Color(0xFF16865B) : Colors.black45)),
          ]),
        )),
      ),
    );
  }
  Widget _promoSlides(){
    final promos=_merchantPromos(widget.merchant.name);
    return SizedBox(height:132,child:PageView.builder(
      itemCount:3,
      itemBuilder:(context,index){final p=promos[index];return Padding(padding:const EdgeInsets.only(right:8),child:Material(
        color:widget.merchant.color.withValues(alpha:.10),borderRadius:BorderRadius.circular(16),
        child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(
          gradient:LinearGradient(colors:[widget.merchant.color.withValues(alpha:.10),Colors.white,widget.merchant.color.withValues(alpha:.06)]),
          borderRadius:BorderRadius.circular(16),border:Border.all(color:widget.merchant.color.withValues(alpha:.3))),
          child:Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
              Row(children:[Icon(Icons.local_offer_rounded,color:widget.merchant.color,size:17),const SizedBox(width:6),Text('MYPAY • ${index+1}/3',style:TextStyle(color:widget.merchant.color,fontSize:10,fontWeight:FontWeight.w900))]),
              const SizedBox(height:7),Text(p.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
              const SizedBox(height:4),Text(p.detail,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Colors.black54)),
            ])),
            const SizedBox(width:8),
            Container(width:96,height:104,padding:const EdgeInsets.all(10),
              decoration:BoxDecoration(color:Colors.white.withValues(alpha:.72),borderRadius:BorderRadius.circular(
                widget.merchant.name=='Erafone'?8:widget.merchant.name=='Erablue'?24:widget.merchant.name=='Topsell'?16:12)),
              child:Image.network(widget.merchant.logoUrl,fit:BoxFit.contain,
                errorBuilder:(context,error,stack)=>Icon(Icons.local_offer_rounded,size:52,color:widget.merchant.color))),
          ])),
        ),
      );},
    ));
  }
  Widget _catalogTab() {
    final rawBrands = widget.products.map((p) => (p['brand'] ?? '').toString().trim().toUpperCase())
      .where((v) => v.isNotEmpty).toSet();
    final brandGroups = <String, List<String>>{
      'iPhone': ['APPLE', 'IPHONE'],
      'Samsung': ['SAMSUNG'],
      'Xiaomi': ['XIAOMI', 'REDMI', 'POCO'],
      'Vivo': ['VIVO'],
      'OPPO': ['OPPO'],
      'Realme': ['REALME'],
      'Infinix': ['INFINIX'],
      'Tecno': ['TECNO'],
      'Huawei': ['HUAWEI'],
      'Honor': ['HONOR'],
    };
    final brands = <String>[
      ...brandGroups.keys.where((label) => brandGroups[label]!.any(rawBrands.contains)),
      ...rawBrands.where((brand) => !brandGroups.values.any((group) => group.contains(brand)))
        .map((brand) => brand[0] + brand.substring(1).toLowerCase()),
    ]..sort();
    final selectedCodes = brandGroups[selectedBrandFilter] ??
      (selectedBrandFilter == 'Semua' ? rawBrands.toList() : [selectedBrandFilter.toUpperCase()]);
    final visibleProducts = selectedBrandFilter == 'Semua'
      ? widget.products
      : widget.products.where((p) => selectedCodes.contains((p['brand'] ?? '').toString().trim().toUpperCase())).toList();
    return RefreshIndicator(
      onRefresh: _refreshOrders,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: double.infinity, padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [widget.merchant.color, widget.merchant.color.withValues(alpha: .72)])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${widget.merchant.name} Online Store'.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                const SizedBox(height: 7),
                const Text('Belanja HP impianmu dan bayar dengan MyPay', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                const Text('Belanja sekarang, bayar dengan MyPay PayLater. Pilih produk favoritmu dan lanjutkan dengan proses checkout yang praktis.', style: TextStyle(color: Colors.white, fontSize: 12, height: 1.45)),
              ])),
            const SizedBox(height: 12),
            _promoSlides(),
            const SizedBox(height: 14),
            const Text('Home Produk', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('Pilih merek untuk menyaring produk', style: TextStyle(color: Colors.black54, fontSize: 12)),
            const SizedBox(height: 10),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              'Semua', ...brands
            ].map((brand) => Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(
              label: Text(brand),
              selected: selectedBrandFilter.toUpperCase() == brand.toUpperCase(),
              selectedColor: widget.merchant.color.withValues(alpha: .16),
              labelStyle: TextStyle(fontWeight: FontWeight.w800,
                color: selectedBrandFilter.toUpperCase() == brand.toUpperCase() ? widget.merchant.color : Colors.black54),
              onSelected: (_) => setState(() => selectedBrandFilter = brand),
            ))).toList())),
            const SizedBox(height: 8),
          ]),
        )),
        if (visibleProducts.isEmpty)
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.all(22),
            child: Text(widget.products.isEmpty ? 'Belum ada produk aktif di katalog MyPay.' : 'Belum ada produk untuk merek $selectedBrandFilter.'),
          ))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 0.65),
              delegate: SliverChildBuilderDelegate((context, index) {
                final product = visibleProducts[index];
                final path = (product['image_path'] ?? '').toString();
                final imageUrl = path.isEmpty ? '' : Supabase.instance.client.storage.from('product-images').getPublicUrl(path);
                return Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () async {
                      try {
                        await widget.onOpenProduct(product, widget.merchant.name);
                        if (mounted) unawaited(_refreshOrders());
                      } catch (error) {
                        debugPrint('Merchant product navigation failed: $error');
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Halaman produk belum dapat dibuka. Silakan coba lagi.')));
                      }
                    },
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Container(
                        width: double.infinity, color: Colors.white, padding: const EdgeInsets.all(10),
                        child: imageUrl.isEmpty
                          ? const Icon(Icons.phone_android, size: 72, color: Color(0xFF9AA8B8))
                          : Image.network(imageUrl, fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(Icons.phone_android, size: 72, color: Color(0xFF9AA8B8))),
                      )),
                      Padding(padding: const EdgeInsets.fromLTRB(11, 8, 11, 11),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${product['brand'] ?? ''} ${product['model'] ?? ''}'.trim(),
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.25)),
                          const SizedBox(height: 6),
                          Text(_money.format(product['cash_price'] ?? 0),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: widget.merchant.color)),
                          const SizedBox(height: 4),
                          Row(children: [
                            Expanded(child: Text('Lihat detail', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: widget.merchant.color))),
                            Icon(Icons.arrow_forward, size: 15, color: widget.merchant.color),
                          ]),
                          const SizedBox(height: 3),
                          Text('Terjual (${product['_sold_count'] ?? 0})',
                            style: const TextStyle(fontSize: 10, color: Colors.black54)),
                        ]),
                      ),
                    ]),
                  ),
                );
              }, childCount: visibleProducts.length),
            ),
          ),        const SliverToBoxAdapter(child: Padding(
          padding: EdgeInsets.fromLTRB(14, 0, 14, 16),
          child: Text('Harga dan ketersediaan stok mengikuti data katalog yang tersimpan di MyPay.',
            style: TextStyle(fontSize: 10, color: Colors.black54, height: 1.4)),
        )),
      ]),
    );
  }
  Widget _refundsTab(List<Map<String,dynamic>> rows) {
    final current=rows.where((row) {
      if(row['refund_request'] is Map)return false;
      if(row['_kind']=='cash') {
        final paid=row['purchase_type']=='paylater'?row['payment_status']=='dp_paid':row['payment_status']=='paid';
        return paid && (row['shipping_status']??'Di proses').toString().toLowerCase().contains('proses');
      }
      return row['status']=='approved' && (row['shipping_status']??'Di proses').toString().toLowerCase().contains('proses');
    }).toList();
    return RefreshIndicator(onRefresh:_refreshOrders,
      child:ListView(padding:const EdgeInsets.all(14),children:[
        Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(
          color:widget.merchant.color.withValues(alpha:.08),borderRadius:BorderRadius.circular(16)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('PESANAN SAAT INI',style:TextStyle(fontSize:12,fontWeight:FontWeight.w900,letterSpacing:1)),
            const SizedBox(height:5),const Text('Pilih pesanan yang ingin Anda ajukan refund. Pengajuan akan ditinjau sesuai kebijakan mitra.'),
          ])),
        const SizedBox(height:12),
        if(current.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:42),child:Column(children:[
          Icon(Icons.assignment_return_outlined,size:56,color:Colors.black26),
          SizedBox(height:10),Text('Tidak ada pesanan yang dapat diajukan refund saat ini.',textAlign:TextAlign.center),
        ])),
        ...current.map((row) {
          final type=row['_kind']=='cash'?'cash':'credit';
          return Card(child:ListTile(
            contentPadding:const EdgeInsets.all(12),
            leading:CircleAvatar(backgroundColor:widget.merchant.color.withValues(alpha:.12),child:Icon(Icons.shopping_bag_outlined,color:widget.merchant.color)),
            title:Text(_productName(row).isEmpty?'Produk':_productName(row),style:const TextStyle(fontWeight:FontWeight.w800)),
            subtitle:Text('Pesanan #${row['order_number']??'-'}\nStatus: ${_status(row)}'),
            isThreeLine:true,
            trailing:FilledButton(onPressed:()async{
              final sent=await widget.onRefundOrder(widget.merchant.name,type,row['id'].toString(),(row['order_number']??'-').toString());
              if(sent&&mounted)setState(()=>orders=_loadOrders());
            },child:const Text('Ajukan Refund')),
          ));
        }),
      ]));
  }
  Future<void> _cancelUnpaidCashOrder(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Batalkan pesanan?'),
        content: const Text(
          'Pesanan yang belum dibayar akan dibatalkan. Jika pembayaran sudah terkonfirmasi, pesanan tidak dapat dibatalkan melalui tombol ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) throw StateError('Sesi pengguna tidak tersedia.');
      final changed = await Supabase.instance.client
          .from('cash_purchase_orders')
          .update({
            'payment_status': 'cancelled',
            'shipping_status': 'Dibatalkan pelanggan',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', row['id'].toString())
          .eq('customer_id', uid)
          .inFilter('payment_status', ['unpaid', 'pending', 'failed'])
          .select('id');

      if (!mounted) return;
      if (changed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(
            'Pesanan tidak dapat dibatalkan karena statusnya sudah berubah atau pembayaran telah terkonfirmasi.',
          )),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pesanan berhasil dibatalkan.')),
        );
      }
      await _refreshOrders();
    } catch (error) {
      debugPrint('Cancel merchant order failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(
            'Pesanan belum dapat dibatalkan. Silakan coba kembali.',
          )),
        );
      }
    }
  }

  Widget _transactionsTab(List<Map<String, dynamic>> rows) {
    const filters = ['Semua', 'Menunggu Pembayaran', 'Pesanan Diproses', 'Dikirim', 'Selesai', 'Batal', 'Refund'];
    const fulfillmentFilters = ['Semua', 'Click & PickUp', 'Pengiriman Dari'];
    bool matches(Map<String, dynamic> row) {
      final status = _status(row).toLowerCase();
      switch (transactionFilter) {
        case 'Menunggu Pembayaran': return status.contains('menunggu pembayaran') || status.contains('belum bayar') || status.contains('menunggu uang muka');
        case 'Pesanan Diproses': return status.contains('proses') || status.contains('ditinjau') || status.contains('persetujuan') || status.contains('uang muka');
        case 'Dikirim': return status.contains('kirim') || status.contains('perjalanan');
        case 'Selesai': return status.contains('selesai') || status.contains('diterima');
        case 'Batal': return status.contains('batal') || status.contains('ditolak');
        case 'Refund': return status.contains('pengembalian') || status.contains('refund');
        default: return true;
      }
    }
    final filtered = rows.where((row) {
      if (!matches(row)) return false;
      final q = transactionQuery.trim().toLowerCase();
      if (q.isNotEmpty && !('${row['order_number'] ?? ''} ${_productName(row)}'.toLowerCase().contains(q))) return false;
      if (transactionTypeFilter != 'Semua') {
        final type = (row['fulfillment_type'] ?? row['delivery_type'] ?? row['order_type'] ?? row['shipping_method'] ?? '').toString().toLowerCase();
        if (type.isNotEmpty) {
          final pickup = type.contains('pickup') || type.contains('pick up') || type.contains('ambil');
          if (transactionTypeFilter == 'Click & PickUp' && !pickup) return false;
          if (transactionTypeFilter == 'Pengiriman Dari' && pickup) return false;
        }
      }
      return true;
    }).toList();
    return RefreshIndicator(onRefresh: _refreshOrders,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:LinearGradient(colors:[widget.merchant.color,widget.merchant.color.withValues(alpha:.72)]),borderRadius:BorderRadius.circular(14)),child:Row(children:[CircleAvatar(backgroundColor:Colors.white,child:Text(widget.merchant.mark,style:TextStyle(color:widget.merchant.color,fontWeight:FontWeight.w900))),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Transaksi ${widget.merchant.name}',style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w900)),const Text('Riwayat pesanan dan pembayaran',style:TextStyle(color:Colors.white70,fontSize:11))]))])),
        const SizedBox(height: 10),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: filters.map((filter) =>
          InkWell(onTap: () => setState(() => transactionFilter = filter), child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
            decoration: BoxDecoration(
              color: transactionFilter==filter && widget.merchant.name!='Erafone'
                ? widget.merchant.color.withValues(alpha:.12) : Colors.transparent,
              borderRadius: BorderRadius.circular(widget.merchant.name=='Erablue'?24:widget.merchant.name=='Topsell'?8:widget.merchant.name=='Sentraponsel'?4:0),
              border: widget.merchant.name=='Topsell'
                ? Border.all(color:transactionFilter==filter?widget.merchant.color:const Color(0xFFE4E7EB))
                : widget.merchant.name=='Erafone'
                  ? Border(bottom:BorderSide(color:transactionFilter==filter?widget.merchant.color:Colors.transparent,width:2))
                  : null,
            ),
            child: Text(filter, style: TextStyle(
              color: transactionFilter==filter?widget.merchant.color:const Color(0xFF7A8492),
              fontWeight: FontWeight.w800, fontSize: widget.merchant.name=='Sentraponsel'?12:13)),
          ))).toList())),
        const Divider(height: 1),
        const SizedBox(height: 12),
        TextField(controller: transactionSearch, onChanged: (v) => setState(() => transactionQuery = v),
          decoration: InputDecoration(hintText: 'Cari no. transaksi / nama produk', prefixIcon: const Icon(Icons.search, color: Color(0xFFAAAAAA)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE0E0E0))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE0E0E0))))),
        const SizedBox(height: 10),
        Row(children: [const Text('Filter', style: TextStyle(color: Color(0xFF999999))), const SizedBox(width: 10),
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: fulfillmentFilters.map((filter) =>
            Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(label: Text(filter), selected: transactionTypeFilter == filter,
              onSelected: (_) => setState(() => transactionTypeFilter = filter)))).toList())))]),
        const SizedBox(height: 10),
        const SizedBox(height: 10),
        if (filtered.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 44, 16, 30), child: Column(children: [
          SizedBox(width: 220, height: 190, child: Stack(alignment: Alignment.center, children: [
            Container(width: 150, height: 150, decoration: const BoxDecoration(color: Color(0xFFFFF1CF), shape: BoxShape.circle)),
            const Positioned(left: 20, top: 46, child: Icon(Icons.receipt_long, size: 76, color: Color(0xFFB8B8B8))),
            const Positioned(right: 22, bottom: 20, child: Icon(Icons.person, size: 112, color: Color(0xFFC83245))),
            const Positioned(right: 22, top: 12, child: Icon(Icons.auto_awesome, size: 30, color: Color(0xFFE5A21B))),
          ])),
          const SizedBox(height: 18),          Text(rows.isEmpty ? 'Belum Ada Transaksi Yang Aktif' : 'Tidak Ada Transaksi Yang Sesuai',
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF333333))),
          const SizedBox(height: 8),
          Text(rows.isEmpty ? 'Yuk mulai belanja barang favoritmu di ${widget.merchant.name}!' : 'Coba ubah pencarian atau filter transaksi.',
            textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF555555))),
        ])),
        ...filtered.map((row) {
          final cash = row['_kind'] == 'cash';
          final paymentState = _cleanOrderStatus(row['payment_status'] ?? 'unpaid');
          final unpaidCash = cash && paymentState != 'paid' &&
            !['cancelled', 'canceled'].contains(paymentState);
          final canCancel = cash && ['unpaid', 'pending', 'failed'].contains(paymentState);
          final approved = !cash && row['status'] == 'approved';
          final paymentConfirmed = const ['paid','dp paid','confirmed','success','succeeded','settled','completed'].contains(paymentState);
          final created = DateTime.tryParse((row['created_at'] ?? '').toString());
          return Card(margin: const EdgeInsets.only(bottom: 10), color: widget.merchant.color.withValues(alpha:.045),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.merchant.name=='Erafone'?8:widget.merchant.name=='Erablue'?22:widget.merchant.name=='Topsell'?12:18),
              side: BorderSide(color: widget.merchant.color.withValues(alpha:widget.merchant.name=='Sentraponsel'?0:.24))),
            elevation: widget.merchant.name=='Topsell'?3:widget.merchant.name=='Erablue'?0:1,
            child: Padding(padding: const EdgeInsets.all(13),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.receipt_long_outlined, color: Color(0xFF145DA0)),
                const SizedBox(width: 8),
                Expanded(child: Text('Pesanan #${row['order_number'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w800))),
                Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xFFEAF2FA), borderRadius: BorderRadius.circular(20)),
                  child: Text(cash && row['purchase_type'] == 'paylater' ? 'MyPay PayLater' : cash ? 'Belanja' : 'PayLater', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF145DA0)))),
              ]),
              const Divider(height: 18),
              Text(_productName(row).isEmpty ? 'Produk' : _productName(row), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              if (created != null) Text(DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(created), style: const TextStyle(fontSize: 11, color: Colors.black54)),
              const SizedBox(height: 7),
              Row(children: [
                const Icon(Icons.info_outline, size: 16, color: Color(0xFF145DA0)),
                const SizedBox(width: 6),
                Expanded(child: Text(_status(row), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF145DA0)))),
              ]),
              _orderProgress(row),
              if (cash && row['purchase_type'] == 'paylater') Padding(padding: const EdgeInsets.only(top: 5), child: Text('Uang muka: ${_formatMoney(row['down_payment_amount'])} • Tenor ${row['tenor_months'] ?? '-'} bulan • Cicilan ${_formatMoney(row['monthly_installment'])}/bulan')),
              if (paymentConfirmed && (cash || approved)) Align(alignment:Alignment.centerRight,child:OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>_MerchantOrderInvoicePage(row:row,merchant:widget.merchant.name))),icon:const Icon(Icons.receipt_long_outlined),label:const Text('Lihat Invoice'))),
               if (cash && row['purchase_type'] != 'paylater') Padding(padding: const EdgeInsets.only(top: 5), child: Text('Total transaksi: ${_formatMoney(row['unit_price'])}')),
              if (!cash) Padding(padding: const EdgeInsets.only(top: 5), child: Text('Uang muka: ${_formatMoney(row['proposed_down_payment'])} • Tenor ${row['tenor_months'] ?? '-'} bulan')),
              const SizedBox(height: 9),
              if (unpaidCash)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        await widget.onPayCashOrder(context, row['id'].toString());
                        if (mounted) unawaited(_refreshOrders());
                      },
                      icon: const Icon(Icons.payment),
                      label: Text(row['purchase_type'] == 'paylater'
                          ? 'Bayar Uang Muka' : 'Bayar Sekarang'),
                    ),
                    if (canCancel) ...[
                      const SizedBox(height: 7),
                      OutlinedButton.icon(
                        onPressed: () => _cancelUnpaidCashOrder(row),
                        icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                        label: const Text('Batalkan Pesanan',
                          style: TextStyle(color: Colors.red)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.redAccent),
                        ),
                      ),
                    ],
                  ],
                ),
              if (approved) Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => widget.onOpenCreditOrders(widget.merchant.name),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Kontrak & Cicilan'),
                ),
              ),
            ])));
        }),
      ]));
  }
  Widget _ordersTab({required bool refunds}) => FutureBuilder<List<Map<String,dynamic>>>(
    future: orders,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined, size: 42, color: Colors.blueGrey),
            const SizedBox(height: 10),
            const Text('Riwayat transaksi belum dapat dimuat.',
              textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('Periksa koneksi internet, lalu coba muat ulang.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _refreshOrders,
              icon: const Icon(Icons.refresh),
              label: const Text('Muat ulang transaksi'),
            ),
          ]),
        ));
      }
      if (snapshot.connectionState != ConnectionState.done && !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final rows = snapshot.data ?? <Map<String,dynamic>>[];
      return refunds ? _refundsTab(rows) : _transactionsTab(rows);
    },
  );
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final channel = _ordersChannel;
    if (channel != null) Supabase.instance.client.removeChannel(channel);
    transactionSearch.dispose();
    super.dispose();
  }
  // Lazy tab rendering keeps inactive merchant pages from affecting the visible page.
  Widget _buildSelectedMerchantTab() {
    switch (selectedMerchantTab) {
      case 0: return _catalogTab();
      case 1: return MerchantProfileTab(merchant: widget.merchant);
      case 2: return _ordersTab(refunds: false);
      case 3: return _ordersTab(refunds: true);
      default: return _catalogTab();
    }
  }
  @override Widget build(BuildContext context) => DefaultTabController(length: 4, child: Scaffold(
    backgroundColor: const Color(0xFFF4F7FB),
    appBar: AppBar(title: Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 34, height: 34, color: Colors.white, padding: const EdgeInsets.all(3),
          child: Image.network(widget.merchant.logoUrl, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Center(child: Text(widget.merchant.mark,
              style: TextStyle(color: widget.merchant.color, fontSize: 10, fontWeight: FontWeight.w900))),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(child: Text(widget.merchant.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ])),
    // Render hanya tab yang sedang dipilih. IndexedStack sebelumnya
    // membangun semua halaman sekaligus; error pada halaman tersembunyi
    // dapat membuat seluruh area merchant tampak kosong/abu-abu.
    body: _buildSelectedMerchantTab(),
    bottomNavigationBar: BottomNavigationBar(
      currentIndex: selectedMerchantTab,
      type: BottomNavigationBarType.fixed,
      selectedItemColor: widget.merchant.color,
      unselectedItemColor: Colors.black54,
      onTap: (index) {
        setState(() => selectedMerchantTab = index);
        if (index == 2 || index == 3) unawaited(_refreshOrders());
      },
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.home_outlined), label: 'Home Produk'),
        BottomNavigationBarItem(icon: Icon(Icons.person_outline), label: 'Profil'),
        BottomNavigationBarItem(icon: Icon(Icons.receipt_long_outlined), label: 'Transaksi'),
        BottomNavigationBarItem(icon: Icon(Icons.assignment_return_outlined), label: 'Refund'),
      ],
    ),
  ));
}

class MerchantProfileTab extends StatelessWidget {
  final _Merchant merchant;
  const MerchantProfileTab({super.key,required this.merchant});
  @override Widget build(BuildContext context) {
    final user=Supabase.instance.client.auth.currentUser;
    final data=_merchantContact(merchant.name);
    return FutureBuilder<Map<String,dynamic>?>(
      future:user==null?Future.value(null):Supabase.instance.client.from('profiles').select('full_name,phone').eq('id',user.id).maybeSingle(),
      builder:(context,snapshot){
        if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snapshot.hasError||snapshot.data==null)return const Center(child:Text('Profil belum dapat dimuat.'));        final p=snapshot.data!;
        return ListView(padding:const EdgeInsets.all(16),children:[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            _merchantBrandCard(merchant),
            const SizedBox(height: 14),
            const Text('Profil Saya',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.person_outline),title:const Text('Nama lengkap'),subtitle:Text((p['full_name']??'-').toString())),
            ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.phone_outlined),title:const Text('No handphone'),subtitle:Text((p['phone']??'-').toString())),
            ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.email_outlined),title:const Text('Alamat Email'),subtitle:Text(user?.email??'-')),
          ]))),
          Card(child:ListTile(leading:const Icon(Icons.location_on_outlined),title:const Text('Daftar alamat'),subtitle:const Text('Lihat, tambahkan, dan simpan alamat pengiriman'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const MerchantAddressesPage())))),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Informasi Kontak',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            ...data['contacts']!.map<Widget>((v)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              SizedBox(width:110,child:Text(v['label']!,style:const TextStyle(fontWeight:FontWeight.w700))),
              Expanded(child:Text(v['value']!,style:const TextStyle(color:Colors.black87))),
            ]))),
            const SizedBox(height:8),
            const Text('Direktorat Jenderal Perlindungan Konsumen dan Tertib Niaga',style:TextStyle(fontWeight:FontWeight.w800)),
            const Text('Kementerian Perdagangan Republik Indonesia • WhatsApp: 0853 1111 1010'),
          ]))),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Kebijakan & Pedoman',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            ...data['policies']!.map<Widget>((v)=>ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.verified_user_outlined),title:Text(v['label']!))),
          ]))),
          _merchantBrandCard(merchant),
          const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Belanja sekarang, bayar dengan MyPay PayLater. Belanja HP impianmu dan bayar dengan MyPay.',textAlign:TextAlign.center,style:TextStyle(fontSize:10,color:Colors.black54))),
        ]);
      },
    );
  }
}
Widget _merchantBrandCard(_Merchant merchant) => Card(clipBehavior:Clip.antiAlias,child:Container(width:double.infinity,padding:const EdgeInsets.all(18),
  decoration:BoxDecoration(gradient:LinearGradient(colors:[merchant.color,merchant.color.withValues(alpha:.72)]),borderRadius:BorderRadius.circular(12)),
  child:Row(children:[Container(width:64,height:64,padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(14)),child:Image.network(merchant.logoUrl,fit:BoxFit.contain,errorBuilder:(_,__,___)=>Center(child:Text(merchant.mark,style:TextStyle(color:merchant.color,fontSize:18,fontWeight:FontWeight.w900))))),const SizedBox(width:14),Expanded(child:Text(merchant.name,style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)))])));
Map<String,dynamic> _merchantContact(String name){
  switch(name){
    case 'Erablue': return {'contacts':[
      {'label':'Jam Operasional','value':'09:00 - 22:00'},
      {'label':'WhatsApp','value':'021 3020 0946 (09:00 - 21:00)',},
      {'label':'Email','value':'erablueonline@erablue.id','url':'mailto:erablueonline@erablue.id'},
      {'label':'Keluhan','value':'0800 2 600 600 (09:00 - 21:00)','url':'tel:08002600600'},
      {'label':'Email Keluhan','value':'customerservice@erablue.id','url':'mailto:customerservice@erablue.id'}],
      'policies':[
      {'label':'Tentang Kami',},
      {'label':'Kebijakan Garansi',},
      {'label':'Ketentuan Pengembalian dan Penggantian',},
      {'label':'Kebijakan Cookie',},
      {'label':'Kebijakan Pengembalian Uang',},
      {'label':'Panduan Belanja Online',},
      {'label':'Waspada Penipuan',},
      {'label':'Lowongan Kerja di Erablue',},
      {'label':'Pemberitahuan Privasi',},
      {'label':'Informasi Perusahaan',}]};
    case 'Erafone': return {'contacts':[
      {'label':'Jam Operasional','value':'09:00 - 18:00 WIB (setiap hari)'},
      {'label':'Call Center','value':'1500 372','url':'tel:1500372'},
      {'label':'WhatsApp','value':'0812 9077 7722',},
      {'label':'Email','value':'customercare@erajaya.com','url':'mailto:customercare@erajaya.com'}],
      'policies':[
      {'label':'Tentang Kami',},
      {'label':'Syarat & Ketentuan',},
      {'label':'Hubungi Kami',},
      {'label':'Informasi Penipuan',}]};
    case 'Topsell': return {'contacts':[
      {'label':'Jam Operasional','value':'Senin - Sabtu, 09:00 - 17:00'},
      {'label':'WhatsApp','value':'+62 821-1922-7871',},
      {'label':'Alamat','value':'Jl. Bhayangkara No. 89, Mojokerto, Jawa Timur 61313'}],
      'policies':[{'label':'Tentang Topsell',},{'label':'Situs Resmi',}]};
    case 'Sentraponsel': return {'contacts':[
      {'label':'Jam Layanan','value':'Senin - Sabtu, 09:00 - 18:00 WIB'},
      {'label':'WhatsApp','value':'08513 3861 200',},
      {'label':'Email','value':'cs@sentraponsel.com','url':'mailto:cs@sentraponsel.com'}],
      'policies':[{'label':'Pusat Bantuan',},{'label':'Promo & Flash Sale',},{'label':'Situs Resmi',}]};
    default: return {'contacts':[
      {'label':'Jam Layanan','value':'Senin - Minggu, 08:00 - 20:00 WIB'},
      {'label':'Telepon Gratis','value':'00180300650029','url':'tel:00180300650029'},
      {'label':'Telepon','value':'021-50960328','url':'tel:02150960328'},
      {'label':'WhatsApp','value':'+62 821 1723 6765',},
      {'label':'Email','value':'service.id@support.mi.com','url':'mailto:service.id@support.mi.com'}],
      'policies':[{'label':'Dukungan Xiaomi',},{'label':'Ketentuan Layanan',},{'label':'Perjanjian Pengguna',},{'label':'Garansi & Pengembalian',}]};
  }
}

class MerchantAddressesPage extends StatefulWidget {
  const MerchantAddressesPage({super.key});
  @override State<MerchantAddressesPage> createState()=>_MerchantAddressesPageState();
}
class _MerchantAddressesPageState extends State<MerchantAddressesPage> {
  late Future<List<Map<String,dynamic>>> addresses;
  @override void initState(){super.initState();addresses=_load();}
  Future<List<Map<String,dynamic>>> _load() async {
    final uid=Supabase.instance.client.auth.currentUser!.id;
    return List<Map<String,dynamic>>.from(await Supabase.instance.client.from('customer_addresses')
      .select('*').eq('customer_id',uid).order('created_at',ascending:false));
  }
  Future<void> _addAddress() async {
    final street=TextEditingController(),rt=TextEditingController(),village=TextEditingController(),
      district=TextEditingController(),city=TextEditingController(),postal=TextEditingController();
    final formKey=GlobalKey<FormState>();
    final saved=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,useSafeArea:true,
      builder:(ctx)=>Padding(
        padding:EdgeInsets.fromLTRB(16,16,16,16+MediaQuery.of(ctx).viewInsets.bottom),
        child:Form(key:formKey,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Tambah alamat',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
          const SizedBox(height:14),
          for(final item in <(TextEditingController,String)>[(street,'Nama jalan'),(rt,'RT/RW'),(village,'KELURAHAN'),(district,'KECAMATAN'),(city,'KOTA'),(postal,'KODE POS')])
            Padding(padding:const EdgeInsets.only(bottom:10),child:TextFormField(controller:item.$1,
              keyboardType:item.$2=='KODE POS'?TextInputType.number:TextInputType.text,
              decoration:InputDecoration(labelText:item.$2,border:const OutlineInputBorder()),
              validator:(v)=>v==null||v.trim().isEmpty?'Wajib diisi':null)),
          SizedBox(width:double.infinity,child:FilledButton(
            onPressed:() async {
              if(!formKey.currentState!.validate())return;
              try{
                await Supabase.instance.client.from('customer_addresses').insert({
                  'customer_id':Supabase.instance.client.auth.currentUser!.id,
                  'street':street.text.trim(),'rt_rw':rt.text.trim(),'kelurahan':village.text.trim(),
                  'kecamatan':district.text.trim(),'city':city.text.trim(),'postal_code':postal.text.trim()
                });
                if(ctx.mounted)Navigator.pop(ctx,true);
              }catch(e){
                if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Alamat belum dapat disimpan. Periksa koneksi lalu coba lagi.')));
              }
            },
            child:const Text('Simpan'),
          )),
        ]))),
      ));
    for(final c in [street,rt,village,district,city,postal]){c.dispose();}
    if(saved==true&&mounted){
      setState(()=>addresses=_load());
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alamat berhasil disimpan.')));
    }
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Daftar alamat')),
    body:FutureBuilder<List<Map<String,dynamic>>>(future:addresses,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError)return Center(child:TextButton(onPressed:()=>setState(()=>addresses=_load()),child:const Text('Muat ulang alamat')));
      final rows=snapshot.data??[];
      return ListView(padding:const EdgeInsets.all(16),children:[
        SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_addAddress,icon:const Icon(Icons.add_location_alt_outlined),label:const Text('Tambahkan alamat'))),
        const SizedBox(height:12),
        if(rows.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('Belum ada alamat tersimpan.',textAlign:TextAlign.center)),
        ...rows.map((a)=>Card(child:ListTile(
          leading:const Icon(Icons.location_on_outlined),
          title:Text((a['street']??'-').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
          subtitle:Text('RT/RW ${a['rt_rw']??'-'}, ${a['kelurahan']??'-'}, ${a['kecamatan']??'-'}, ${a['city']??'-'}, ${a['postal_code']??'-'}'),
        ))),
      ]);
    }),
  );
}

class _MerchantPromo{final String title,detail;const _MerchantPromo(this.title,this.detail);}
List<_MerchantPromo> _merchantPromos(String name)=>switch(name){
'Erafone'=>const [
_MerchantPromo('Gadget original & garansi resmi','Jelajahi smartphone, gadget, IoT dan aksesoris dari Erafone.'),
_MerchantPromo('Belanja online Erafone','Lihat katalog dan penawaran terbaru di website resmi.'),
_MerchantPromo('Layanan pelanggan','Hubungi kanal resmi Erafone untuk bantuan dan masukan.')],
'Erablue'=>const [
_MerchantPromo('Erablue Year End Sale','Cek promosi akhir tahun dan ketentuan yang berlaku.'),
_MerchantPromo('Voucher belanja','Lihat informasi voucher dan promosi di situs Erablue.'),
_MerchantPromo('Panduan belanja online','Pelajari produk, pengiriman, dan alur pemesanan Erablue.')],
'Topsell'=>const [
_MerchantPromo('Produk terbaru','Jelajahi handphone dan elektronik terbaru dari Topsell.'),
_MerchantPromo('Produk populer','Cek pilihan produk dan harga yang tampil di katalog Topsell.'),
_MerchantPromo('Layanan Topsell','Kenali layanan dan informasi perusahaan Topsell.')],
'Sentraponsel'=>const [
_MerchantPromo('Promo & Flash Sale','Lihat penawaran produk di halaman promo SentraPonsel.'),
_MerchantPromo('Produk bergaransi resmi','Jelajahi katalog handphone dan aksesoris.'),
_MerchantPromo('Pusat bantuan','Lihat informasi pesanan dan layanan pelanggan.')],
_=>const [
_MerchantPromo('Penawaran eksklusif Xiaomi','Cek voucher pengguna baru, tukar tambah dan program Mi Points.'),
_MerchantPromo('Mi Points Center','Lihat kupon dan penawaran Xiaomi yang berlaku.'),
_MerchantPromo('Situs resmi Xiaomi','Jelajahi produk dan program pembayaran resmi Xiaomi.')]
};
class _MerchantOrderInvoicePage extends StatelessWidget {
  final Map<String,dynamic> row;
  final String merchant;
  const _MerchantOrderInvoicePage({required this.row,required this.merchant});
  String _invoiceProductName(){
    if(row['_kind']=='cash') return '${row['product_brand']??''} ${row['product_model']??''}'.trim();
    final product=row['products'];
    if(product is Map) return '${product['brand']??''} ${product['model']??''}'.trim();
    return '';
  }
  String _invoiceMoney(dynamic value){
    num amount=0;
    if(value is num) amount=value;
    else amount=num.tryParse((value??'').toString())??0;
    return NumberFormat.currency(locale:'id_ID',symbol:'Rp ',decimalDigits:0).format(amount);
  }
  @override Widget build(BuildContext context){
    final number=(row['order_number']??row['id']??'-').toString();
    final date=DateTime.tryParse((row['created_at']??'').toString())?.toLocal();
    final paylater=row['purchase_type']=='paylater';
    final amount=paylater?(row['down_payment_amount']??row['proposed_down_payment']??0):(row['unit_price']??0);
    Widget line(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[SizedBox(width:118,child:Text(label,style:const TextStyle(color:Colors.black54))),Expanded(child:Text(value,style:const TextStyle(fontWeight:FontWeight.w700)))]));
    return Scaffold(appBar:AppBar(title:const Text('Invoice MyPay')),body:ListView(padding:const EdgeInsets.all(16),children:[Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Center(child:Icon(Icons.receipt_long,color:Color(0xFF145DA0),size:42)),const Center(child:Text('INVOICE PEMBAYARAN',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900))),const Divider(height:28),
      line('No. Invoice','INV-$number'),line('No. Pesanan',number),line('Tanggal',date==null?'-':DateFormat('dd MMM yyyy, HH:mm','id_ID').format(date)),line('Merchant',merchant),line('Produk',_invoiceProductName().isEmpty?'Produk':_invoiceProductName()),
      const Divider(height:22),line(paylater?'Uang Muka':'Total Dibayar',_invoiceMoney(amount)),if(paylater)line('Tenor','${row['tenor_months']??'-'} bulan'),if(paylater)line('Cicilan/Bulan',_invoiceMoney(row['monthly_installment']??0)),
      line('Status Pembayaran',paylater?'Uang muka terkonfirmasi':'Lunas / terkonfirmasi'),line('Status Invoice','TERKONFIRMASI'),
      const Divider(height:22),const Center(child:Text('Terima kasih telah bertransaksi menggunakan MyPay.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54))),
    ])))]));
  }
}

class _Merchant {
  final String name;
  final String mark;
  final Color color;
  final String description;

  const _Merchant(this.name, this.mark, this.color, this.description);

  String get logoUrl {
    final domain = switch (name) {
      'Erafone' => 'erafone.com',
      'Erablue' => 'erablue.com',
      'Topsell' => 'topsell.id',
      'Sentraponsel' => 'sentraponsel.com',
      _ => 'mi.com',
    };
    return 'https://www.google.com/s2/favicons?domain=$domain&sz=128';
  }
}
