import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart' show OdooClient, OdooImage;

import '../../core/constants/app_info.dart';

/// Foto profil user dari [url].
///
/// Foto dari server Odoo butuh sesi login, jadi diunduh lewat [OdooImage]; URL lain (Google,
/// backend kustom) memakai cache gambar biasa. [fallback] tampil selama memuat dan saat gagal.
class UserAvatarImage extends StatelessWidget {
  const UserAvatarImage({
    super.key,
    required this.url,
    required this.fallback,
    this.width,
    this.height,
  });

  final String url;
  final Widget fallback;
  final double? width;
  final double? height;

  bool get _isOdoo {
    if (AppInfo.authProvider != 'odoo') return false;
    final base = OdooClient.instance.baseUrl;
    return base.isNotEmpty && url.startsWith('$base/');
  }

  @override
  Widget build(BuildContext context) {
    if (_isOdoo) {
      return OdooImage(url: url, fallback: fallback, width: width, height: height);
    }
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      placeholder: (context, url) => fallback,
      errorWidget: (context, url, error) => fallback,
    );
  }
}
