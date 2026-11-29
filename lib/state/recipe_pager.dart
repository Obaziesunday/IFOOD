import 'package:flutter/foundation.dart';

import '../data/content_repository.dart';
import '../models/filters.dart';
import '../models/page.dart';
import '../models/recipe.dart';

/// Infinite-scroll controller: keeps loading pages until the source runs out.
class RecipePager extends ChangeNotifier {
  RecipePager(this.repo, this._query, {this.pageSize = kPageSize, this.onLoaded});

  final ContentRepository repo;
  final int pageSize;
  final void Function(List<Recipe>)? onLoaded;
  RecipeQuery _query;
  final List<Recipe> items = [];
  Object? _cursor;
  bool hasMore = true;
  bool loading = false;
  bool loadedOnce = false;
  Object? error;
  int _generation = 0;

  RecipeQuery get query => _query;

  void setQuery(RecipeQuery q) {
    if (q.cacheKey == _query.cacheKey) return;
    _query = q;
    refresh();
  }

  Future<void> refresh() async {
    _generation++;
    items.clear();
    _cursor = null;
    hasMore = true;
    loadedOnce = false;
    loading = false;
    notifyListeners();
    await loadMore();
  }

  Future<void> loadMore() async {
    if (loading || !hasMore) return;
    loading = true;
    error = null;
    final gen = _generation;
    notifyListeners();
    try {
      final page = await repo.recipes(_query, cursor: _cursor, limit: pageSize);
      if (gen != _generation) return;
      items.addAll(page.items);
      onLoaded?.call(page.items);
      _cursor = page.cursor;
      hasMore = page.hasMore;
    } catch (e) {
      if (gen != _generation) return;
      error = e;
      hasMore = false;
    } finally {
      if (gen == _generation) {
        loading = false;
        loadedOnce = true;
        notifyListeners();
      }
    }
  }
}
