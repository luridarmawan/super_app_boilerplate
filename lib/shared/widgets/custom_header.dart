import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_app/core/config/app_config.dart';
import 'package:super_app/core/network/connectivity/connectivity_provider.dart';
import 'package:super_app/core/notification/notification_provider.dart';
import 'package:super_app/core/constants/app_info.dart';

/// Custom Header yang dinamis menggunakan SliverAppBar atau AppBar Material 3
class CustomHeader extends ConsumerWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final Widget? logo;
  final bool showLogo;
  final bool showNotification;
  final bool showOfflineIndicator;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onMenuTap;
  final List<Widget>? actions;
  final bool centerTitle;
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final double? elevation;
  final Color? backgroundColor;

  const CustomHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.logo,
    this.showLogo = false,
    this.showNotification = true,
    this.showOfflineIndicator = true,
    this.onNotificationTap,
    this.onMenuTap,
    this.actions,
    this.centerTitle = true,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.elevation,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final isOffline = showOfflineIndicator ? ref.watch(isOfflineProvider) : false;
    final unreadCount = AppInfo.enableNotification 
        ? ref.watch(unreadNotificationCountProvider) 
        : 0;
    // Posisi ikon hamburger mengikuti konfigurasi posisi sidebar
    final menuOnRight = onMenuTap != null &&
        ref.watch(sidebarPositionProvider) == SidebarPosition.right;
    final menuTooltip = MaterialLocalizations.of(context).openAppDrawerTooltip;
    final notificationButton = showNotification && AppInfo.enableNotification
        ? IconButton(
            icon: Badge(
              isLabelVisible: unreadCount > 0,
              label: Text(
                unreadCount > 99 ? '99+' : unreadCount.toString(),
                style: const TextStyle(fontSize: 10),
              ),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: onNotificationTap,
          )
        : null;
    // Saat hamburger di kanan, notifikasi pindah ke kiri (layout dicerminkan)
    // agar lebar kiri & kanan seimbang dan title tetap rata tengah.
    final notificationOnLeft = menuOnRight && leading == null && notificationButton != null;
    final canPop =
        automaticallyImplyLeading && (ModalRoute.of(context)?.canPop ?? false);
    final hasNotificationOnRight =
        notificationButton != null && !notificationOnLeft;
    final hasExtraActions = actions != null && actions!.isNotEmpty;
    final hasRightContent =
        isOffline || hasNotificationOnRight || hasExtraActions || menuOnRight;
    // Saat centerTitle true dan hanya satu sisi yang punya ikon, seimbangkan
    // lebar slot kiri/kanan agar area title tetap simetris.
    final balanceLeading =
        centerTitle &&
        menuOnRight &&
        leading == null &&
        !notificationOnLeft &&
        !canPop;
    final balanceActions =
        centerTitle && !menuOnRight && onMenuTap != null && !hasRightContent;

    return AppBar(
      elevation: elevation ?? 0,
      scrolledUnderElevation: 2,
      backgroundColor: backgroundColor ?? colorScheme.surface,
      surfaceTintColor: colorScheme.surfaceTint,
      centerTitle: centerTitle,
      automaticallyImplyLeading: automaticallyImplyLeading,
      leading: leading ?? (onMenuTap != null && !menuOnRight
          ? IconButton(
              icon: const Icon(Icons.menu),
              tooltip: menuTooltip,
              onPressed: onMenuTap,
            )
          : (notificationOnLeft
              ? notificationButton
              : (balanceLeading
                  ? const SizedBox(width: kToolbarHeight)
                  : null))),
      title: showLogo && logo != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                logo!,
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
      actions: [
        // Offline indicator icon
        if (isOffline)
          Tooltip(
            message: 'Offline Mode',
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                size: 20,
                color: colorScheme.error,
              ),
            ),
          ),
        if (notificationButton != null && !notificationOnLeft)
          notificationButton,
        ...?actions,
        if (menuOnRight)
          IconButton(
            icon: const Icon(Icons.menu),
            tooltip: menuTooltip,
            onPressed: onMenuTap,
          ),
        if (balanceActions)
          const SizedBox(width: 48),
        const SizedBox(width: 8),
      ],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

