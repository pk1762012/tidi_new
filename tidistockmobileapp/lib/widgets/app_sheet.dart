import 'package:flutter/material.dart';

/// showModalBottomSheet with a close (✕) button in the sheet's top-right
/// corner, so every sheet can be closed without knowing to drag it down.
/// Sheets that may not be dismissed (isDismissible: false) get no button.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  ShapeBorder? shape,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: backgroundColor,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    shape: shape,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: constraints,
    builder: (ctx) {
      final child = builder(ctx);
      if (!isDismissible) return child;
      return withSheetClose(child);
    },
  );
}

/// Adds the close button to a sheet's content. A DraggableScrollableSheet
/// gets it inside the sheet itself, so it moves with the sheet's top edge.
Widget withSheetClose(Widget child) {
  if (child is DraggableScrollableSheet) {
    final d = child;
    return DraggableScrollableSheet(
      key: d.key,
      initialChildSize: d.initialChildSize,
      minChildSize: d.minChildSize,
      maxChildSize: d.maxChildSize,
      expand: d.expand,
      snap: d.snap,
      snapSizes: d.snapSizes,
      shouldCloseOnMinExtent: d.shouldCloseOnMinExtent,
      controller: d.controller,
      builder: (c, sc) => _CloseOverlay(child: d.builder(c, sc)),
    );
  }
  return _CloseOverlay(child: child);
}

class _CloseOverlay extends StatefulWidget {
  const _CloseOverlay({required this.child});
  final Widget child;

  @override
  State<_CloseOverlay> createState() => _CloseOverlayState();
}

class _CloseOverlayState extends State<_CloseOverlay> {
  final _contentKey = GlobalKey();
  bool _hasOwnClose = false;

  static final _closeCodes = {
    Icons.close.codePoint,
    Icons.close_rounded.codePoint,
    Icons.cancel.codePoint,
    Icons.clear.codePoint,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    // Content that loads a moment later (headers after a fetch).
    Future.delayed(const Duration(milliseconds: 600), _check);
  }

  /// Sheets that already draw their own ✕ keep just that one.
  void _check() {
    final root = _contentKey.currentContext;
    if (root == null || !mounted) return;
    var found = false;
    void visit(Element e) {
      if (found) return;
      final w = e.widget;
      if (w is Icon && w.icon != null && _closeCodes.contains(w.icon!.codePoint)) {
        found = true;
        return;
      }
      e.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    if (found != _hasOwnClose) setState(() => _hasOwnClose = found);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        KeyedSubtree(key: _contentKey, child: widget.child),
        if (!_hasOwnClose)
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              color: const Color(0xFFF1F5F9),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).maybePop(),
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.close_rounded,
                      size: 20, color: Color(0xFF334155), semanticLabel: 'Close'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
