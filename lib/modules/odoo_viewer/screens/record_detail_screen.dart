import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import '../field_format.dart';
import '../view_arch.dart';
import 'viewer_common.dart';

/// Detail satu record (baca saja), digambar dari definisi tampilan form Odoo.
///
/// Grup dan tab form menjadi kartu berurutan. Field yang disembunyikan kondisi `invisible` dan
/// field yang kosong tidak ditampilkan.
class OdooRecordDetailScreen extends StatefulWidget {
  const OdooRecordDetailScreen({super.key, required this.model, required this.id, this.viewId});

  final String model;
  final int id;

  /// Tampilan form yang dipakai action; null untuk tampilan form baku model.
  final int? viewId;

  @override
  State<OdooRecordDetailScreen> createState() => _OdooRecordDetailScreenState();
}

class _OdooRecordDetailScreenState extends State<OdooRecordDetailScreen> {
  final _odoo = OdooClient.instance;
  OdooViews? _views;
  FormLayout? _layout;
  Map<String, dynamic>? _record;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final views =
          _views ?? await _odoo.getViews(widget.model, [(id: widget.viewId, type: 'form')]);
      final layout = _layout ?? parseFormLayout(views.archs['form'] ?? '');
      final record = await _odoo.webRead(
        widget.model,
        widget.id,
        specification: buildSpecification({'display_name', ...layout.fieldNames}, views.fields),
      );
      if (!mounted) return;
      setState(() {
        _views = views;
        _layout = layout;
        _record = record;
        _loading = false;
        if (record == null) _error = 'This record no longer exists.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = viewerErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = _record;
    final name = record?['display_name'];
    return Scaffold(
      appBar: AppBar(title: Text(name is String && name.isNotEmpty ? name : 'Detail')),
      // Isi tidak boleh tertutup bilah navigasi sistem di bawah layar.
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : record == null
            ? ViewerMessage(
                icon: Icons.cloud_off,
                text: _error ?? 'Could not load this record.',
                onRetry: _load,
              )
            : RefreshIndicator(onRefresh: _load, child: _buildRecord(record)),
      ),
    );
  }

  Widget _buildRecord(Map<String, dynamic> record) {
    final theme = Theme.of(context);
    final views = _views!;
    final layout = _layout!;
    final shown = <String>{};
    final cards = <Widget>[];

    for (final section in layout.sections) {
      final rows = <Widget>[];
      for (final field in section.fields) {
        final meta = views.fields[field.name];
        // Field yang sama bisa muncul beberapa kali dengan kondisi berbeda; cukup sekali.
        if (meta == null || shown.contains(field.name) || !field.isVisible(record)) continue;
        final value = formatValue(record[field.name], meta);
        if (value.isEmpty) continue;
        shown.add(field.name);
        rows.add(
          _FieldRow(
            label: field.label ?? meta['string']?.toString() ?? field.name,
            value: value,
            chips: meta['type'] == 'many2many' || meta['type'] == 'one2many',
          ),
        );
      }
      if (rows.isEmpty) continue;
      cards.add(
        Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section.title != null) ...[
                  Text(
                    section.title!,
                    style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
                  ),
                  const SizedBox(height: 12),
                ],
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      );
    }

    final image = layout.imageField;
    final title = record['display_name'];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 16, bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              if (image != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: OdooImage.record(
                    widget.model,
                    widget.id,
                    // Ukuran kecil dari gambar yang sama, bila modelnya punya.
                    field: views.fields.containsKey('avatar_128')
                        ? 'avatar_128'
                        : views.fields.containsKey('image_128')
                        ? 'image_128'
                        : image,
                    width: 64,
                    height: 64,
                    fallback: Container(
                      width: 64,
                      height: 64,
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: Icon(Icons.image_outlined, color: theme.colorScheme.outline),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Text(
                  title is String && title.isNotEmpty ? title : '#${widget.id}',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
        ),
        if (cards.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 48),
            child: ViewerMessage(icon: Icons.article_outlined, text: 'Nothing to show'),
          )
        else
          ...cards,
      ],
    );
  }
}

/// Label di atas, nilai di bawah; relasi jamak ditampilkan sebagai chip.
class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.label, required this.value, this.chips = false});

  final String label;
  final String value;
  final bool chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = chips ? value.split(', ') : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        if (items.length > 1)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in items)
                Chip(
                  label: Text(item),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          )
        else
          SelectableText(value, style: theme.textTheme.bodyLarge),
      ],
    );
  }
}
