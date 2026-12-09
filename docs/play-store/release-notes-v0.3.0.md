---
title: Release notes — v0.3.0
permalink: /play-store/release-notes-v0.3.0/
---

# Release Notes — v0.3.0 (wyszukiwanie)

## Tekst do Play Console — pole „Co nowego" (max 500 znaków per locale)

### Polski (pl-PL)

```
Wyszukiwanie w bazie eksponatów.

• Pole „Szukaj” nad listą: nazwa, opis, numer seryjny, producent, model — wyniki pojawiają się w trakcie pisania
• Filtry: typ, producent, status, miejsce, ze zdjęciem / bez zdjęcia
• Sortowanie po nazwie, producencie, modelu, typie, roku, statusie lub miejscu, rosnąco albo malejąco
• Licznik znalezionych eksponatów
```

### English (en-US)

```
Search in the exhibit database.

• "Search" field above the list: name, description, serial number, manufacturer, model — results appear as you type
• Filters: type, manufacturer, status, location, with / without photo
• Sort by name, manufacturer, model, type, year, status or location, ascending or descending
• Count of exhibits found
```

> 🔴 Listing sklepu ma **jeden język (pl-PL)** — Console podsuwa wyłącznie ten tag. Tekst en-US
> zostaje tu na wypadek dodania drugiego języka listingu.
> Wyszukiwanie wymaga backendu w wersji 0.0.7 lub nowszej; starszy backend ignoruje nowe
> parametry i zwraca pełną listę.

## Co dokładnie poszło do wydania

| Zmiana | Plik | Dowód |
|---|---|---|
| Parametry `q`, filtry i sortowanie w `GET /api/v1/exhibits` | `backend/app/api/exhibits.py` | testy `backend/tests/` (nowe padają na starym kodzie) |
| Pole szukania, ekran Filtry, wybór ze słownika | `android-app/qml/ExhibitListPage.qml`, `FilterPage.qml`, `PickerPage.qml` | emulator API 36 |
| Pierwsze ładowanie listy po aktywacji strony | `android-app/qml/ExhibitListPage.qml` | odpowiedź nie przepada w trakcie animacji |
| Wersja 0.3.0 | `android-app/CMakeLists.txt` | `versionName` w manifeście AAB |
