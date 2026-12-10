import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import 'contacts_screen.dart' show odooErrorMessage, odooText;

import '../../../shared/widgets/system_nav_padding.dart';

/// Tambah kontak baru ([id] null) atau ubah/hapus kontak yang ada.
class OdooContactFormScreen extends StatefulWidget {
  const OdooContactFormScreen({super.key, this.id});

  final int? id;

  @override
  State<OdooContactFormScreen> createState() => _OdooContactFormScreenState();
}

class _OdooContactFormScreenState extends State<OdooContactFormScreen> {
  final _odoo = OdooClient.instance;
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _city = TextEditingController();
  bool _isCompany = false;
  bool _loading = false;
  bool _saving = false;
  String? _loadError;
  // Hak user pada kontak ini; tombol yang tidak boleh dipakai disembunyikan.
  bool _canWrite = true;
  bool _canDelete = false;

  bool get _isNew => widget.id == null;

  @override
  void initState() {
    super.initState();
    if (!_isNew) {
      _load();
      _loadAccess();
    }
  }

  Future<void> _loadAccess() async {
    try {
      final id = widget.id!;
      final canWrite = await _odoo.can('res.partner', 'write', ids: [id]);
      final canDelete = await _odoo.can('res.partner', 'unlink', ids: [id]);
      if (!mounted) return;
      setState(() {
        _canWrite = canWrite;
        _canDelete = canDelete;
      });
    } catch (_) {
      // Tanpa jawaban, server tetap yang memutuskan saat disimpan.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final rows = await _odoo.read(
        'res.partner',
        [widget.id!],
        fields: ['name', 'email', 'phone', 'city', 'is_company'],
      );
      if (!mounted) return;
      if (rows.isEmpty) {
        setState(() {
          _loading = false;
          _loadError = 'Contact not found';
        });
        return;
      }
      final row = rows.first;
      setState(() {
        _name.text = odooText(row['name']);
        _email.text = odooText(row['email']);
        _phone.text = odooText(row['phone']);
        _city.text = odooText(row['city']);
        _isCompany = row['is_company'] == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = odooErrorMessage(e);
      });
    }
  }

  /// Kolom kosong dikirim sebagai `false`, cara Odoo mengosongkan nilai.
  dynamic _value(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? false : text;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final values = <String, dynamic>{
      'name': _name.text.trim(),
      'email': _value(_email),
      'phone': _value(_phone),
      'city': _value(_city),
      'is_company': _isCompany,
    };
    await _run(() async {
      if (_isNew) {
        await _odoo.create('res.partner', values);
      } else {
        await _odoo.write('res.partner', [widget.id!], values);
      }
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text('"${_name.text.trim()}" will be removed from Odoo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() => _odoo.unlink('res.partner', [widget.id!]));
  }

  /// Jalankan perubahan; kembali ke daftar bila berhasil, tampilkan pesan Odoo bila gagal.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      // Aturan Odoo (hak akses, validasi, record masih dipakai) datang sebagai pesan server.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(odooErrorMessage(e)), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'New Contact' : 'Edit Contact'),
        actions: [
          if (!_isNew && _canDelete && !_loading && _loadError == null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: _saving ? null : _delete,
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    return Form(
      key: _formKey,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + systemNavBarHeight(context)),
        children: [
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              prefixIcon: Icon(Icons.person_outline),
            ),
            validator: (value) =>
                (value == null || value.trim().isEmpty) ? 'Name is required' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Phone',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _city,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'City',
              prefixIcon: Icon(Icons.location_city_outlined),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Company'),
            value: _isCompany,
            onChanged: _saving ? null : (value) => setState(() => _isCompany = value),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving || !_canWrite ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
