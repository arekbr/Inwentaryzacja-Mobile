import 'package:flutter/foundation.dart';

/// Kolumny sortowania — te same klucze co whitelista `sort` w backendzie.
const sortOptions = <String, String>{
  'name': 'Nazwa',
  'vendor': 'Producent',
  'model': 'Model',
  'type': 'Typ',
  'year': 'Rok produkcji',
  'status': 'Status',
  'storage': 'Miejsce',
};

/// Filtry i sortowanie listy eksponatów (`GET /api/v1/exhibits`).
/// Nazwy słownikowe trzymamy tylko do wyświetlenia na ekranie filtrów.
@immutable
class ExhibitFilters {
  const ExhibitFilters({
    this.typeId,
    this.typeName,
    this.vendorId,
    this.vendorName,
    this.statusId,
    this.statusName,
    this.placeId,
    this.placeName,
    this.hasPhotos,
    this.sort = 'name',
    this.order = 'asc',
  });

  static const none = ExhibitFilters();

  final String? typeId;
  final String? typeName;
  final String? vendorId;
  final String? vendorName;
  final String? statusId;
  final String? statusName;
  final String? placeId;
  final String? placeName;

  /// null = wszystkie, true = tylko ze zdjęciem, false = tylko bez zdjęcia
  final bool? hasPhotos;
  final String sort;
  final String order;

  int get activeCount =>
      [typeId, vendorId, statusId, placeId].where((e) => e != null).length +
      (hasPhotos != null ? 1 : 0);

  bool get sortChanged => sort != 'name' || order != 'asc';

  Map<String, String> toQuery() => {
    'type_id': ?typeId,
    'vendor_id': ?vendorId,
    'status_id': ?statusId,
    'storage_place_id': ?placeId,
    if (hasPhotos != null) 'has_photos': hasPhotos.toString(),
    'sort': sort,
    'order': order,
  };
}
