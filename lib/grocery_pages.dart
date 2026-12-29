import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _db = Supabase.instance.client;
const _navy = Color(0xFF073D79);
const _blue = Color(0xFF1266D5);

String _rp(dynamic value) {
  final raw = ((value as num?)?.round() ?? 0).toString();
  final out = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) out.write('.');
    out.write(raw[i]);
  }
  return 'Rp' + out.toString();
}
String _err(Object e) => e is PostgrestException ? e.message : e.toString();

class GroceryHomePage extends StatelessWidget {
  final VoidCallback openCatalog;
  final VoidCallback openCart;
  final VoidCallback openOrders;
  const GroceryHomePage({super.key, required this.openCatalog, required this.openCart, required this.openOrders});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(15),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_navy, _blue]),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('MITRA SIDOFAST', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, letterSpacing: 1)),
              const SizedBox(height: 10),
              const Text('Belanja grosir kebutuhan warung lebih mudah.', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              const Text('Katalog kebutuhan toko, harga grosir, dan pemesanan dalam satu aplikasi.', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _navy),
                  onPressed: openCatalog,
                  icon: const Icon(Icons.storefront),
                  label: const Text('Belanja Produk'),
                )),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  style: IconButton.styleFrom(backgroundColor: Colors.white24, foregroundColor: Colors.white),
                  onPressed: openCart,
                  icon: const Icon(Icons.shopping_cart),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const GroceryStoreProfileCard(),
        const SizedBox(height: 8),
        Row(children: [
          const Expanded(child: Text('Kategori', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _navy))),
          TextButton(onPressed: openCatalog, child: const Text('Lihat semua')),
        ]),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _db.from('grocery_categories').select('id,name').eq('is_active', true).order('sort_order').then((v) => List<Map<String, dynamic>>.from(v)),
          builder: (context, snap) {
            if (snap.hasError) return const Text('Kategori belum dapat dimuat.');
            final rows = snap.data ?? [];
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: rows.take(12).map((row) => ActionChip(
                avatar: const Icon(Icons.inventory_2_outlined, size: 17),
                label: Text(row['name'].toString()),
                onPressed: openCatalog,
              )).toList(),
            );
          },
        ),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          ListTile(
            leading: const Icon(Icons.receipt_long, color: _blue),
            title: const Text('Pesanan Saya'),
            subtitle: const Text('Pantau status pesanan dan pengiriman'),
            trailing: const Icon(Icons.chevron_right),
            onTap: openOrders,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.local_offer, color: _blue),
            title: const Text('Voucher & Promo'),
            subtitle: const Text('Lihat penawaran yang tersedia'),
            trailing: const Icon(Icons.chevron_right),
            onTap: openCatalog,
          ),
        ])),
        const SizedBox(height: 15),
        const Text('Produk pilihan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _navy)),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _db.from('grocery_products').select('id,name,brand,unit_name,retail_price,stock_on_hand').eq('is_active', true).gt('stock_on_hand', 0).order('name').limit(6).then((v) => List<Map<String, dynamic>>.from(v)),
          builder: (context, snap) {
            if (snap.hasError) return const Text('Produk belum dapat dimuat.');
            final rows = snap.data ?? [];
            if (rows.isEmpty) return const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Belum ada produk dipublikasikan.')));
            return Column(children: rows.map((p) => Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.inventory_2)),
              title: Text(p['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text((p['brand'] ?? '').toString() + ' • Stok ' + p['stock_on_hand'].toString() + ' ' + p['unit_name'].toString()),
              trailing: Text(_rp(p['retail_price']), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
              onTap: openCatalog,
            ))).toList());
          },
        ),
      ],
    );
  }
}

