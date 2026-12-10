import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

/// Field "Odoo URL" dan "Database" di layar login, untuk `ODOO_CUSTOM_SERVER_ENABLE=true`.
///
/// Nilai awalnya server yang terakhir dipakai (atau `ODOO_BASE_URL`/`ODOO_DB`). Setelah URL
/// diisi, server ditanya versi dan daftar databasenya: satu database terisi otomatis, beberapa
/// database bisa dipilih dari menu di field Database.
class OdooServerFields extends StatefulWidget {
  const OdooServerFields({super.key, this.enabled = true});

  final bool enabled;

  @override
  State<OdooServerFields> createState() => OdooServerFieldsState();
}

class OdooServerFieldsState extends State<OdooServerFields> {
  final _client = OdooClient.instance;
  final _url = TextEditingController();
  final _database = TextEditingController();
  final _urlFocus = FocusNode();
  Timer? _debounce;
  OdooServerInfo? _info;
  String? _probeError;
  bool _probing = false;
  // Jawaban untuk URL yang sudah diganti diabaikan.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(() {
      if (!_urlFocus.hasFocus) _probe();
    });
    _restore();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _url.dispose();
    _database.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    await _client.ready;
    if (!mounted) return;
    _url.text = _client.baseUrl;
    _database.text = _client.database;
    if (_url.text.isNotEmpty) await _probe();
  }

  /// Origin dari isi field URL; kosong bila belum diisi.
  String get baseUrl => OdooConfig.originOf(_url.text);

  /// Simpan isi field sebagai server yang dipakai. Mengembalikan pesan kesalahan, atau null.
  /// [requireDatabase] false untuk keperluan yang hanya butuh URL (lupa sandi).
  Future<String?> apply({bool requireDatabase = true}) async {
    final error = _urlError(_url.text);
    if (error != null) return error;
    if (requireDatabase && _database.text.trim().isEmpty && (_info?.databases?.length ?? 0) != 1) {
      return 'Please enter the database name';
    }
    try {
      await _client.useServer(baseUrl: _url.text, database: _database.text);
      return null;
    } on OdooException catch (e) {
      return e.message;
    }
  }

  String? _urlError(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Please enter the Odoo URL';
    final origin = OdooConfig.originOf(text);
    if (OdooConfig.isAllowedServer(origin)) return null;
    return origin.startsWith('http://') ? 'The URL must use https://' : 'Please enter a valid URL';
  }

  void _onUrlChanged(String _) {
    _generation++;
    _debounce?.cancel();
    if (_info != null || _probeError != null) {
      setState(() {
        _info = null;
        _probeError = null;
      });
    }
    _debounce = Timer(const Duration(milliseconds: 900), _probe);
  }

  Future<void> _probe() async {
    _debounce?.cancel();
    if (_urlError(_url.text) != null) return;
    final origin = baseUrl;
    if (_info?.baseUrl == origin || _probing) return;
    final generation = ++_generation;
    setState(() {
      _probing = true;
      _probeError = null;
    });
    OdooServerInfo? info;
    String? error;
    try {
      info = await _client.probeServer(origin);
    } on OdooException {
      error = 'Not an Odoo server';
    } on DioException {
      error = 'Cannot reach this server';
    }
    if (!mounted) return;
    if (generation != _generation) {
      // URL berubah selama menunggu: periksa yang baru.
      setState(() => _probing = false);
      unawaited(_probe());
      return;
    }
    setState(() {
      _probing = false;
      _info = info;
      _probeError = error;
      final names = info?.databases;
      if (names != null && names.length == 1) {
        _database.text = names.first;
      } else if (names != null && names.isNotEmpty && !names.contains(_database.text.trim())) {
        // Nama dari server lain tidak berlaku di sini.
        _database.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final info = _info;
    final names = info?.databases ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: _url,
          focusNode: _urlFocus,
          enabled: widget.enabled,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Odoo URL',
            hintText: 'erp.example.com',
            prefixIcon: const Icon(Icons.dns_outlined),
            helperText: info == null ? null : 'Odoo ${info.version}',
            errorText: _probeError,
            suffixIcon: _probing
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : info != null
                ? Icon(Icons.check_circle_outline, color: colorScheme.primary)
                : null,
          ),
          validator: _urlError,
          onChanged: _onUrlChanged,
          onFieldSubmitted: (_) => _probe(),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _database,
          enabled: widget.enabled,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Database',
            prefixIcon: const Icon(Icons.storage_outlined),
            suffixIcon: names.length > 1
                ? PopupMenuButton<String>(
                    icon: const Icon(Icons.arrow_drop_down),
                    tooltip: 'Choose database',
                    onSelected: (name) => setState(() => _database.text = name),
                    itemBuilder: (context) => [
                      for (final name in names) PopupMenuItem(value: name, child: Text(name)),
                    ],
                  )
                : null,
          ),
          validator: (value) {
            if ((value ?? '').trim().isNotEmpty) return null;
            // Server dengan satu database yang terlihat tidak perlu diisi.
            return names.length == 1 ? null : 'Please enter the database name';
          },
        ),
      ],
    );
  }
}
