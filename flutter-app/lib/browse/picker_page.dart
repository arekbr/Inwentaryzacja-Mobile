import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../dictionaries/dict_item.dart';

/// Pozycja „bez filtra” zwracana z [PickerPage] (id puste).
const anyChoice = DictItem(id: '', name: '');

/// Wybór jednej wartości: ze słownika backendu ([source]) albo ze stałej listy ([items]).
/// Zwraca [DictItem] przez `Navigator.pop`; [anyChoice] = bez filtra; null = wycofanie.
class PickerPage extends ConsumerStatefulWidget {
  const PickerPage({
    super.key,
    required this.title,
    this.source,
    this.items = const [],
    this.selectedId,
    this.anyLabel = 'Dowolny',
  });

  final String title;
  final ProviderListenable<AsyncValue<List<DictItem>>>? source;
  final List<DictItem> items;
  final String? selectedId;

  /// Etykieta pozycji „bez filtra”; null = brak takiej pozycji (np. sortowanie).
  final String? anyLabel;

  @override
  ConsumerState<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends ConsumerState<PickerPage> {
  String _needle = '';

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final AsyncValue<List<DictItem>> data = source == null
        ? AsyncData(widget.items)
        : ref.watch(source);

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(widget.title)),
      child: SafeArea(
        child: data.when(
          loading: () => const Center(child: CupertinoActivityIndicator()),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                e.toString(),
                textAlign: TextAlign.center,
                style: const TextStyle(color: CupertinoColors.destructiveRed),
              ),
            ),
          ),
          data: (all) => _buildList(context, all),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, List<DictItem> all) {
    final needle = _needle.trim().toLowerCase();
    final visible = needle.isEmpty
        ? all
        : all.where((e) => e.name.toLowerCase().contains(needle)).toList();
    final showAny = widget.anyLabel != null && needle.isEmpty;
    final rows = <DictItem>[if (showAny) anyChoice, ...visible];
    final selected = widget.selectedId ?? '';

    return Column(
      children: [
        if (all.length > 12)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: CupertinoSearchTextField(
              placeholder: 'Zawęź listę',
              onChanged: (v) => setState(() => _needle = v),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Brak pozycji'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final item = rows[i];
                    final isAny = item.id.isEmpty;
                    return CupertinoListTile(
                      title: Text(
                        isAny ? widget.anyLabel! : item.name,
                        style: isAny
                            ? const TextStyle(color: CupertinoColors.systemGrey)
                            : null,
                      ),
                      trailing: item.id == selected
                          ? const Icon(
                              CupertinoIcons.check_mark,
                              color: CupertinoColors.activeBlue,
                            )
                          : null,
                      onTap: () => Navigator.of(context).pop(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