class GroceryStoreProfileCard extends StatefulWidget {
  const GroceryStoreProfileCard({super.key});
  @override State<GroceryStoreProfileCard> createState()=>_GroceryStoreProfileCardState();
}
class _GroceryStoreProfileCardState extends State<GroceryStoreProfileCard> {
  late Future<Map<String,dynamic>?> future;
  @override void initState(){super.initState();future=load();}
  Future<Map<String,dynamic>?> load()=>_db.from('grocery_store_profiles').select().eq('owner_id',_db.auth.currentUser!.id).maybeSingle();
  Future<void> edit([Map<String,dynamic>? old]) async {
    final store=TextEditingController(text:old?['store_name']?.toString()??'');
    final owner=TextEditingController(text:old?['owner_name']?.toString()??'');
    final phone=TextEditingController(text:old?['phone']?.toString()??'');
    final address=TextEditingController(text:old?['address']?.toString()??'');
    final province=TextEditingController(text:old?['province']?.toString()??'');
    final city=TextEditingController(text:old?['city']?.toString()??'');
    final district=TextEditingController(text:old?['district']?.toString()??'');
    final postal=TextEditingController(text:old?['postal_code']?.toString()??'');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(old==null?'Daftarkan Toko':'Ubah Profil Toko'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:store,decoration:const InputDecoration(labelText:'Nama toko/warung')),
        TextField(controller:owner,decoration:const InputDecoration(labelText:'Nama pemilik')),
        TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Nomor HP')),
        TextField(controller:address,maxLines:2,decoration:const InputDecoration(labelText:'Alamat lengkap')),
        TextField(controller:province,decoration:const InputDecoration(labelText:'Provinsi')),
        TextField(controller:city,decoration:const InputDecoration(labelText:'Kota/Kabupaten')),
        TextField(controller:district,decoration:const InputDecoration(labelText:'Kecamatan')),
        TextField(controller:postal,decoration:const InputDecoration(labelText:'Kode pos')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Simpan'))],
    ));
    if(ok==true){
      try{
        final data={'store_name':store.text.trim(),'owner_name':owner.text.trim(),'phone':phone.text.trim(),'address':address.text.trim(),'province':province.text.trim(),'city':city.text.trim(),'district':district.text.trim(),'postal_code':postal.text.trim(),'updated_at':DateTime.now().toUtc().toIso8601String()};
        if(old==null){data['owner_id']=_db.auth.currentUser!.id;data['verification_status']='pending';await _db.from('grocery_store_profiles').insert(data);}
        else{await _db.from('grocery_store_profiles').update(data).eq('id',old['id']);}
        if(mounted)setState(()=>future=load());
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_err(e))));}
    }
    store.dispose();owner.dispose();phone.dispose();address.dispose();province.dispose();city.dispose();district.dispose();postal.dispose();
  }
  @override Widget build(BuildContext context)=>FutureBuilder<Map<String,dynamic>?>(future:future,builder:(context,snap){
    if(snap.connectionState!=ConnectionState.done)return const SizedBox.shrink();
    if(snap.hasError)return const SizedBox.shrink();
    final row=snap.data;
    if(row==null)return Card(child:ListTile(leading:const Icon(Icons.store_mall_directory_outlined,color:_blue),title:const Text('Daftarkan Toko Anda'),subtitle:const Text('Lengkapi profil warung untuk pemesanan grosir.'),trailing:const Icon(Icons.chevron_right),onTap:()=>edit()));
    final status=(row['verification_status']??'pending').toString();
    return Card(child:ListTile(leading:const Icon(Icons.store,color:_blue),title:Text(row['store_name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('Status toko: '+status+' • '+row['city'].toString()),trailing:IconButton(onPressed:()=>edit(row),icon:const Icon(Icons.edit_outlined))));
  });
}

class GroceryCatalogPage extends StatefulWidget {
  final VoidCallback openCart;
  const GroceryCatalogPage({super.key, required this.openCart});
  @override State<GroceryCatalogPage> createState() => _GroceryCatalogPageState();
}
class _GroceryCatalogPageState extends State<GroceryCatalogPage> {
  final search = TextEditingController();
  String category = 'all';
  List<Map<String, dynamic>> categories = [];
  List<Map<String, dynamic>> products = [];
  bool loading = true;

  @override void initState() { super.initState(); load(); }
  @override void dispose() { search.dispose(); super.dispose(); }

  Future<void> load() async {
    try {
      final result = await Future.wait([
        _db.from('grocery_categories').select('id,name').eq('is_active', true).order('sort_order'),
        _db.from('grocery_products').select().eq('is_active', true).gt('stock_on_hand', 0).order('name'),
      ]);
      if (!mounted) return;
      setState(() {
        categories = List<Map<String, dynamic>>.from(result[0]);
        products = List<Map<String, dynamic>>.from(result[1]);
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> add(Map<String, dynamic> product) async {
    try {
      final uid = _db.auth.currentUser!.id;
      final old = await _db.from('grocery_cart_items').select('id,quantity')
          .eq('customer_id', uid).eq('product_id', product['id']).maybeSingle();
      final quantity = ((old?['quantity'] as num?)?.toDouble() ?? 0) + 1;
      if (quantity > (product['stock_on_hand'] as num).toDouble()) throw Exception('Stok tidak mencukupi.');
      await _db.from('grocery_cart_items').upsert({
        'customer_id': uid,
        'product_id': product['id'],
        'quantity': quantity,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'customer_id,product_id');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Produk masuk keranjang.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.toLowerCase().trim();
    final shown = products.where((p) {
      final matches = query.isEmpty || (p['name'].toString() + ' ' + (p['brand'] ?? '').toString()).toLowerCase().contains(query);
      return matches && (category == 'all' || p['category_id'].toString() == category);
    }).toList();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Cari sembako dan kebutuhan toko', border: OutlineInputBorder(), isDense: true),
          )),
          IconButton.filledTonal(onPressed: widget.openCart, icon: const Icon(Icons.shopping_cart)),
        ]),
      ),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: const Text('Semua'), selected: category == 'all', onSelected: (_) => setState(() => category = 'all'))),
          ...categories.map((c) => Padding(
            padding: const EdgeInsets.all(4),
            child: ChoiceChip(label: Text(c['name'].toString()), selected: category == c['id'].toString(), onSelected: (_) => setState(() => category = c['id'].toString())),
          )),
        ]),
      ),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? const Center(child: Text('Produk tidak ditemukan.'))
                : RefreshIndicator(
                    onRefresh: load,
                    child: GridView.builder(
                      padding: const EdgeInsets.all(10),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: .78),
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final p = shown[index];
                        final path = (p['image_path'] ?? '').toString();
                        final url = path.isEmpty ? '' : _db.storage.from('grocery-product-images').getPublicUrl(path);
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Expanded(child: url.isEmpty
                                ? const ColoredBox(color: Color(0xFFF2F6FB), child: Icon(Icons.inventory_2_outlined, size: 46, color: _blue))
                                : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.inventory_2_outlined, size: 42))),
                            Padding(
                              padding: const EdgeInsets.all(9),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p['name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text((p['brand'] ?? '').toString() + ' • ' + p['unit_name'].toString(), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                                Text(_rp(p['retail_price']), style: const TextStyle(fontWeight: FontWeight.w900, color: _navy)),
                                Text('Stok ' + p['stock_on_hand'].toString()),
                                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => add(p), child: const Text('Tambah'))),
                              ]),
                            ),
                          ]),
                        );
                      },
                    ),
                  ),
      ),
    ]);
  }
}

class GroceryCartPage extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic>) checkout;
  const GroceryCartPage({super.key, required this.checkout});
  @override State<GroceryCartPage> createState() => _GroceryCartPageState();
}
class _GroceryCartPageState extends State<GroceryCartPage> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    try {
      final data = await _db.from('grocery_cart_items')
          .select('id,quantity,grocery_products(id,name,unit_name,retail_price,stock_on_hand)')
          .eq('customer_id', _db.auth.currentUser!.id);
      if (mounted) setState(() { rows = List<Map<String, dynamic>>.from(data); loading = false; });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> change(Map<String, dynamic> row, int delta) async {
    final product = row['grocery_products'] as Map<String, dynamic>;
    final next = (row['quantity'] as num).toDouble() + delta;
    try {
      if (next <= 0) {
        await _db.from('grocery_cart_items').delete().eq('id', row['id']);
      } else {
        if (next > (product['stock_on_hand'] as num).toDouble()) throw Exception('Stok tidak mencukupi.');
        await _db.from('grocery_cart_items').update({'quantity': next}).eq('id', row['id']);
      }
      await load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  Future<void> submit() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final address = TextEditingController();
    final city = TextEditingController();
    final postal = TextEditingController();
    final voucher = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alamat Pengiriman'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama penerima')),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor HP')),
          TextField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat lengkap')),
          TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota')),
          TextField(controller: postal, decoration: const InputDecoration(labelText: 'Kode pos')),
          TextField(controller: voucher, decoration: const InputDecoration(labelText: 'Kode voucher (opsional)')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, {
            'recipient_name': name.text.trim(),
            'recipient_phone': phone.text.trim(),
            'street': address.text.trim(),
            'city': city.text.trim(),
            'postal_code': postal.text.trim(),
            'shipping_method': 'Kurir Mitra Sidofast',
            'voucher_code': voucher.text.trim().toUpperCase(),
          }), child: const Text('Lanjutkan')),
        ],
      ),
    );
    name.dispose(); phone.dispose(); address.dispose(); city.dispose(); postal.dispose(); voucher.dispose();
    if (result != null && [result['recipient_name'], result['recipient_phone'], result['street'], result['city']].every((v) => v.toString().isNotEmpty)) {
      await widget.checkout(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = rows.fold<double>(0, (sum, row) {
      final p = row['grocery_products'] as Map<String, dynamic>;
      return sum + (p['retail_price'] as num).toDouble() * (row['quantity'] as num).toDouble();
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Keranjang Belanja')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : rows.isEmpty
              ? const Center(child: Text('Keranjang masih kosong.'))
              : Column(children: [
                  Expanded(child: ListView(padding: const EdgeInsets.all(12), children: rows.map((row) {
                    final p = row['grocery_products'] as Map<String, dynamic>;
                    return Card(child: ListTile(
                      title: Text(p['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(_rp(p['retail_price']) + ' / ' + p['unit_name'].toString()),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(onPressed: () => change(row, -1), icon: const Icon(Icons.remove_circle_outline)),
                        Text((row['quantity'] as num).toString()),
                        IconButton(onPressed: () => change(row, 1), icon: const Icon(Icons.add_circle_outline)),
                      ]),
                    ));
                  }).toList())),
                  SafeArea(child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Row(children: [
                        const Expanded(child: Text('Subtotal', style: TextStyle(fontWeight: FontWeight.bold))),
                        Text(_rp(total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      ]),
                      const SizedBox(height: 10),
                      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: submit, icon: const Icon(Icons.lock_outline), label: const Text('Lanjut ke Pembayaran'))),
                    ]),
                  )),
                ]),
    );
  }
}

