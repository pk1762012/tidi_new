import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Renders [text] with any http(s) URLs as tappable links plus an inline
/// copy-to-clipboard icon, and keeps the whole paragraph selectable.
///
/// - Tap on the URL: opens it in the external browser.
/// - Tap the adjacent copy icon: copies the URL to the clipboard.
/// - Long-press anywhere: native text selection for manual copy.
///
/// Used by broker connect-instruction UI so the login/portal URLs are
/// clickable and copyable instead of dead plain text.
class LinkifiedText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextStyle? linkStyle;
  final TextAlign? textAlign;

  const LinkifiedText(
    this.text, {
    super.key,
    this.style,
    this.linkStyle,
    this.textAlign,
  });

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  static final _urlRegex = RegExp(
    r'https?:\/\/[^\s<>"\)\]]+',
    caseSensitive: false,
  );

  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  String _stripTrailingPunct(String url) {
    while (url.isNotEmpty && '.,;:!?)'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open $url'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _copyUrl(String url) {
    Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied: $url'),
        backgroundColor: Colors.green.shade600,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final baseStyle = widget.style ?? DefaultTextStyle.of(context).style;
    final linkStyle =
        widget.linkStyle ??
        baseStyle.copyWith(
          color: Colors.blue.shade700,
          decoration: TextDecoration.underline,
          decorationColor: Colors.blue.shade700,
          fontWeight: FontWeight.w600,
        );

    final spans = <InlineSpan>[];
    int cursor = 0;

    for (final match in _urlRegex.allMatches(widget.text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }

      final raw = match.group(0)!;
      final url = _stripTrailingPunct(raw);
      final trailing = raw.substring(url.length);

      final tap = TapGestureRecognizer()..onTap = () => _openUrl(url);
      _recognizers.add(tap);

      spans.add(TextSpan(text: url, style: linkStyle, recognizer: tap));

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 2),
            child: InkWell(
              onTap: () => _copyUrl(url),
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  Icons.copy,
                  size: (baseStyle.fontSize ?? 13) + 1,
                  color: Colors.blue.shade700,
                ),
              ),
            ),
          ),
        ),
      );

      if (trailing.isNotEmpty) {
        spans.add(TextSpan(text: trailing));
      }

      cursor = match.end;
    }

    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }

    return SelectableText.rich(
      TextSpan(style: baseStyle, children: spans),
      textAlign: widget.textAlign,
    );
  }
}
