/// Lightweight, deterministic fuzzy search engine for the Exercise Library.
///
/// Supports:
/// - Exact substring matches (highest rank)
/// - Multi-token / out-of-order word matches (e.g. "db inc" -> "Incline Dumbbell Bench Press")
/// - Fuzzy subsequence matches (e.g. "bnch prs" -> "Barbell Bench Press")
///
/// Returns exact matched character indices in the original text for rich UI highlighting.
class FuzzyMatchResult {
  const FuzzyMatchResult({
    required this.score,
    required this.matchedIndices,
  });

  final double score;
  final Set<int> matchedIndices;
}

class FuzzySearch {
  const FuzzySearch._();

  /// Matches [query] against [text]. Returns `null` when [query] does not match.
  static FuzzyMatchResult? match(String query, String text) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const FuzzyMatchResult(score: 0, matchedIndices: {});
    }

    final lowerText = text.toLowerCase();
    final lowerQuery = trimmed.toLowerCase();

    // 1. Direct contiguous substring match (highest precision & cleanest highlight).
    final directIdx = lowerText.indexOf(lowerQuery);
    if (directIdx >= 0) {
      final indices = <int>{
        for (int i = directIdx; i < directIdx + lowerQuery.length; i++) i,
      };
      final wordBoundaryBonus =
          (directIdx == 0 || _isBoundary(lowerText[directIdx - 1])) ? 40.0 : 0.0;
      final exactBonus = lowerQuery.length == lowerText.length ? 50.0 : 0.0;
      return FuzzyMatchResult(
        score: 200.0 + wordBoundaryBonus + exactBonus - directIdx * 0.5,
        matchedIndices: indices,
      );
    }

    // 2. Multi-token fuzzy matching (every whitespace-separated token must match).
    final tokens = lowerQuery
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.length > 1) {
      final combinedIndices = <int>{};
      double totalScore = 100.0;
      for (final token in tokens) {
        final tokenMatch = _matchSingleToken(token, lowerText);
        if (tokenMatch == null) return null;
        totalScore += tokenMatch.score;
        combinedIndices.addAll(tokenMatch.matchedIndices);
      }
      return FuzzyMatchResult(
        score: totalScore / tokens.length + 30.0,
        matchedIndices: combinedIndices,
      );
    }

    // 3. Single-token fuzzy subsequence match.
    return _matchSingleToken(lowerQuery, lowerText);
  }

  static FuzzyMatchResult? _matchSingleToken(String token, String lowerText) {
    final directIdx = lowerText.indexOf(token);
    if (directIdx >= 0) {
      final boundaryBonus =
          (directIdx == 0 || _isBoundary(lowerText[directIdx - 1])) ? 25.0 : 0.0;
      return FuzzyMatchResult(
        score: 120.0 + boundaryBonus - directIdx * 0.4,
        matchedIndices: {
          for (int i = directIdx; i < directIdx + token.length; i++) i,
        },
      );
    }

    // Subsequence greedy match preferring word-boundary starts and contiguous runs.
    final indices = <int>{};
    int searchFrom = 0;
    int? prevIdx;
    double score = 50.0;

    for (int qi = 0; qi < token.length; qi++) {
      final ch = token[qi];
      // Prefer a word-boundary match if available before falling back to first match.
      int found = -1;
      for (int ti = searchFrom; ti < lowerText.length; ti++) {
        if (lowerText[ti] == ch) {
          if (found == -1) found = ti;
          if (ti == 0 || _isBoundary(lowerText[ti - 1])) {
            found = ti;
            break;
          }
        }
      }
      if (found == -1) return null;

      indices.add(found);
      if (found == 0 || _isBoundary(lowerText[found - 1])) {
        score += 12.0;
      }
      if (prevIdx != null && found == prevIdx + 1) {
        score += 10.0; // Contiguous run bonus
      } else if (prevIdx != null) {
        score -= (found - prevIdx - 1) * 0.6; // Gap penalty
      }
      prevIdx = found;
      searchFrom = found + 1;
    }

    // Mild length penalty so tighter matches rank higher.
    score -= (lowerText.length - token.length) * 0.15;
    return FuzzyMatchResult(score: score, matchedIndices: indices);
  }

  static bool _isBoundary(String ch) =>
      ch == ' ' || ch == '-' || ch == '/' || ch == '(' || ch == '_';
}