class GroceryOrdersPage extends StatefulWidget {
  final Future<void> Function(String, double) onPay;
  const GroceryOrdersPage({super.key, required this.onPay});
  @override State<GroceryOrdersPage> createState() => _GroceryOrdersPageState();
}
class _GroceryOrdersPageState extends State<GroceryOrdersPage> {
  late Future<List<Map<String, dynamic>>> future;
  @override void initState() { super.initState(); future = load(); }
  Future<List<Map<String, dynamic>>> load() => _db.from('grocery_orders')
      .select('id,order_number,grand_total,order_status,payment_status,shipping_method,created_at,cash_order_id')
      .eq('customer_id', _db.auth.currentUser!.id).order('created_at', ascending: false)
      .then((v) => List<Map<String, dynamic>>.from(v));

  Future<void> requestReturn(Map<String,dynamic> row) async {
    final reason=TextEditingController();
    final description=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Ajukan Retur'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:reason,decoration:const InputDecoration(labelText:'Alasan retur')),
        TextField(controller:description,maxLines:3,decoration:const InputDecoration(labelText:'Keterangan')),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Kirim')),
      ],
    ));
    if(ok==true&&reason.text.trim().isNotEmpty){
      try{
        await _db.from('grocery_return_requests').insert({
          'order_id':row['id'],
          'customer_id':_db.auth.currentUser!.id,
          'reason':reason.text.trim(),
          'description':description.text.trim(),
          'status':'submitted',
        });
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Permohonan retur dikirim.')));
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_err(e))));}
    }
    reason.dispose();description.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      if (rows.isEmpty) return const Center(child: Text('Belum ada pesanan.'));
      return RefreshIndicator(
        onRefresh: () async { setState(() => future = load()); await future; },
        child: ListView(padding: const EdgeInsets.all(12), children: rows.map((row) => Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.local_shipping_outlined)),
          title: Text(row['order_number'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(row['order_status'].toString() + ' • Pembayaran: ' + row['payment_status'].toString() + '\n' + row['shipping_method'].toString()),
          isThreeLine: true,
          trailing: PopupMenuButton<String>(
            onSelected:(value){
              if(value=='pay'&&row['cash_order_id']!=null)widget.onPay(row['cash_order_id'].toString(),(row['grand_total'] as num).toDouble());
              if(value=='return')requestReturn(row);
            },
            itemBuilder:(ctx)=>[
              if(row['payment_status']!='paid')const PopupMenuItem(value:'pay',child:Text('Bayar dengan Tipzy')),
              if(row['payment_status']=='paid'&&['delivered','completed'].contains(row['order_status']))const PopupMenuItem(value:'return',child:Text('Ajukan Retur')),
            ],
            child: Padding(padding:const EdgeInsets.all(8),child:Text(_rp(row['grand_total']),style:const TextStyle(fontWeight:FontWeight.bold))),
          ),
        ))).toList()),
      );
    },
  );
}

class GroceryAdminPage extends StatefulWidget {
  const GroceryAdminPage({super.key});
  @override State<GroceryAdminPage> createState() => _GroceryAdminPageState();
}
class _GroceryAdminPageState extends State<GroceryAdminPage> {
  int section = 0;
  final labels = const ['Produk', 'Kategori', 'Toko', 'Pesanan', 'Retur', 'Voucher', 'Promo', 'Pengiriman', 'Pemasok', 'Pengaturan'];

  @override
  Widget build(BuildContext context) => Column(children: [
    SizedBox(height: 50, child: ListView(scrollDirection: Axis.horizontal, children: List.generate(labels.length, (i) => Padding(
      padding: const EdgeInsets.all(4),
      child: ChoiceChip(label: Text(labels[i]), selected: section == i, onSelected: (_) => setState(() => section = i)),
    )))),
    Expanded(child: IndexedStack(index: section, children: [
      _products(), _categories(), _stores(), _orders(), _returns(), _vouchers(), _promotions(), _shipping(), _suppliers(), _settings(),
    ])),
  ]);

  Future<void> refresh() async { if (mounted) setState(() {}); }

