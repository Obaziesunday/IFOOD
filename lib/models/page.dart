/// One page of an unbounded, cursor-paginated list.
///
/// [cursor] is opaque: an offset for local data, a DocumentSnapshot for Firestore.
class PageResult<T> {
  const PageResult({required this.items, required this.cursor, required this.hasMore});

  final List<T> items;
  final Object? cursor;
  final bool hasMore;

  static PageResult<T> empty<T>() => PageResult<T>(items: const [], cursor: null, hasMore: false);
}

/// Default page size. This is a fetch size, never a cap: lists keep loading on scroll.
const int kPageSize = 20;
