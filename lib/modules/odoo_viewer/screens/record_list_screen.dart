import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import '../field_format.dart';
import '../view_arch.dart';
import 'viewer_common.dart';

/// Daftar record sebuah action Odoo, digambar dari definisi tampilan daftarnya.
///
/// Kolom mengikuti tampilan daftar Odoo: kolom pertama menjadi judul baris, tiga berikutnya
/// menjadi keterangan. Filter bawaan action (domain dan `search_default_*`) ikut diterapkan.
class OdooRecordListScreen extends StatefulWidget {
  const OdooRecordListScreen({super.key, required this.actionId, this.title});

  final int actionId;
  final String? title;

  @override
  State<OdooRecordListScreen> createState() => _OdooRecordListScreenState();
}

class _OdooRecordListScreenState extends State<OdooRecordListScreen> {
  static const int _pageSize = 40;

  final _odoo = OdooClient.instance;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  OdooAction? _action;
  OdooViews? _views;
  List<ViewField> _columns = const [];
  List<dynamic> _baseDomain = const [];
  List<String> _skipped = const [];
  Map<String, dynamic> _spec = const {};

  final List<Map<String, dynamic>> _rows = [];
  int _total = 0;
  bool _preparing = true;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  String? _unsupported;
  // Jawaban dari pencarian lama diabaikan.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) _loadMore();
    });
    _prepare();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Muat action dan definisi tampilannya, lalu halaman pertama.
  Future<void> _prepare() async {
    setState(() {
      _preparing = true;
      _error = null;
      _unsupported = null;
    });
    try {
      final action = await _odoo.loadAction(widget.actionId);
      if (!mounted) return;
      if (!action.isWindow || action.resModel.isEmpty) {
        setState(() {
          _action = action;
          _preparing = false;
          _unsupported = 'This kind of screen is not supported in the viewer.';
        });
        return;
      }
      // Tanpa tampilan daftar maupun kanban (form pengaturan, grafik, pivot): tidak ada
      // daftar record yang bisa ditampilkan.
      if (!action.hasView('list') && !action.hasView('tree') && !action.hasView('kanban')) {
        setState(() {
          _action = action;
          _preparing = false;
          _unsupported = 'This screen has no record list (settings, charts or reports).';
        });
        return;
      }
      final listId = action.viewId('list') ?? action.viewId('tree');
      final views = await _odoo.getViews(action.resModel, [
        (id: listId, type: 'list'),
        (id: action.searchViewId, type: 'search'),
      ]);
      if (!mounted) return;

      final columns = [
        for (final column in parseListColumns(views.archs['list'] ?? ''))
          if (_showable(column, views)) column,
      ];
      final session = _odoo.session;
      final skipped = <String>[];
      final domain = actionDomain(
        domain: action.domain,
        context: action.context,
        searchFilters: parseSearchFilters(views.archs['search'] ?? ''),
        env: {
          'uid': session?.uid,
          'allowed_company_ids': [?session?.companyId],
          'context': session?.context ?? const <String, dynamic>{},
        },
        skipped: skipped,
      );
      setState(() {
        _action = action;
        _views = views;
        _columns = columns;
        _baseDomain = domain;
        _skipped = skipped;
        _spec = buildSpecification({'display_name', for (final c in columns) c.name}, views.fields);
        _preparing = false;
      });
      await _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _error = viewerErrorMessage(e);
      });
    }
  }

  /// Kolom yang bisa ditulis sebagai teks di baris daftar.
  bool _showable(ViewField column, OdooViews views) {
    final type = views.fields[column.name]?['type'];
    if (type == null || type == 'binary' || type == 'one2many') return false;
    // Widget khusus tanpa nilai teks (aktivitas, tombol, pegangan urutan).
    const skipWidgets = {'list_activity', 'handle', 'image', 'priority', 'color_picker'};
    return !skipWidgets.contains(column.widget);
  }

  List<dynamic> get _domain {
    final query = _search.text.trim();
    if (query.isEmpty) return _baseDomain;
    return [
      ..._baseDomain,
      ['display_name', 'ilike', query],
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
    final action = _action;
    if (action == null || _views == null || _loading || !_hasMore) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _odoo.webSearchRead(
        action.resModel,
        specification: _spec,
        domain: _domain,
        limit: _pageSize,
        offset: _rows.length,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _rows.addAll(page.records);
        _total = page.length;
        _hasMore = page.records.length == _pageSize;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = viewerErrorMessage(e);
      });
    }
  }

  void _openRecord(Map<String, dynamic> row) {
    final action = _action!;
    final formId = action.viewId('form');
    context.push(
      Uri(
        path: '/odoo-view/record/${action.resModel}/${row['id']}',
        queryParameters: {if (formId != null) 'view': '$formId'},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title ?? _action?.name ?? 'Odoo';
    final ready = !_preparing && _unsupported == null && _views != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        bottom: ready
            ? PreferredSize(
                preferredSize: const Size.fromHeight(64),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SearchBar(
                    controller: _search,
                    hintText: 'Search',
                    leading: const Icon(Icons.search),
                    elevation: const WidgetStatePropertyAll(0),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 400), _reload);
                    },
                  ),
                ),
              )
            : null,
      ),
      // Isi tidak boleh tertutup bilah navigasi sistem di bawah layar.
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_preparing) return const Center(child: CircularProgressIndicator());
    if (_unsupported != null) return ViewerMessage(icon: Icons.block, text: _unsupported!);
    if (_views == null) {
      return ViewerMessage(
        icon: Icons.cloud_off,
        text: _error ?? 'Could not load this screen.',
        onRetry: _prepare,
      );
    }
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: _rows.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) return _buildHeader(theme);
          if (index == _rows.length + 1) return _buildFooter();
          return _buildRow(theme, _rows[index - 1]);
        },
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!(_loading && _rows.isEmpty))
            Text(
              '$_total record(s)',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          // Filter yang tidak bisa dihitung tidak diterapkan; daftar bisa lebih luas dari Odoo.
          if (_skipped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Not applied: ${_skipped.join(', ')}. This list may show more records than Odoo.',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow(ThemeData theme, Map<String, dynamic> row) {
    final fields = _views!.fields;
    String text(ViewField column) => formatValue(row[column.name], fields[column.name]);
    String label(ViewField column) =>
        column.label ?? fields[column.name]?['string']?.toString() ?? column.name;

    var title = '';
    final details = <String>[];
    for (final column in _columns) {
      final value = text(column);
      if (value.isEmpty) continue;
      if (title.isEmpty) {
        title = value;
      } else if (details.length < 3) {
        details.add('${label(column)}: ${value.replaceAll('\n', ' ')}');
      }
    }
    if (title.isEmpty) title = row['display_name'] is String ? row['display_name'] as String : '';
    return ListTile(
      title: Text(
        title.isEmpty ? '#${row['id']}' : title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: details.isEmpty
          ? null
          : Text(details.join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis),
      isThreeLine: details.length > 1,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openRecord(row),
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
    if (_rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 64),
        child: ViewerMessage(icon: Icons.inbox_outlined, text: 'No records'),
      );
    }
    return const SizedBox.shrink();
  }
}