  Future<void> editProduct([Map<String, dynamic>? old]) async {
    final name = TextEditingController(text: old?['name']?.toString() ?? '');
    final brand = TextEditingController(text: old?['brand']?.toString() ?? '');
    final sku = TextEditingController(text: old?['sku']?.toString() ?? '');
    final unit = TextEditingController(text: old?['unit_name']?.toString() ?? 'pcs');
    final price = TextEditingController(text: old?['retail_price']?.toString() ?? '');
    final cost = TextEditingController(text: old?['cost_price']?.toString() ?? '0');
    final stock = TextEditingController(text: old?['stock_on_hand']?.toString() ?? '0');
    final weight = TextEditingController(text: old?['weight_kg']?.toString() ?? '0');
    final cats = List<Map<String, dynamic>>.from(await _db.from('grocery_categories').select('id,name').order('sort_order'));
    String? category = old?['category_id']?.toString();
    String? imagePath = old?['image_path']?.toString();
    XFile? pickedImage;
    if (!mounted) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, local) => AlertDialog(
      title: Text(old == null ? 'Tambah Produk' : 'Ubah Produk'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama produk')),
        TextField(controller: brand, decoration: const InputDecoration(labelText: 'Merek')),
        TextField(controller: sku, decoration: const InputDecoration(labelText: 'SKU')),
        DropdownButtonFormField<String>(value: category, items: cats.map((x) => DropdownMenuItem(value: x['id'].toString(), child: Text(x['name'].toString()))).toList(), onChanged: (v) => local(() => category = v), decoration: const InputDecoration(labelText: 'Kategori')),
        TextField(controller: unit, decoration: const InputDecoration(labelText: 'Satuan')),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga eceran')),
        TextField(controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga modal')),
        TextField(controller: stock, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Stok')),
        TextField(controller: weight, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Berat per satuan (kg)')),
        OutlinedButton.icon(
          onPressed: () async {
            final file = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
            if (file != null) local(() => pickedImage = file);
          },
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(pickedImage?.name ?? (imagePath == null || imagePath.isEmpty ? 'Pilih Foto Produk' : 'Foto Produk Terpasang')),
        ),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    )));
    if (ok == true) {
      try {
        if (pickedImage != null) {
          final ext = pickedImage!.name.split('.').last.toLowerCase();
          imagePath = 'products/' + DateTime.now().microsecondsSinceEpoch.toString() + '.' + ext;
          final mime = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
          await _db.storage.from('grocery-product-images').upload(imagePath, File(pickedImage!.path), fileOptions: FileOptions(contentType: mime, upsert: true));
        }
        final data = {
          'name': name.text.trim(),
          'brand': brand.text.trim(),
          'sku': sku.text.trim().isEmpty ? null : sku.text.trim(),
          'category_id': category,
          'unit_name': unit.text.trim().isEmpty ? 'pcs' : unit.text.trim(),
          'retail_price': double.parse(price.text),
          'cost_price': double.tryParse(cost.text) ?? 0,
          'stock_on_hand': double.parse(stock.text),
          'weight_kg': double.tryParse(weight.text) ?? 0,
          'image_path': imagePath,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        if (old == null) {
          await _db.from('grocery_products').insert(data);
        } else {
          await _db.from('grocery_products').update(data).eq('id', old['id']);
        }
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); brand.dispose(); sku.dispose(); unit.dispose(); price.dispose(); cost.dispose(); stock.dispose(); weight.dispose();
  }

  Future<void> editTier(Map<String, dynamic> product) async {
    final quantity = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Harga Grosir • ' + product['name'].toString()),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: quantity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum jumlah pembelian')),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga per satuan')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_product_tier_prices').upsert({
          'product_id': product['id'],
          'min_qty': double.parse(quantity.text),
          'unit_price': double.parse(price.text),
        }, onConflict: 'product_id,min_qty');
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    quantity.dispose(); price.dispose();
  }

