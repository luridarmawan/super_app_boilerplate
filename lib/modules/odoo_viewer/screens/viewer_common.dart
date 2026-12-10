import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

/// Pesan yang layak tampil dari kegagalan pemanggilan Odoo; null bila sesi berakhir
/// (aplikasi sudah diarahkan ke layar login).
String? viewerErrorMessage(Object error) {
  if (error is OdooException) return error.isSessionExpired ? null : error.message;
  if (error is DioException) return 'Cannot reach the Odoo server. Check your connection.';
  return error.toString();
}

/// Ikon, pesan, dan tombol opsional di tengah layar.
class ViewerMessage extends StatelessWidget {
  const ViewerMessage({super.key, required this.icon, required this.text, this.onRetry});

  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}
