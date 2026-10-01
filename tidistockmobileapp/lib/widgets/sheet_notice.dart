import 'dart:async';

import 'package:flutter/material.dart';

/// Shows a short message ABOVE any open bottom sheet or dialog.
///
/// `ScaffoldMessenger.of(context).showSnackBar` paints on the page's Scaffold,
/// which sits underneath a modal bottom sheet — so an error raised while a
/// sheet stays open is drawn behind it and the customer sees nothing
/// (AlphaPro had the same class with toasts behind native modals, 2026-10-01).
/// This inserts a floating card into the root overlay instead, so it is on
/// top of every route. Use it only when the sheet STAYS open; when the sheet
/// pops, a normal SnackBar on the page is correct.
OverlayEntry? _active;
Timer? _activeTimer;

void showSheetNotice(
  BuildContext context,
  String message, {
  Color? backgroundColor,
  Duration duration = const Duration(seconds: 5),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
    return;
  }
  dismissSheetNotice();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) {
      final media = MediaQuery.of(ctx);
      final bottom = media.viewInsets.bottom + media.padding.bottom + 16;
      return Positioned(
        left: 16,
        right: 16,
        bottom: bottom,
        child: Material(
          key: const Key('sheet-notice'),
          elevation: 8,
          color: backgroundColor ?? const Color(0xFF323232),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: dismissSheetNotice,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Text(
                message,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
        ),
      );
    },
  );
  _active = entry;
  overlay.insert(entry);
  _activeTimer = Timer(duration, () {
    if (identical(_active, entry)) dismissSheetNotice();
  });
}

void dismissSheetNotice() {
  _activeTimer?.cancel();
  _activeTimer = null;
  final entry = _active;
  _active = null;
  if (entry != null && entry.mounted) entry.remove();
}