  Future<void> addStock(Map<String,dynamic> product) async {
    final qty=TextEditingController();
    final cost=TextEditingController(text:product['cost_price'].toString());
    final note=TextEditingController(text:'Stok masuk');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Tambah Stok • '+product['name'].toString()),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:qty,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Jumlah masuk')),
        TextField(controller:cost,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Harga modal per satuan')),
        TextField(controller:note,decoration:const InputDecoration(labelText:'Catatan')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Simpan'))],
    ));
    if(ok==true){
      try{
        final quantity=double.parse(qty.text);
        if(quantity<=0)throw Exception('Jumlah harus lebih dari nol.');
        final current=await _db.from('grocery_products').select('stock_on_hand').eq('id',product['id']).single();
        await _db.from('grocery_products').update({'stock_on_hand':(current['stock_on_hand'] as num).toDouble()+quantity,'cost_price':double.tryParse(cost.text)??0,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',product['id']);
        await _db.from('grocery_inventory_movements').insert({'product_id':product['id'],'movement_type':'purchase','quantity':quantity,'unit_cost':double.tryParse(cost.text)??0,'reference_type':'manual_stock_in','notes':note.text.trim(),'created_by':_db.auth.currentUser!.id});
        await refresh();
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_err(e))));}
    }
    qty.dispose();cost.dispose();note.dispose();
  }

  Widget _products() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_products').select('*,grocery_categories(name)').order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: () => editProduct(), icon: const Icon(Icons.add), label: const Text('Tambah Produk'))),
        ...rows.map((p) => Card(child: ListTile(
          title: Text(p['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text((p['grocery_categories']?['name'] ?? 'Tanpa kategori').toString() + ' • ' + _rp(p['retail_price']) + ' • Stok ' + p['stock_on_hand'].toString()),
          trailing: PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') await editProduct(p);
              if (v == 'tier') await editTier(p);
              if (v == 'stock') await addStock(p);
              if (v == 'toggle') {
                await _db.from('grocery_products').update({'is_active': !(p['is_active'] == true)}).eq('id', p['id']);
                await refresh();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Ubah')),
              PopupMenuItem(value: 'tier', child: Text('Atur Harga Grosir')),
              PopupMenuItem(value: 'stock', child: Text('Tambah Stok')),
              PopupMenuItem(value: 'toggle', child: Text('Aktif / Nonaktif')),
            ],
          ),
        ))),
      ]));
    },
  );

  Future<void> addCategory() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah Kategori'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama kategori')),
        TextField(controller: description, decoration: const InputDecoration(labelText: 'Deskripsi')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true && name.text.trim().isNotEmpty) {
      try {
        final slug = name.text.toLowerCase().trim().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-
        await _db.from('grocery_categories').insert({'name': name.text.trim(), 'slug': slug, 'description': description.text.trim(), 'sort_order': 100});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); description.dispose();
  }

  Widget _categories() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_categories').select().order('sort_order').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addCategory, icon: const Icon(Icons.add), label: const Text('Tambah Kategori'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['slug'].toString() + ' • ' + r['description'].toString()),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_categories').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Widget _stores()=>FutureBuilder<List<Map<String,dynamic>>>(
    future:_db.from('grocery_store_profiles').select().order('created_at',ascending:false).then((v)=>List<Map<String,dynamic>>.from(v)),
    builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Text(_err(snap.error!)));
      final rows=snap.data??[];
      return ListView(padding:const EdgeInsets.all(10),children:rows.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(r['store_name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(r['owner_name'].toString()+' • '+r['phone'].toString()),
        Text(r['address'].toString()+' • '+r['city'].toString()),
        DropdownButtonFormField<String>(value:['pending','approved','rejected'].contains(r['verification_status'])?r['verification_status']:'pending',decoration:const InputDecoration(labelText:'Verifikasi toko'),items:const[
          DropdownMenuItem(value:'pending',child:Text('Menunggu')),
          DropdownMenuItem(value:'approved',child:Text('Disetujui')),
          DropdownMenuItem(value:'rejected',child:Text('Ditolak')),
        ],onChanged:(v)async{if(v!=null){await _db.from('grocery_store_profiles').update({'verification_status':v,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',r['id']);await refresh();}}),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Akun toko aktif'),value:r['is_active']==true,onChanged:(v)async{await _db.from('grocery_store_profiles').update({'is_active':v,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',r['id']);await refresh();}),
      ])))).toList());
    },
  );

  Future<void> setOrder(Map<String, dynamic> row, String status) async {
    try {
      final setting = await _db.from('grocery_admin_settings').select('setting_value').eq('setting_key', 'order_workflow').maybeSingle();
      final workflow = Map<String, dynamic>.from(setting?['setting_value'] as Map? ?? {});
      final allowed = List<String>.from(workflow[row['order_status']] ?? []);
      if (!allowed.contains(status)) throw Exception('Transisi status ini belum diizinkan pada pengaturan alur pesanan.');
      await _db.from('grocery_orders').update({'order_status': status, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', row['id']);
      await _db.from('grocery_order_status_history').insert({
        'order_id': row['id'],
        'old_status': row['order_status'],
        'new_status': status,
        'changed_by': _db.auth.currentUser!.id,
      });
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  Future<void> setShipping(Map<String, dynamic> row, String status) async {
    try {
      await _db.from('grocery_orders').update({'shipping_status': status, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', row['id']);
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  Widget _orders() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_orders').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      const statuses = ['pending', 'confirmed', 'processing', 'packed', 'shipped', 'delivered', 'completed', 'cancelled', 'returned'];
      const shippingStatuses = ['awaiting_confirmation', 'processing', 'packed', 'shipped', 'delivered'];
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: rows.map((r) => Card(child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r['order_number'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(_rp(r['grand_total']) + ' • Pembayaran ' + r['payment_status'].toString()),
          Text(r['shipping_address_snapshot'].toString()),
          DropdownButtonFormField<String>(
            value: statuses.contains(r['order_status']) ? r['order_status'] : 'pending',
            decoration: const InputDecoration(labelText: 'Status pesanan'),
            items: statuses.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
            onChanged: (v) { if (v != null && v != r['order_status']) setOrder(r, v); },
          ),
          DropdownButtonFormField<String>(
            value: shippingStatuses.contains(r['shipping_status']) ? r['shipping_status'] : 'awaiting_confirmation',
            decoration: const InputDecoration(labelText: 'Status pengiriman'),
            items: shippingStatuses.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
            onChanged: (v) { if (v != null && v != r['shipping_status']) setShipping(r, v); },
          ),
        ]),
      ))).toList());
    },
  );

  Future<void> setReturn(Map<String,dynamic> row,String status) async {
    try {
      await _db.from('grocery_return_requests').update({
        'status':status,
        'reviewed_by':_db.auth.currentUser!.id,
        'reviewed_at':DateTime.now().toUtc().toIso8601String(),
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      }).eq('id',row['id']);
      await refresh();
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_err(e))));
    }
  }
  Widget _returns()=>FutureBuilder<List<Map<String,dynamic>>>(
    future:_db.from('grocery_return_requests').select().order('created_at',ascending:false).then((v)=>List<Map<String,dynamic>>.from(v)),
    builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Text(_err(snap.error!)));
      const statuses=['submitted','reviewing','approved','rejected','received','refunded','closed'];
      final rows=snap.data??[];
      return ListView(padding:const EdgeInsets.all(10),children:rows.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Pesanan '+r['order_id'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('Alasan: '+r['reason'].toString()),
        Text(r['description'].toString()),
        DropdownButtonFormField<String>(value:statuses.contains(r['status'])?r['status']:'submitted',decoration:const InputDecoration(labelText:'Status retur'),items:statuses.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v){if(v!=null&&v!=r['status'])setReturn(r,v);}),
      ])))).toList());
    },
  );

  Widget _vouchers() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_vouchers').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addVoucher, icon: const Icon(Icons.add), label: const Text('Buat Voucher'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['code'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['title'].toString() + ' • ' + r['discount_value'].toString() + (r['discount_type'] == 'percent' ? '%' : '') + ' • Min ' + _rp(r['min_purchase'])),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_vouchers').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Future<void> addVoucher() async {
    final code = TextEditingController();
    final title = TextEditingController();
    final value = TextEditingController();
    final minimum = TextEditingController(text: '0');
    final max = TextEditingController();
    final quota = TextEditingController();
    final perCustomer = TextEditingController(text: '1');
    final starts = TextEditingController();
    final ends = TextEditingController();
    String type = 'percent';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, local) => AlertDialog(
      title: const Text('Buat Voucher'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: code, decoration: const InputDecoration(labelText: 'Kode voucher')),
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama voucher')),
        DropdownButtonFormField<String>(value: type, items: const [
          DropdownMenuItem(value: 'percent', child: Text('Persentase')),
          DropdownMenuItem(value: 'fixed', child: Text('Nominal')),
        ], onChanged: (v) => local(() => type = v ?? 'percent')),
        TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai diskon')),
        TextField(controller: minimum, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum belanja')),
        TextField(controller: max, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Maksimum diskon')),
        TextField(controller: quota, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kuota total')),
        TextField(controller: perCustomer, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Batas per pelanggan')),
        TextField(controller: starts, decoration: const InputDecoration(labelText: 'Mulai berlaku (ISO, opsional)')),
        TextField(controller: ends, decoration: const InputDecoration(labelText: 'Berakhir (ISO, opsional)')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    )));
    if (ok == true) {
      try {
        await _db.from('grocery_vouchers').insert({
          'code': code.text.trim().toUpperCase(),
          'title': title.text.trim(),
          'discount_type': type,
          'discount_value': double.parse(value.text),
          'min_purchase': double.tryParse(minimum.text) ?? 0,
          'max_discount': double.tryParse(max.text),
          'usage_quota': int.tryParse(quota.text),
          'per_customer_limit': int.tryParse(perCustomer.text) ?? 1,
          'starts_at': starts.text.trim().isEmpty ? null : DateTime.parse(starts.text.trim()).toUtc().toIso8601String(),
          'ends_at': ends.text.trim().isEmpty ? null : DateTime.parse(ends.text.trim()).toUtc().toIso8601String(),
          'is_active': false,
          'created_by': _db.auth.currentUser!.id,
        });
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    code.dispose(); title.dispose(); value.dispose(); minimum.dispose(); max.dispose(); quota.dispose(); perCustomer.dispose(); starts.dispose(); ends.dispose();
  }

  Widget _promotions() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_promotions').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addPromotion, icon: const Icon(Icons.add), label: const Text('Tambah Promo'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['title'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['description'].toString() + ' • ' + r['discount_value'].toString()),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_promotions').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Future<void> addPromotion() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final value = TextEditingController();
    String type = 'percent';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, local) => AlertDialog(
      title: const Text('Tambah Promo'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama promo')),
        TextField(controller: description, decoration: const InputDecoration(labelText: 'Deskripsi')),
        DropdownButtonFormField<String>(value: type, items: const [
          DropdownMenuItem(value: 'percent', child: Text('Persentase')),
          DropdownMenuItem(value: 'fixed', child: Text('Nominal')),
        ], onChanged: (v) => local(() => type = v ?? 'percent')),
        TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai diskon')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    )));
    if (ok == true) {
      try {
        await _db.from('grocery_promotions').insert({
          'title': title.text.trim(),
          'description': description.text.trim(),
          'discount_type': type,
          'discount_value': double.parse(value.text),
          'is_active': false,
        });
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    title.dispose(); description.dispose(); value.dispose();
  }

  Widget _shipping() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_shipping_zones').select('*,grocery_shipping_rates(*)').order('name').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addZone, icon: const Icon(Icons.add), label: const Text('Tambah Wilayah'))),
        ...rows.map((zone) => Card(child: ExpansionTile(
          title: Text(zone['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(zone['city'].toString() + ' • ' + zone['district'].toString()),
          children: [
            ...((zone['grocery_shipping_rates'] as List?) ?? []).map((rate) => ListTile(
              title: Text(rate['courier_name'].toString() + ' ' + rate['service_name'].toString()),
              subtitle: Text(_rp(rate['base_fee'])),
              trailing: Switch(value: rate['is_active'] == true, onChanged: (v) async {
                await _db.from('grocery_shipping_rates').update({'is_active': v}).eq('id', rate['id']);
                await refresh();
              }),
            )),
            TextButton.icon(onPressed: () => addRate(zone), icon: const Icon(Icons.add), label: const Text('Tambah tarif')),
          ],
        ))),
      ]);
    },
  );

  Future<void> addZone() async {
    final name = TextEditingController();
    final city = TextEditingController();
    final district = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah Wilayah Ongkir'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama wilayah')),
        TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota')),
        TextField(controller: district, decoration: const InputDecoration(labelText: 'Kecamatan')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_shipping_zones').insert({'name': name.text.trim(), 'city': city.text.trim(), 'district': district.text.trim()});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); city.dispose(); district.dispose();
  }

  Future<void> addRate(Map<String, dynamic> zone) async {
    final courier = TextEditingController(text: 'Kurir Mitra Sidofast');
    final service = TextEditingController(text: 'Reguler');
    final fee = TextEditingController(text: '0');
    final perKg = TextEditingController(text: '0');
    final freeMin = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Tarif ' + zone['name'].toString()),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: courier, decoration: const InputDecoration(labelText: 'Kurir')),
        TextField(controller: service, decoration: const InputDecoration(labelText: 'Layanan')),
        TextField(controller: fee, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Ongkir dasar')),
        TextField(controller: perKg, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Biaya per kg')),
        TextField(controller: freeMin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Gratis ongkir minimum belanja')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_shipping_rates').insert({'zone_id': zone['id'], 'courier_name': courier.text.trim(), 'service_name': service.text.trim(), 'base_fee': double.parse(fee.text), 'per_kg_fee': double.tryParse(perKg.text) ?? 0, 'free_shipping_minimum': double.tryParse(freeMin.text)});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    courier.dispose(); service.dispose(); fee.dispose(); perKg.dispose(); freeMin.dispose();
  }

  Widget _suppliers() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_suppliers').select().order('name').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addSupplier, icon: const Icon(Icons.add), label: const Text('Tambah Pemasok'))),
        ...rows.map((r) => Card(child: ListTile(title: Text(r['name'].toString()), subtitle: Text(r['phone'].toString() + ' • ' + r['address'].toString())))),
      ]);
    },
  );

  Future<void> addSupplier() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final address = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah Pemasok'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama pemasok')),
        TextField(controller: phone, decoration: const InputDecoration(labelText: 'Telepon')),
        TextField(controller: address, decoration: const InputDecoration(labelText: 'Alamat')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_suppliers').insert({'name': name.text.trim(), 'phone': phone.text.trim(), 'address': address.text.trim()});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); phone.dispose(); address.dispose();
  }

  Widget _settings() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_admin_settings').select().order('setting_key').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(12), children: [
        const Card(child: ListTile(leading: Icon(Icons.settings), title: Text('Pengaturan operasional'), subtitle: Text('Perubahan tersimpan di database tanpa menerbitkan APK baru.'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['setting_key'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['description'].toString()),
          trailing: const Icon(Icons.edit),
          onTap: () => editSetting(r),
        ))),
      ]);
    },
  );

  Future<void> editSetting(Map<String, dynamic> row) async {
    final controller = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(row['setting_value']));
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Ubah ' + row['setting_key'].toString()),
      content: SizedBox(width: 520, child: TextField(controller: controller, maxLines: 14, decoration: const InputDecoration(border: OutlineInputBorder(), helperText: 'Masukkan objek JSON yang valid.'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        final value = jsonDecode(controller.text);
        if (value is! Map) throw Exception('Format harus berupa objek JSON.');
        await _db.from('grocery_admin_settings').update({
          'setting_value': value,
          'updated_by': _db.auth.currentUser!.id,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('setting_key', row['setting_key']);
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    controller.dispose();
  }
}), '');
        await _db.from('grocery_categories').insert({'name': name.text.trim(), 'slug': slug, 'description': description.text.trim(), 'sort_order': 100});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); description.dispose();
  }

  Widget _categories() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_categories').select().order('sort_order').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addCategory, icon: const Icon(Icons.add), label: const Text('Tambah Kategori'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['slug'].toString() + ' • ' + r['description'].toString()),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_categories').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Widget _stores()=>FutureBuilder<List<Map<String,dynamic>>>(
    future:_db.from('grocery_store_profiles').select().order('created_at',ascending:false).then((v)=>List<Map<String,dynamic>>.from(v)),
    builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Text(_err(snap.error!)));
      final rows=snap.data??[];
      return ListView(padding:const EdgeInsets.all(10),children:rows.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(r['store_name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(r['owner_name'].toString()+' • '+r['phone'].toString()),
        Text(r['address'].toString()+' • '+r['city'].toString()),
        DropdownButtonFormField<String>(value:['pending','approved','rejected'].contains(r['verification_status'])?r['verification_status']:'pending',decoration:const InputDecoration(labelText:'Verifikasi toko'),items:const[
          DropdownMenuItem(value:'pending',child:Text('Menunggu')),
          DropdownMenuItem(value:'approved',child:Text('Disetujui')),
          DropdownMenuItem(value:'rejected',child:Text('Ditolak')),
        ],onChanged:(v)async{if(v!=null){await _db.from('grocery_store_profiles').update({'verification_status':v,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',r['id']);await refresh();}}),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Akun toko aktif'),value:r['is_active']==true,onChanged:(v)async{await _db.from('grocery_store_profiles').update({'is_active':v,'updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',r['id']);await refresh();}),
      ])))).toList());
    },
  );

  Future<void> setOrder(Map<String, dynamic> row, String status) async {
    try {
      final setting = await _db.from('grocery_admin_settings').select('setting_value').eq('setting_key', 'order_workflow').maybeSingle();
      final workflow = Map<String, dynamic>.from(setting?['setting_value'] as Map? ?? {});
      final allowed = List<String>.from(workflow[row['order_status']] ?? []);
      if (!allowed.contains(status)) throw Exception('Transisi status ini belum diizinkan pada pengaturan alur pesanan.');
      await _db.from('grocery_orders').update({'order_status': status, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', row['id']);
      await _db.from('grocery_order_status_history').insert({
        'order_id': row['id'],
        'old_status': row['order_status'],
        'new_status': status,
        'changed_by': _db.auth.currentUser!.id,
      });
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  Future<void> setShipping(Map<String, dynamic> row, String status) async {
    try {
      await _db.from('grocery_orders').update({'shipping_status': status, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', row['id']);
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  Widget _orders() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_orders').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      const statuses = ['pending', 'confirmed', 'processing', 'packed', 'shipped', 'delivered', 'completed', 'cancelled', 'returned'];
      const shippingStatuses = ['awaiting_confirmation', 'processing', 'packed', 'shipped', 'delivered'];
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: rows.map((r) => Card(child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r['order_number'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(_rp(r['grand_total']) + ' • Pembayaran ' + r['payment_status'].toString()),
          Text(r['shipping_address_snapshot'].toString()),
          DropdownButtonFormField<String>(
            value: statuses.contains(r['order_status']) ? r['order_status'] : 'pending',
            decoration: const InputDecoration(labelText: 'Status pesanan'),
            items: statuses.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
            onChanged: (v) { if (v != null && v != r['order_status']) setOrder(r, v); },
          ),
          DropdownButtonFormField<String>(
            value: shippingStatuses.contains(r['shipping_status']) ? r['shipping_status'] : 'awaiting_confirmation',
            decoration: const InputDecoration(labelText: 'Status pengiriman'),
            items: shippingStatuses.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
            onChanged: (v) { if (v != null && v != r['shipping_status']) setShipping(r, v); },
          ),
        ]),
      ))).toList());
    },
  );

  Future<void> setReturn(Map<String,dynamic> row,String status) async {
    try {
      await _db.from('grocery_return_requests').update({
        'status':status,
        'reviewed_by':_db.auth.currentUser!.id,
        'reviewed_at':DateTime.now().toUtc().toIso8601String(),
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      }).eq('id',row['id']);
      await refresh();
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_err(e))));
    }
  }
  Widget _returns()=>FutureBuilder<List<Map<String,dynamic>>>(
    future:_db.from('grocery_return_requests').select().order('created_at',ascending:false).then((v)=>List<Map<String,dynamic>>.from(v)),
    builder:(context,snap){
      if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snap.hasError)return Center(child:Text(_err(snap.error!)));
      const statuses=['submitted','reviewing','approved','rejected','received','refunded','closed'];
      final rows=snap.data??[];
      return ListView(padding:const EdgeInsets.all(10),children:rows.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Pesanan '+r['order_id'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('Alasan: '+r['reason'].toString()),
        Text(r['description'].toString()),
        DropdownButtonFormField<String>(value:statuses.contains(r['status'])?r['status']:'submitted',decoration:const InputDecoration(labelText:'Status retur'),items:statuses.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v){if(v!=null&&v!=r['status'])setReturn(r,v);}),
      ])))).toList());
    },
  );

  Widget _vouchers() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_vouchers').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addVoucher, icon: const Icon(Icons.add), label: const Text('Buat Voucher'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['code'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['title'].toString() + ' • ' + r['discount_value'].toString() + (r['discount_type'] == 'percent' ? '%' : '') + ' • Min ' + _rp(r['min_purchase'])),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_vouchers').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Future<void> addVoucher() async {
    final code = TextEditingController();
    final title = TextEditingController();
    final value = TextEditingController();
    final minimum = TextEditingController(text: '0');
    final max = TextEditingController();
    final quota = TextEditingController();
    final perCustomer = TextEditingController(text: '1');
    final starts = TextEditingController();
    final ends = TextEditingController();
    String type = 'percent';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, local) => AlertDialog(
      title: const Text('Buat Voucher'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: code, decoration: const InputDecoration(labelText: 'Kode voucher')),
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama voucher')),
        DropdownButtonFormField<String>(value: type, items: const [
          DropdownMenuItem(value: 'percent', child: Text('Persentase')),
          DropdownMenuItem(value: 'fixed', child: Text('Nominal')),
        ], onChanged: (v) => local(() => type = v ?? 'percent')),
        TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai diskon')),
        TextField(controller: minimum, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum belanja')),
        TextField(controller: max, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Maksimum diskon')),
        TextField(controller: quota, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kuota total')),
        TextField(controller: perCustomer, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Batas per pelanggan')),
        TextField(controller: starts, decoration: const InputDecoration(labelText: 'Mulai berlaku (ISO, opsional)')),
        TextField(controller: ends, decoration: const InputDecoration(labelText: 'Berakhir (ISO, opsional)')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    )));
    if (ok == true) {
      try {
        await _db.from('grocery_vouchers').insert({
          'code': code.text.trim().toUpperCase(),
          'title': title.text.trim(),
          'discount_type': type,
          'discount_value': double.parse(value.text),
          'min_purchase': double.tryParse(minimum.text) ?? 0,
          'max_discount': double.tryParse(max.text),
          'usage_quota': int.tryParse(quota.text),
          'per_customer_limit': int.tryParse(perCustomer.text) ?? 1,
          'starts_at': starts.text.trim().isEmpty ? null : DateTime.parse(starts.text.trim()).toUtc().toIso8601String(),
          'ends_at': ends.text.trim().isEmpty ? null : DateTime.parse(ends.text.trim()).toUtc().toIso8601String(),
          'is_active': false,
          'created_by': _db.auth.currentUser!.id,
        });
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    code.dispose(); title.dispose(); value.dispose(); minimum.dispose(); max.dispose(); quota.dispose(); perCustomer.dispose(); starts.dispose(); ends.dispose();
  }

  Widget _promotions() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_promotions').select().order('created_at', ascending: false).then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addPromotion, icon: const Icon(Icons.add), label: const Text('Tambah Promo'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['title'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['description'].toString() + ' • ' + r['discount_value'].toString()),
          trailing: Switch(value: r['is_active'] == true, onChanged: (v) async {
            await _db.from('grocery_promotions').update({'is_active': v}).eq('id', r['id']);
            await refresh();
          }),
        ))),
      ]);
    },
  );

  Future<void> addPromotion() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final value = TextEditingController();
    String type = 'percent';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, local) => AlertDialog(
      title: const Text('Tambah Promo'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama promo')),
        TextField(controller: description, decoration: const InputDecoration(labelText: 'Deskripsi')),
        DropdownButtonFormField<String>(value: type, items: const [
          DropdownMenuItem(value: 'percent', child: Text('Persentase')),
          DropdownMenuItem(value: 'fixed', child: Text('Nominal')),
        ], onChanged: (v) => local(() => type = v ?? 'percent')),
        TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai diskon')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    )));
    if (ok == true) {
      try {
        await _db.from('grocery_promotions').insert({
          'title': title.text.trim(),
          'description': description.text.trim(),
          'discount_type': type,
          'discount_value': double.parse(value.text),
          'is_active': false,
        });
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    title.dispose(); description.dispose(); value.dispose();
  }

  Widget _shipping() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_shipping_zones').select('*,grocery_shipping_rates(*)').order('name').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addZone, icon: const Icon(Icons.add), label: const Text('Tambah Wilayah'))),
        ...rows.map((zone) => Card(child: ExpansionTile(
          title: Text(zone['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(zone['city'].toString() + ' • ' + zone['district'].toString()),
          children: [
            ...((zone['grocery_shipping_rates'] as List?) ?? []).map((rate) => ListTile(
              title: Text(rate['courier_name'].toString() + ' ' + rate['service_name'].toString()),
              subtitle: Text(_rp(rate['base_fee'])),
              trailing: Switch(value: rate['is_active'] == true, onChanged: (v) async {
                await _db.from('grocery_shipping_rates').update({'is_active': v}).eq('id', rate['id']);
                await refresh();
              }),
            )),
            TextButton.icon(onPressed: () => addRate(zone), icon: const Icon(Icons.add), label: const Text('Tambah tarif')),
          ],
        ))),
      ]);
    },
  );

  Future<void> addZone() async {
    final name = TextEditingController();
    final city = TextEditingController();
    final district = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah Wilayah Ongkir'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama wilayah')),
        TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota')),
        TextField(controller: district, decoration: const InputDecoration(labelText: 'Kecamatan')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_shipping_zones').insert({'name': name.text.trim(), 'city': city.text.trim(), 'district': district.text.trim()});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); city.dispose(); district.dispose();
  }

  Future<void> addRate(Map<String, dynamic> zone) async {
    final courier = TextEditingController(text: 'Kurir Mitra Sidofast');
    final service = TextEditingController(text: 'Reguler');
    final fee = TextEditingController(text: '0');
    final perKg = TextEditingController(text: '0');
    final freeMin = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Tarif ' + zone['name'].toString()),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: courier, decoration: const InputDecoration(labelText: 'Kurir')),
        TextField(controller: service, decoration: const InputDecoration(labelText: 'Layanan')),
        TextField(controller: fee, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Ongkir dasar')),
        TextField(controller: perKg, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Biaya per kg')),
        TextField(controller: freeMin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Gratis ongkir minimum belanja')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_shipping_rates').insert({'zone_id': zone['id'], 'courier_name': courier.text.trim(), 'service_name': service.text.trim(), 'base_fee': double.parse(fee.text), 'per_kg_fee': double.tryParse(perKg.text) ?? 0, 'free_shipping_minimum': double.tryParse(freeMin.text)});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    courier.dispose(); service.dispose(); fee.dispose(); perKg.dispose(); freeMin.dispose();
  }

  Widget _suppliers() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_suppliers').select().order('name').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(10), children: [
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: addSupplier, icon: const Icon(Icons.add), label: const Text('Tambah Pemasok'))),
        ...rows.map((r) => Card(child: ListTile(title: Text(r['name'].toString()), subtitle: Text(r['phone'].toString() + ' • ' + r['address'].toString())))),
      ]);
    },
  );

  Future<void> addSupplier() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final address = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah Pemasok'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama pemasok')),
        TextField(controller: phone, decoration: const InputDecoration(labelText: 'Telepon')),
        TextField(controller: address, decoration: const InputDecoration(labelText: 'Alamat')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        await _db.from('grocery_suppliers').insert({'name': name.text.trim(), 'phone': phone.text.trim(), 'address': address.text.trim()});
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    name.dispose(); phone.dispose(); address.dispose();
  }

  Widget _settings() => FutureBuilder<List<Map<String, dynamic>>>(
    future: _db.from('grocery_admin_settings').select().order('setting_key').then((v) => List<Map<String, dynamic>>.from(v)),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(_err(snap.error!)));
      final rows = snap.data ?? [];
      return ListView(padding: const EdgeInsets.all(12), children: [
        const Card(child: ListTile(leading: Icon(Icons.settings), title: Text('Pengaturan operasional'), subtitle: Text('Perubahan tersimpan di database tanpa menerbitkan APK baru.'))),
        ...rows.map((r) => Card(child: ListTile(
          title: Text(r['setting_key'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(r['description'].toString()),
          trailing: const Icon(Icons.edit),
          onTap: () => editSetting(r),
        ))),
      ]);
    },
  );

  Future<void> editSetting(Map<String, dynamic> row) async {
    final controller = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(row['setting_value']));
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Ubah ' + row['setting_key'].toString()),
      content: SizedBox(width: 520, child: TextField(controller: controller, maxLines: 14, decoration: const InputDecoration(border: OutlineInputBorder(), helperText: 'Masukkan objek JSON yang valid.'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (ok == true) {
      try {
        final value = jsonDecode(controller.text);
        if (value is! Map) throw Exception('Format harus berupa objek JSON.');
        await _db.from('grocery_admin_settings').update({
          'setting_value': value,
          'updated_by': _db.auth.currentUser!.id,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('setting_key', row['setting_key']);
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
      }
    }
    controller.dispose();
  }
}