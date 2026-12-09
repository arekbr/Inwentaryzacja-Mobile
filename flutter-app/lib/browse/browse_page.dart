import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_provider.dart';
import '../detail/exhibit_detail_page.dart';
import 'exhibit_filters.dart';
import 'exhibit_list.dart';
import 'filter_page.dart';

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});

  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  final _items = <ExhibitListItem>[];
  int _loadedPage = 0;
  int _total = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  // Wyszukiwanie (ZADANIA-wyszukiwanie.md)
  final _searchController = TextEditingController();
  String _query = '';
  ExhibitFilters _filters = ExhibitFilters.none;
  Timer? _debounce;
  // Pokolenie zapytań: nowe kryteria podbijają licznik, spóźniona odpowiedź
  // starszego pokolenia jest odrzucana (nie nadpisze wyników nowszego).
  int _generation = 0;

  bool get _filtering => _query.trim().isNotEmpty || _filters.activeCount > 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _query = value;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _reload);
  }

  void _reload() {
    _debounce?.cancel();
    if (!mounted) return;
    setState(() {
      _generation++;
      _items.clear();
      _loadedPage = 0;
      _total = 0;
      _hasMore = true;
      _loading = false;
      _error = null;
    });
    _loadNextPage();
  }

  Future<void> _openFilters() async {
    FocusScope.of(context).unfocus();
    final result = await Navigator.of(context).push<ExhibitFilters>(
      CupertinoPageRoute(builder: (_) => FilterPage(initial: _filters)),
    );
    if (result == null || !mounted) return;
    _filters = result;
    _reload();
  }

  Future<void> _loadNextPage() async {
    if (_loading || !_hasMore) return;
    final generation = _generation;
    final client = ref.read(apiClientProvider);
    if (client == null) {
      setState(() => _error = 'Brak konfiguracji backendu.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await client.listExhibits(
        page: _loadedPage + 1,
        query: _query,
        filters: _filters,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.results);
        _loadedPage = page.page;
        _total = page.total;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Przeglądaj bazę'),
        trailing: _FilterButton(
          activeCount: _filters.activeCount,
          highlighted: _filters.activeCount > 0 || _filters.sortChanged,
          onPressed: _openFilters,
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: CupertinoSearchTextField(
                key: const Key('browse-search'),
                controller: _searchController,
                placeholder: 'Szukaj: nazwa, opis, nr seryjny',
                onChanged: _onQueryChanged,
                onSubmitted: (v) {
                  _query = v;
                  _reload();
                },
                onSuffixTap: () {
                  _searchController.clear();
                  _query = '';
                  _reload();
                },
              ),
            ),
            Expanded(child: _buildList()),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return _buildHeader();
            if (index == _items.length + 1) return _buildFooter();
            final item = _items[index - 1];
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => ExhibitDetailPage(
                    exhibitId: item.id,
                    fallbackName: item.name,
                  ),
                ),
              ),
              child: _ExhibitTile(item: item),
            );
          },
        );
  }

  Widget _buildHeader() {
    if (_total == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        _filtering ? 'Znaleziono: $_total' : 'Eksponaty w bazie: $_total',
        style: const TextStyle(fontSize: 13, color: CupertinoColors.systemGrey),
      ),
    );
  }

  /// Stopka powstaje dopiero blisko końca listy, więc jej zbudowanie dociąga kolejną stronę.
  Widget _buildFooter() {
    if (_error != null) {
      return Column(
        children: [
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CupertinoColors.destructiveRed),
          ),
          CupertinoButton(
            onPressed: _loadNextPage,
            child: const Text('Ponów'),
          ),
        ],
      );
    }
    if (_hasMore) {
      if (!_loading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadNextPage();
        });
      }
      return const Padding(
        padding: EdgeInsets.all(16),
        child: CupertinoActivityIndicator(),
      );
    }
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_filtering ? 'Brak wyników' : 'Brak eksponatów',
            textAlign: TextAlign.center),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Przycisk filtrów w pasku nawigacji: ikona + liczba aktywnych filtrów.
class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.activeCount,
    required this.highlighted,
    required this.onPressed,
  });

  final int activeCount;
  final bool highlighted;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: activeCount > 0 ? 'Filtry, aktywne: $activeCount' : 'Filtry',
      child: CupertinoButton(
        key: const Key('browse-filters'),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(highlighted
                ? CupertinoIcons.line_horizontal_3_decrease_circle_fill
                : CupertinoIcons.line_horizontal_3_decrease_circle),
            if (activeCount > 0) Text(' $activeCount'),
          ],
        ),
      ),
    );
  }
}

class _ExhibitTile extends StatelessWidget {
  const _ExhibitTile({required this.item});

  final ExhibitListItem item;

  @override
  Widget build(BuildContext context) {
    final thumbnail = item.thumbnailB64;
    final subtitle = [item.vendor, item.model]
        .where((e) => e != null && e.isNotEmpty)
        .join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: CupertinoColors.systemGrey6.resolveFrom(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: thumbnail != null
                ? Image.memory(
                    base64Decode(thumbnail),
                    width: 70,
                    height: 70,
                    fit: BoxFit.cover,
                    cacheWidth: 210,
                  )
                : Container(
                    width: 70,
                    height: 70,
                    color: CupertinoColors.systemGrey4,
                    child: const Icon(
                      CupertinoIcons.photo,
                      color: CupertinoColors.systemGrey,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: CupertinoColors.systemGrey,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Icon(
            CupertinoIcons.chevron_forward,
            color: CupertinoColors.systemGrey,
            size: 18,
          ),
        ],
      ),
    );
  }
}
