import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminPayLaterLimitsPage extends StatefulWidget {
  const AdminPayLaterLimitsPage({super.key});
  @override State<AdminPayLaterLimitsPage> createState() => _AdminPayLaterLimitsPageState();
}

class _AdminPayLaterLimitsPageState extends State<AdminPayLaterLimitsPage> {
  final _db = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future;
  static final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  @override void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final approvals = List<Map<String, dynamic>>.from(
      await _db.from('customer_verifications').select('customer_id')
        .eq('status', 'approved'),
    );
    final ids = approvals.map((row) => row['customer_id'].toString()).toSet().toList();
    if (ids.isEmpty) return [];
    final users = List<Map<String, dynamic>>.from(
      await _db.from('profiles').select('id,full_name,phone,created_at')
        .eq('role', 'customer').inFilter('id', ids)
        .order('created_at', ascending: false),
    );
    if (users.isEmpty) return users;
    final accounts = List<Map<String, dynamic>>.from(
      await _db.from('paylater_accounts')
        .select('customer_id,credit_limit,used_limit,status,source,updated_at')
        .inFilter('customer_id', ids),
    );
    final byId = {for (final a in accounts) a['customer_id'].toString(): a};
    for (final user in users) {
      user['paylater'] = byId[user['id'].toString()];
    }
    return users;
  }

  Future<void> _edit(Map<String, dynamic> user) async {
    final account = user['paylater'] as Map<String, dynamic>?;
    final used = (account?['used_limit'] as num?)?.toDouble() ?? 0;
    final controller = TextEditingController(
      text: ((account?['credit_limit'] as num?) ?? 0).toStringAsFixed(0),
    );
    var active = (account?['status'] ?? 'active') == 'active';
    String? error;
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Atur Limit PayLater'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text((user['full_name'] ?? 'Pelanggan').toString(),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: const TextInputType.numberWithOptions(decimal: false),
                decoration: const InputDecoration(
                  labelText: 'Limit kredit (Rp)',
                  hintText: 'Contoh: 5000000',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Text('Limit terpakai: ${_money.format(used)}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Akun PayLater aktif'),
                value: active,
                onChanged: (v) => setDialogState(() => active = v),
              ),
              if (error != null) Text(error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Batal')),
            FilledButton(onPressed: () {
              final limit = double.tryParse(controller.text.trim().replaceAll(',', '.'));
              if (limit == null || limit < 0) {
                setDialogState(() => error = 'Masukkan limit yang valid.');
                return;
              }
              if (limit < used) {
                setDialogState(() => error = 'Limit tidak boleh lebih kecil dari limit yang sedang terpakai.');
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('Simpan Limit')),
          ],
        ),
      ),
    );
    if (save == true) {
      try {
        await _db.from('paylater_accounts').upsert({
          'customer_id': user['id'],
          'credit_limit': double.parse(controller.text.trim().replaceAll(',', '.')),
          'used_limit': used,
          'status': active ? 'active' : 'suspended',
          'source': 'admin_assigned',
          'assigned_by': _db.auth.currentUser!.id,
          'assigned_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'customer_id');
        if (mounted) {
          setState(() => _future = _load());
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Limit PayLater berhasil diperbarui.')),
          );
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Limit belum dapat disimpan: $e')),
        );
      }
    }
    controller.dispose();
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(child: TextButton.icon(
          onPressed: () => setState(() => _future = _load()),
          icon: const Icon(Icons.refresh), label: const Text('Muat ulang data pelanggan'),
        ));
      }
      final users = snapshot.data ?? [];
      return RefreshIndicator(
        onRefresh: () async { setState(() => _future = _load()); await _future; },
        child: ListView(padding: const EdgeInsets.all(14), children: [
          const Card(color: Color(0xFFEAF4FF), child: Padding(
            padding: EdgeInsets.all(14),
            child: Text('Admin mengatur limit setiap pelanggan. Pelanggan tidak dapat menaikkan limit sendiri. Limit awal Rp5.000.000 diberikan satu kali kepada akun yang telah disetujui sebelum migrasi Beta.',
              style: TextStyle(fontSize: 12, height: 1.45)),
          )),
          Text('Daftar pelanggan (${users.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          const SizedBox(height: 8),
          if (users.isEmpty) const Text('Belum ada akun pelanggan.'),
          ...users.map((user) {
            final account = user['paylater'] as Map<String, dynamic>?;
            final limit = (account?['credit_limit'] as num?)?.toDouble() ?? 0;
            final used = (account?['used_limit'] as num?)?.toDouble() ?? 0;
            final available = limit - used;
            final active = (account?['status'] ?? 'active') == 'active';
            return Card(
              margin: const EdgeInsets.only(bottom: 9),
              child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const CircleAvatar(child: Icon(Icons.person_outline)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((user['full_name'] ?? 'Pelanggan').toString(),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text((user['phone'] ?? '-').toString(),
                          style: const TextStyle(color: Colors.black54, fontSize: 12)),
                    ])),
                    IconButton(onPressed: () => _edit(user),
                      tooltip: 'Atur limit', icon: const Icon(Icons.edit_outlined)),
                  ]),
                  const Divider(),
                  _value('Limit disetujui', _money.format(limit)),
                  _value('Limit terpakai', _money.format(used)),
                  _value('Sisa limit', _money.format(available < 0 ? 0 : available),
                      bold: true),
                  Align(alignment: Alignment.centerLeft, child: Chip(
                    label: Text(account == null ? 'Belum diberi limit' : active ? 'Aktif' : 'Ditangguhkan'),
                    backgroundColor: account == null ? Colors.orange.shade50 : active ? Colors.green.shade50 : Colors.red.shade50,
                  )),
                ],
              )),
            );
          }),
        ]),
      );
    },
  );

  Widget _value(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontSize: 12,
          fontWeight: bold ? FontWeight.w800 : FontWeight.normal))),
      Text(value, style: TextStyle(fontSize: 12,
          fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
    ]),
  );
}
