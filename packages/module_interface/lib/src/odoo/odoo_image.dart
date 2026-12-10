import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'odoo_client.dart';

/// Gambar dari server Odoo (foto user, logo partner, gambar produk), diunduh dengan sesi
/// yang sedang login.
///
/// ```dart
/// OdooImage.record('res.partner', partner['id'], fallback: const Icon(Icons.person))
/// ```
///
/// [fallback] tampil selama memuat, saat gagal, dan saat Odoo mengirim gambar yang tidak bisa
/// digambar Flutter (record tanpa foto dijawab Odoo dengan SVG inisial).
class OdooImage extends StatefulWidget {
  const OdooImage({
    super.key,
    required this.url,
    this.fallback = const SizedBox.shrink(),
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.client,
  });

  /// Gambar kolom [field] milik record [id] pada [model].
  factory OdooImage.record(
    String model,
    int id, {
    Key? key,
    String field = 'image_128',
    Widget fallback = const SizedBox.shrink(),
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
    OdooClient? client,
  }) {
    return OdooImage(
      key: key,
      url: (client ?? OdooClient.instance).imageUrl(model, id, field: field),
      fallback: fallback,
      fit: fit,
      width: width,
      height: height,
      client: client,
    );
  }

  /// URL lengkap atau path di server Odoo.
  final String url;
  final Widget fallback;
  final BoxFit fit;
  final double? width;
  final double? height;
  final OdooClient? client;

  // Cache kecil di memori agar daftar tidak mengunduh ulang saat digulir.
  static final Map<String, Uint8List> _cache = <String, Uint8List>{};
  static const int _cacheLimit = 200;

  /// Kosongkan cache gambar (mis. setelah user berganti).
  static void clearCache() => _cache.clear();

  @override
  State<OdooImage> createState() => _OdooImageState();
}

class _OdooImageState extends State<OdooImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OdooImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    final url = widget.url;
    final cached = OdooImage._cache[url];
    if (cached != null) {
      _bytes = cached;
      return;
    }
    try {
      final bytes = await (widget.client ?? OdooClient.instance).fetchBytes(url);
      if (OdooImage._cache.length >= OdooImage._cacheLimit) {
        OdooImage._cache.remove(OdooImage._cache.keys.first);
      }
      OdooImage._cache[url] = bytes;
      if (mounted && widget.url == url) setState(() => _bytes = bytes);
    } catch (_) {
      // Fallback tetap tampil.
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.fallback;
    return Image.memory(
      bytes,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => widget.fallback,
    );
  }
}
