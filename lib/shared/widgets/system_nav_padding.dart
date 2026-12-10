import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Tinggi bilah navigasi sistem di bawah layar (tombol atau gestur), dalam piksel logis.
///
/// Aplikasi digambar sampai ke tepi layar dan bilah navigasinya transparan, jadi isi layar
/// terlihat di belakangnya. Tambahkan nilai ini ke padding bawah daftar/halaman yang digulir,
/// supaya isi paling akhir bisa digulir sampai ke atas bilah navigasi:
///
/// ```dart
/// ListView(padding: EdgeInsets.only(bottom: 24 + systemNavBarHeight(context)), ...)
/// ```
///
/// Diambil yang terbesar dari dua laporan sistem, karena sebagian perangkat hanya mengisi salah
/// satunya.
double systemNavBarHeight(BuildContext context) {
  final media = MediaQuery.of(context);
  return math.max(media.viewPadding.bottom, media.systemGestureInsets.bottom);
}
