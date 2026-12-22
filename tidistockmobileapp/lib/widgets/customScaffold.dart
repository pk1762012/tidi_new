import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_feather_icons/flutter_feather_icons.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CustomScaffold extends StatelessWidget {
  CustomScaffold({
    super.key,
    this.child,
    required this.allowBackNavigation,
    required this.displayActions,
    required this.imageUrl,
    required this.menu,
    this.onProfileTap,
    this.onNotificationsTap,
    this.notificationUnreadCount = 0,
    this.onBack,
    this.title,
    this.extraActions,
  });

  /// Optional left-aligned title (home tab: "Hello, name").
  final Widget? title;

  /// Extra app-bar actions placed before the bell (home tab: language switch).
  final List<Widget>? extraActions;

  /// When set, a back arrow replaces the profile avatar (used by HomeScreen
  /// tabs other than Home to return to Home).
  final VoidCallback? onBack;

  final Widget? child;
  final bool allowBackNavigation;
  final bool displayActions;
  final String? imageUrl;
  final String? menu;

  final VoidCallback? onProfileTap;
  final VoidCallback? onNotificationsTap;
  final int notificationUnreadCount;
  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent, // keep transparent
        statusBarIconBrightness: Brightness.dark, // ANDROID: dark icons
        statusBarBrightness: Brightness.light, // IOS: dark icons
      ),
      child: Scaffold(
        appBar: AppBar(
          centerTitle: title == null,
          title: title,
          titleSpacing: title != null ? 6 : null,
          backgroundColor: lightColorScheme.secondary.withValues(alpha: .05), // FIXED COLOR
          elevation: 0,

          // 👇 THIS IS THE IMPORTANT PART
          systemOverlayStyle: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarBrightness: Brightness.light, // iOS → DARK text/icons
            statusBarIconBrightness: Brightness.dark, // Android
          ),
          // Show back button if allowed
          automaticallyImplyLeading: allowBackNavigation,

          // Profile on left if back button is not shown
          leading: onBack != null
              ? IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: onBack,
                )
              : !allowBackNavigation && displayActions
              ? Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Tooltip(
              message: "Profile",
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (onProfileTap != null) onProfileTap!();
                },
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: lightColorScheme.primary,
                      width: 1,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: lightColorScheme.secondary,
                    // The photo is a child with an errorWidget, not a
                    // backgroundImage: a failed backgroundImage load is
                    // reported to FlutterError.onError, which Crashlytics
                    // counted as a fatal crash on every screen while offline.
                    child: imageUrl == null
                        ? Icon(
                      FeatherIcons.user,
                      size: 22,
                      color: lightColorScheme.surface,
                    )
                        : ClipOval(
                      child: CachedNetworkImage(
                        imageUrl: imageUrl!,
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Icon(
                          FeatherIcons.user,
                          size: 22,
                          color: lightColorScheme.surface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
              : null,

          // Right-side menu text if available
          actions: menu != null || onNotificationsTap != null || extraActions != null
              ? [
            ...?extraActions,
            if (onNotificationsTap != null)
              IconButton(
                tooltip: 'Notifications',
                onPressed: onNotificationsTap,
                icon: Badge(
                  isLabelVisible: notificationUnreadCount > 0,
                  label: Text(notificationUnreadCount > 99 ? '99+' : '$notificationUnreadCount'),
                  child: Icon(
                    notificationUnreadCount > 0
                        ? Icons.notifications_rounded
                        : Icons.notifications_none_rounded,
                    color: lightColorScheme.primary,
                  ),
                ),
              ),
            if (menu != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  menu!,
                  style: TextStyle(
                    color: lightColorScheme.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ]
              : null,
        ),


        extendBodyBehindAppBar: false, // <--- important to fix background color
        body: Container(
          color: lightColorScheme.secondary.withValues(alpha: .05),
          child: SafeArea(
            bottom: true,
            child: child!,
          ),
        ),

      ),
    );
  }
}