/// Sliver version of CustomHeader untuk penggunaan dengan CustomScrollView
class CustomSliverHeader extends ConsumerWidget {
  final String title;
  final String? subtitle;
  final Widget? logo;
  final bool showLogo;
  final bool showNotification;
  final bool showOfflineIndicator;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onMenuTap;
  final List<Widget>? actions;
  final Widget? flexibleSpace;
  final double expandedHeight;
  final bool floating;
  final bool pinned;
  final bool snap;

  const CustomSliverHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.logo,
    this.showLogo = false,
    this.showNotification = true,
    this.showOfflineIndicator = true,
    this.onNotificationTap,
    this.onMenuTap,
    this.actions,
    this.flexibleSpace,
    this.expandedHeight = 200,
    this.floating = false,
    this.pinned = true,
    this.snap = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final isOffline = showOfflineIndicator ? ref.watch(isOfflineProvider) : false;
    final unreadCount = AppInfo.enableNotification 
        ? ref.watch(unreadNotificationCountProvider) 
        : 0;
    // Posisi ikon hamburger mengikuti konfigurasi posisi sidebar
    final menuOnRight = onMenuTap != null &&
        ref.watch(sidebarPositionProvider) == SidebarPosition.right;
    final menuTooltip = MaterialLocalizations.of(context).openAppDrawerTooltip;
    final notificationButton = showNotification && AppInfo.enableNotification
        ? IconButton(
            icon: Badge(
              isLabelVisible: unreadCount > 0,
              label: Text(
                unreadCount > 99 ? '99+' : unreadCount.toString(),
                style: const TextStyle(fontSize: 10),
              ),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: onNotificationTap,
          )
        : null;
    // Saat hamburger di kanan, notifikasi pindah ke kiri (layout dicerminkan)
    // agar lebar kiri & kanan seimbang dan title tetap rata tengah.
    final notificationOnLeft = menuOnRight && notificationButton != null;
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final hasNotificationOnRight =
        notificationButton != null && !notificationOnLeft;
    final hasExtraActions = actions != null && actions!.isNotEmpty;
    final hasRightContent =
        isOffline || hasNotificationOnRight || hasExtraActions || menuOnRight;
    final balanceLeading = menuOnRight && !notificationOnLeft && !canPop;
    final balanceActions =
        !menuOnRight && onMenuTap != null && !hasRightContent;

    return SliverAppBar(
      expandedHeight: expandedHeight,
      floating: floating,
      pinned: pinned,
      snap: snap,
      elevation: 0,
      scrolledUnderElevation: 2,
      backgroundColor: colorScheme.surface,
      surfaceTintColor: colorScheme.surfaceTint,
      leading: onMenuTap != null && !menuOnRight
          ? IconButton(
              icon: const Icon(Icons.menu),
              tooltip: menuTooltip,
              onPressed: onMenuTap,
            )
          : (notificationOnLeft
              ? notificationButton
              : (balanceLeading
                  ? const SizedBox(width: kToolbarHeight)
                  : null)),
      flexibleSpace: flexibleSpace ??
          FlexibleSpaceBar(
            centerTitle: true,
            title: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
            background: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colorScheme.primaryContainer,
                    colorScheme.secondaryContainer,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
      actions: [
        // Offline indicator icon
        if (isOffline)
          Tooltip(
            message: 'Offline Mode',
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                size: 20,
                color: colorScheme.error,
              ),
            ),
          ),
        if (notificationButton != null && !notificationOnLeft)
          notificationButton,
        ...?actions,
        if (menuOnRight)
          IconButton(
            icon: const Icon(Icons.menu),
            tooltip: menuTooltip,
            onPressed: onMenuTap,
          ),
        if (balanceActions)
          const SizedBox(width: 48),
        const SizedBox(width: 8),
      ],
    );
  }
}
