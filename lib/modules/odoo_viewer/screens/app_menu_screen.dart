import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import 'viewer_common.dart';

/// Menu sebuah aplikasi Odoo: submenu dan layar yang bisa dibuka.
///
/// Menu yang membuka daftar/form sebuah model bisa diketuk. Jenis lain (laporan, dashboard,
/// layar khusus) ditampilkan redup karena tidak didukung viewer ini.
class OdooAppMenuScreen extends StatefulWidget {
  const OdooAppMenuScreen({super.key, required this.menuId});

  final int menuId;

  @override
  State<OdooAppMenuScreen> createState() => _OdooAppMenuScreenState();
}

class _OdooAppMenuScreenState extends State<OdooAppMenuScreen> {
  OdooMenuTree? _tree;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final tree = await OdooClient.instance.loadMenus();
      if (mounted) setState(() => _tree = tree);
    } catch (e) {
      if (mounted) setState(() => _error = viewerErrorMessage(e));
    }
  }

  void _open(OdooMenu menu) {
    context.push(
      Uri(
        path: '/odoo-view/action/${menu.actionId}',
        queryParameters: {'title': menu.name},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tree = _tree;
    final app = tree?[widget.menuId];
    return Scaffold(
      appBar: AppBar(title: Text(app?.name ?? 'Odoo')),
      // Isi tidak boleh tertutup bilah navigasi sistem di bawah layar.
      body: SafeArea(
        top: false,
        child: _error != null
            ? ViewerMessage(icon: Icons.cloud_off, text: _error!, onRetry: _load)
            : tree == null
            ? const Center(child: CircularProgressIndicator())
            : app == null
            ? const ViewerMessage(
                icon: Icons.block,
                text: 'This app is not available for your account.',
              )
            : _buildMenu(tree, app),
      ),
    );
  }

  Widget _buildMenu(OdooMenuTree tree, OdooMenu app) {
    final children = tree.childrenOf(app.id);
    final tiles = <Widget>[
      // Aplikasi yang langsung membuka layar tanpa submenu (mis. Discuss, Calendar).
      if (app.actionId != null) _leaf(app, depth: 0),
      for (final child in children) ..._entries(tree, child, depth: 0),
    ];
    if (tiles.isEmpty) {
      return const ViewerMessage(icon: Icons.menu_open, text: 'This app has no menus.');
    }
    return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: tiles);
  }

  /// Menu berisi submenu menjadi judul kelompok; menu ber-action menjadi baris.
  List<Widget> _entries(OdooMenuTree tree, OdooMenu menu, {required int depth}) {
    final children = tree.childrenOf(menu.id);
    if (children.isEmpty) return [_leaf(menu, depth: depth)];
    final theme = Theme.of(context);
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(16.0 + depth * 16, 16, 16, 4),
        child: Text(
          menu.name,
          style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
        ),
      ),
      if (menu.actionId != null) _leaf(menu, depth: depth + 1),
      for (final child in children) ..._entries(tree, child, depth: depth + 1),
    ];
  }

  Widget _leaf(OdooMenu menu, {required int depth}) {
    final supported = menu.opensWindow;
    return ListTile(
      contentPadding: EdgeInsets.only(left: 16.0 + depth * 16, right: 16),
      leading: Icon(supported ? Icons.list_alt : Icons.block),
      title: Text(menu.name),
      subtitle: supported ? null : const Text('Not supported in the viewer'),
      trailing: supported ? const Icon(Icons.chevron_right) : null,
      enabled: supported,
      onTap: supported ? () => _open(menu) : null,
    );
  }
}
