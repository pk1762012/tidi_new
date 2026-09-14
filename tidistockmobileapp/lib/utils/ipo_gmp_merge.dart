String normalizeIpoCompanyName(String value) {
  var normalized = value.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  for (final suffix in [
    ' limited',
    ' ltd',
    ' pvt',
    ' private',
    ' india',
    ' corporation',
    ' company',
  ]) {
    if (normalized.endsWith(suffix)) {
      normalized = normalized
          .substring(0, normalized.length - suffix.length)
          .trim();
    }
  }
  return normalized;
}

bool ipoCompanyNamesMatch(String left, String right) {
  final a = normalizeIpoCompanyName(left);
  final b = normalizeIpoCompanyName(right);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  return a.length >= 4 && b.length >= 4 && (a.contains(b) || b.contains(a));
}

String? _cleanPrice(dynamic value) {
  if (value == null) return null;
  final cleaned = value
      .toString()
      .replaceAll('₹', '')
      .replaceAll(',', '')
      .trim();
  if (cleaned.isEmpty || cleaned == '-') return null;
  return cleaned;
}

/// Converts current/upcoming GMP rows absent from the official IPO feed into
/// clearly marked display-only rows. It never changes an official IPO record.
List<Map<String, dynamic>> buildUnmatchedGmpIpos(
  List<dynamic> officialIpos,
  List<dynamic> gmpRows,
) {
  final officialNames = officialIpos
      .map((row) => (row['name'] ?? '').toString())
      .where((name) => name.isNotEmpty)
      .toList();
  final seen = <String>{};
  final result = <Map<String, dynamic>>[];

  for (final raw in gmpRows) {
    if (raw is! Map) {
      continue;
    }
    final row = Map<String, dynamic>.from(raw);
    final name = (row['companyName'] ?? '').toString().trim();
    final status = (row['status'] ?? '').toString().trim().toLowerCase();
    if (name.isEmpty ||
        !{'open', 'active', 'live', 'upcoming'}.contains(status)) {
      continue;
    }
    if (officialNames.any((official) => ipoCompanyNamesMatch(official, name))) {
      continue;
    }

    final key = normalizeIpoCompanyName(name);
    if (key.isEmpty || !seen.add(key)) {
      continue;
    }
    result.add({
      'id': 'gmp:$key',
      'name': name,
      'type': 'Third-party GMP',
      'status': status == 'upcoming' ? 'upcoming' : 'open',
      'priceRange': _cleanPrice(row['ipoPrice']),
      'isGmpOnly': true,
      'gmpSourceEntry': row,
      'gmpIssueWindow': row['issueWindow'],
      'gmpSource': row['source'] ?? 'IPO Watch',
      'gmpSourceUpdatedAt': row['sourceUpdatedAt'],
      'gmpFetchedAt': row['fetchedAt'],
      'gmpSourceUrl': row['sourceUrl'],
    });
  }
  return result;
}
