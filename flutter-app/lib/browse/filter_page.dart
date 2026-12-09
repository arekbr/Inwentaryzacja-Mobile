import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../dictionaries/dict_item.dart';
import '../dictionaries/dictionaries_provider.dart';
import 'exhibit_filters.dart';
import 'picker_page.dart';

/// Filtry i sortowanie listy. Zwraca [ExhibitFilters] przez `Navigator.pop`
/// po „Pokaż wyniki”; powrót strzałką = bez zmian (null).
class FilterPage extends StatefulWidget {
  const FilterPage({super.key, required this.initial});

  final ExhibitFilters initial;

  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  late DictItem? _type = _item(widget.initial.typeId, widget.initial.typeName);
  late DictItem? _vendor = _item(
    widget.initial.vendorId,
    widget.initial.vendorName,
  );
  late DictItem? _status = _item(
    widget.initial.statusId,
    widget.initial.statusName,
  );
  late DictItem? _place = _item(
    widget.initial.placeId,
    widget.initial.placeName,
  );
  late bool? _hasPhotos = widget.initial.hasPhotos;
  late String _sort = widget.initial.sort;
  late String _order = widget.initial.order;

  static DictItem? _item(String? id, String? name) =>
      id == null ? null : DictItem(id: id, name: name ?? id);

  Future<DictItem?> _pick(
    String title,
    ProviderListenable<AsyncValue<List<DictItem>>> source,
    DictItem? current,
  ) async {
    final picked = await Navigator.of(context).push<DictItem>(
      CupertinoPageRoute(
        builder: (_) =>
            PickerPage(title: title, source: source, selectedId: current?.id),
      ),
    );
    if (picked == null) return current; // wycofanie strzałką
    return picked.id.isEmpty ? null : picked;
  }

  void _clear() => setState(() {
    _type = _vendor = _status = _place = null;
    _hasPhotos = null;
    _sort = 'name';
    _order = 'asc';
  });

  ExhibitFilters _result() => ExhibitFilters(
    typeId: _type?.id,
    typeName: _type?.name,
    vendorId: _vendor?.id,
    vendorName: _vendor?.name,
    statusId: _status?.id,
    statusName: _status?.name,
    placeId: _place?.id,
    placeName: _place?.name,
    hasPhotos: _hasPhotos,
    sort: _sort,
    order: _order,
  );

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Filtry'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _clear,
          child: const Text('Wyczyść'),
        ),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            CupertinoListSection.insetGrouped(
              header: const Text('Filtry'),
              children: [
                _row('Typ', _type, () async {
                  final v = await _pick('Typ', typesProvider, _type);
                  if (mounted) setState(() => _type = v);
                }),
                _row('Producent', _vendor, () async {
                  final v = await _pick('Producent', vendorsProvider, _vendor);
                  if (mounted) setState(() => _vendor = v);
                }),
                _row('Status', _status, () async {
                  final v = await _pick('Status', statusesProvider, _status);
                  if (mounted) setState(() => _status = v);
                }),
                _row('Miejsce', _place, () async {
                  final v = await _pick(
                    'Miejsce',
                    storagePlacesProvider,
                    _place,
                  );
                  if (mounted) setState(() => _place = v);
                }),
              ],
            ),
            _sectionLabel('Zdjęcia'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: CupertinoSlidingSegmentedControl<String>(
                groupValue: _hasPhotos == null ? 'all' : _hasPhotos.toString(),
                children: const {
                  'all': Text('Wszystkie'),
                  'true': Text('Ze zdjęciem'),
                  'false': Text('Bez zdjęcia'),
                },
                onValueChanged: (v) => setState(
                  () =>
                      _hasPhotos = v == null || v == 'all' ? null : v == 'true',
                ),
              ),
            ),
            CupertinoListSection.insetGrouped(
              header: const Text('Sortowanie'),
              children: [
                CupertinoListTile(
                  title: const Text('Według'),
                  additionalInfo: Text(sortOptions[_sort] ?? _sort),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () async {
                    final picked = await Navigator.of(context).push<DictItem>(
                      CupertinoPageRoute(
                        builder: (_) => PickerPage(
                          title: 'Sortuj według',
                          items: [
                            for (final e in sortOptions.entries)
                              DictItem(id: e.key, name: e.value),
                          ],
                          selectedId: _sort,
                          anyLabel: null,
                        ),
                      ),
                    );
                    if (picked != null && mounted) {
                      setState(() => _sort = picked.id);
                    }
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: CupertinoSlidingSegmentedControl<String>(
                groupValue: _order,
                children: const {
                  'asc': Text('Rosnąco'),
                  'desc': Text('Malejąco'),
                },
                onValueChanged: (v) => setState(() => _order = v ?? 'asc'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              child: CupertinoButton.filled(
                onPressed: () => Navigator.of(context).pop(_result()),
                child: const Text('Pokaż wyniki'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, DictItem? value, VoidCallback onTap) =>
      CupertinoListTile(
        title: Text(label),
        additionalInfo: Text(value?.name ?? 'Dowolny'),
        trailing: const CupertinoListTileChevron(),
        onTap: onTap,
      );

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(36, 8, 20, 6),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontSize: 13, color: CupertinoColors.systemGrey),
    ),
  );
}
