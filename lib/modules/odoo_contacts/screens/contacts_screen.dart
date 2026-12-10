import 'dart:async';

import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

/// Odoo mengirim `false` untuk kolom teks yang kosong.
String odooText(dynamic value) => value is String ? value : '';

/// Pesan yang layak tampil dari kegagalan pemanggilan Odoo.
String odooErrorMessage(Object error) {
  if (error is OdooException) return error.message;
  if (error is DioException) return 'Cannot reach the Odoo server. Check your connection.';
  return error.toString();
}

/// Daftar kontak Odoo dengan pencarian dan muat-lanjut saat digulir.
class OdooContactsScreen extends StatefulWidget {
  const OdooContactsScreen({super.key});

  @override
  State<OdooContactsScreen> createState() => _OdooContactsScreenState();
}

class _OdooContactsScreenState extends State<OdooContactsScreen> {
  static const int _pageSize = 30;

  final _odoo = OdooClient.instance;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final List<Map<String, dynamic>> _rows = [];
  Timer? _debounce;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  // Tombol tambah hanya tampil bila user boleh membuat kontak.
  bool _canCreate = false;
  // Jawaban dari pencarian lama diabaikan.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _reload();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    try {
      final allowed = await _odoo.can('res.partner', 'create');
      if (mounted) setState(() => _canCreate = allowed);
    } catch (_) {
      // Tanpa jawaban, tombol tetap tersembunyi.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  List<dynamic> get _domain {
    final query = _search.text.trim();
    if (query.isEmpty) return const [];
    return [
      '|',
      '|',
      ['name', 'ilike', query],
      ['email', 'ilike', query],
      ['phone', 'ilike', query],
    ];
  }

  Future<void> _reload() {
    _generation++;
    _rows.clear();
    _hasMore = true;
    _loading = false;
    return _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _odoo.searchRead(
        'res.partner',
        domain: _domain,
        fields: ['name', 'email', 'phone', 'city', 'is_company'],
        limit: _pageSize,
        offset: _rows.length,
        order: 'name asc, id asc',
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _rows.addAll(page);
        _hasMore = page.length == _pageSize;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        // Sesi berakhir: aplikasi sudah diarahkan ke layar login.
        _error = e is OdooException && e.isSessionExpired ? null : odooErrorMessage(e);
      });
    }
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) _loadMore();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _reload);
  }

  Future<void> _open(String location) async {
    final changed = await context.push<bool>(location);
    if (changed == true && mounted) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Odoo Contacts'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              controller: _search,
              hintText: 'Search name, email or phone',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              onChanged: _onSearchChanged,
            ),
          ),
        ),
      ),
      floatingActionButton: _canCreate
          ? FloatingActionButton(
              onPressed: () => _open('/odoo-contacts/new'),
              tooltip: 'New contact',
              child: const Icon(Icons.person_add_alt_1),
            )
          : null,
      // Isi tidak boleh tertutup bilah navigasi sistem di bawah layar.
      body: SafeArea(
        top: false,
        child: RefreshIndicator(onRefresh: _reload, child: _buildBody(theme)),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_rows.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      // ListView agar tarik-untuk-muat-ulang tetap bisa dipakai saat kosong.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          Icon(
            _error == null ? Icons.person_search : Icons.cloud_off,
            size: 56,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(_error ?? 'No contacts found', textAlign: TextAlign.center),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Center(
              child: FilledButton(onPressed: _reload, child: const Text('Retry')),
            ),
          ],
        ],
      );
    }
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: _rows.length + 1,
      itemBuilder: (context, index) {
        if (index == _rows.length) return _buildFooter();
        return _ContactTile(
          row: _rows[index],
          onTap: () => _open('/odoo-contacts/${_rows[index]['id']}'),
        );
      },
    );
  }

  Widget _buildFooter() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return ListTile(
        leading: const Icon(Icons.error_outline),
        title: Text(_error!),
        trailing: TextButton(onPressed: _loadMore, child: const Text('Retry')),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({required this.row, required this.onTap});

  final Map<String, dynamic> row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCompany = row['is_company'] == true;
    final details = [
      odooText(row['email']),
      odooText(row['phone']),
      odooText(row['city']),
    ].where((text) => text.isNotEmpty).join(' · ');
    final placeholder = Icon(isCompany ? Icons.business : Icons.person);
    return ListTile(
      leading: CircleAvatar(
        child: ClipOval(
          child: OdooImage.record(
            'res.partner',
            row['id'] as int,
            field: 'avatar_128',
            width: 40,
            height: 40,
            fallback: placeholder,
          ),
        ),
      ),
      title: Text(odooText(row['name']), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: details.isEmpty
          ? null
          : Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
