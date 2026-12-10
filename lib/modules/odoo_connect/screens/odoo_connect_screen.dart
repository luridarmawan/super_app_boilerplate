import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import '../../module_registry.dart';

/// `MODULE_ODOO_CONNECT_LABEL_VISIBLE`: tampilkan label server, database, versi, dan level di
/// kartu user. Baku true; hanya nilai `false` yang menyembunyikannya.
bool get odooConnectLabelVisible {
  if (!dotenv.isInitialized) return true;
  final value = (dotenv.env['MODULE_ODOO_CONNECT_LABEL_VISIBLE'] ?? '')
      .replaceAll(RegExp('["\']'), '')
      .trim()
      .toLowerCase();
  return value != 'false';
}

/// Server Odoo yang sedang dipakai dan aplikasi Odoo yang bisa diakses user yang login.
///
/// Daftarnya adalah menu utama yang ditampilkan Odoo untuk user ini, jadi sudah disaring
/// menurut hak aksesnya: user lain di server yang sama bisa melihat daftar yang berbeda.
class OdooConnectScreen extends StatefulWidget {
  const OdooConnectScreen({super.key});

  @override
  State<OdooConnectScreen> createState() => _OdooConnectScreenState();
}

class _OdooConnectScreenState extends State<OdooConnectScreen> {
  final _odoo = OdooClient.instance;
  final _search = TextEditingController();
  List<OdooApp> _apps = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// [refresh] true: tanyakan ulang ke server, mis. setelah admin mengubah hak akses.
  Future<void> _load({bool refresh = false}) async {
    if (refresh) _odoo.clearAccessCache();
    setState(() {
      _loading = _apps.isEmpty;
      _error = null;
    });
    try {
      final apps = await _odoo.userApps();
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (e is OdooException) {
          // Sesi berakhir: aplikasi sudah diarahkan ke layar login.
          _error = e.isSessionExpired ? null : e.message;
        } else if (e is DioException) {
          _error = 'Cannot reach the Odoo server. Check your connection.';
        } else {
          _error = e.toString();
        }
      });
    }
  }

  List<OdooApp> get _visible {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _apps;
    return [
      for (final app in _apps)
        if (app.name.toLowerCase().contains(query) || app.module.toLowerCase().contains(query)) app,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final apps = _visible;
    return Scaffold(
      appBar: AppBar(title: const Text('Odoo Connect')),
      // Isi tidak boleh tertutup bilah navigasi sistem di bawah layar.
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () => _load(refresh: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(child: _ServerCard(session: _odoo.session)),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Apps you can access',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (!_loading && _error == null)
                        Text(
                          '${apps.length}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_apps.length > 8)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  sliver: SliverToBoxAdapter(
                    child: SearchBar(
                      controller: _search,
                      hintText: 'Search apps',
                      leading: const Icon(Icons.search),
                      elevation: const WidgetStatePropertyAll(0),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
              if (_loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _Message(
                    icon: Icons.cloud_off,
                    text: _error!,
                    action: FilledButton(onPressed: _load, child: const Text('Retry')),
                  ),
                )
              else if (apps.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _Message(
                    icon: Icons.apps_outage,
                    text: _apps.isEmpty
                        ? 'This account has no Odoo apps available.'
                        : 'No apps match your search.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 130,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      // Tinggi tetap, bukan rasio: ikon 48 + jarak dan padding 32, lalu tiga baris
                      // teks (nama dua baris + nama modul) yang ikut ukuran huruf perangkat.
                      mainAxisExtent: 80 + MediaQuery.textScalerOf(context).scale(64),
                    ),
                    itemCount: apps.length,
                    itemBuilder: (context, index) {
                      final app = apps[index];
                      return _AppTile(
                        app: app,
                        // Rute modul aplikasi ini yang menangani aplikasi Odoo tersebut, bila ada.
                        route: ModuleRegistry.odooAppRoute(app.module, menuId: app.id),
                        dedicated: ModuleRegistry.hasDedicatedOdooApp(app.module),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Server, database, versi, dan peran user yang sedang login.
class _ServerCard extends StatelessWidget {
  const _ServerCard({required this.session});

  final OdooSession? session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = session;
    if (s == null) {
      return const Card(
        child: ListTile(leading: Icon(Icons.link_off), title: Text('Not signed in to Odoo')),
      );
    }
    final role = s.isSystem
        ? 'Administrator'
        : s.isInternalUser
        ? 'Internal user'
        : 'Portal user';
    final host = Uri.tryParse(s.baseUrl)?.host ?? s.baseUrl;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  child: ClipOval(
                    child: OdooImage.record(
                      'res.users',
                      s.uid,
                      field: 'avatar_128',
                      width: 48,
                      height: 48,
                      fallback: const Icon(Icons.person),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name ?? s.login ?? '',
                        style: theme.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (s.login != null)
                        Text(
                          s.login!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (odooConnectLabelVisible) ...[
              const SizedBox(height: 12),
              // Satu baris; digulir ke samping bila tidak muat.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    _InfoChip(icon: Icons.dns_outlined, label: host),
                    _InfoChip(icon: Icons.storage_outlined, label: s.db),
                    _InfoChip(icon: Icons.verified_outlined, label: 'Odoo ${s.major}'),
                    _InfoChip(icon: Icons.badge_outlined, label: role),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}

/// Satu aplikasi Odoo: ikon modulnya, nama, dan nama teknis modul. Diketuk untuk membuka
/// modulnya di aplikasi ini ([route]); yang belum punya modul hanya memberi tahu.
class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, this.route, this.dedicated = false});

  final OdooApp app;
  final String? route;

  /// True bila [route] milik modul khusus aplikasi ini, bukan viewer generik.
  final bool dedicated;

  void _open(BuildContext context) {
    final target = route;
    if (target != null) {
      context.push(target);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${app.name} is not available in this app yet.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placeholder = Icon(Icons.widgets_outlined, size: 32, color: theme.colorScheme.primary);
    final iconPath = app.iconPath;
    final iconBytes = app.iconBytes;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      // Aplikasi yang punya modul khusus diberi garis tepi agar terlihat berbeda.
      shape: !dedicated
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.primary, width: 1.5),
            ),
      child: InkWell(
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  // Ikon yang ikut dikirim bersama menu dipakai langsung; selebihnya diunduh.
                  child: iconBytes != null
                      ? Image.memory(
                          iconBytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stack) => placeholder,
                        )
                      : iconPath == null
                      ? placeholder
                      : OdooImage(url: iconPath, fit: BoxFit.contain, fallback: placeholder),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                app.name,
                style: theme.textTheme.labelLarge,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (app.module.isNotEmpty)
                Text(
                  app.module,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}
