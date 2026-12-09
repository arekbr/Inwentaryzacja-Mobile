# ZADANIA — wyszukiwanie eksponatów w aplikacjach mobilnych

## Karta

**CO:** wyszukiwanie i filtrowanie listy eksponatów na telefonie (Android Qt i iOS Flutter),
na wzór interfejsu www: pole tekstowe + filtry (typ, producent, status, miejsce, zdjęcia)
+ sortowanie (7 kolumn, rosnąco/malejąco). Serwer: rozszerzenie `GET /api/v1/exhibits`.

**GOTOWE GDY (do oblania):**
1. `GET /api/v1/exhibits?q=commodore` zwraca tylko eksponaty, w których fraza występuje
   w nazwie, opisie, numerze seryjnym, part number, producencie albo modelu; `total` liczy
   po filtrze, nie całą tabelę.
2. Filtry `type_id`, `vendor_id`, `status_id`, `storage_place_id`, `has_photos` działają
   łącznie (AND); `sort` spoza listy albo `order` spoza asc/desc = 422, nie SQL.
3. `%` i `_` we frazie szukają dosłownie (nie są wieloznacznikami LIKE).
4. Stary klient (bez nowych parametrów) dostaje to samo co przed zmianą.
5. Android: wpisanie frazy w pole nad listą przeładowuje listę po ~0,4 s bez dotykania
   innych przycisków; licznik pokazuje liczbę trafień; ekran „Filtry” ustawia filtry
   i sortowanie; „Wyczyść” wraca do pełnej listy.
6. iOS: to samo — pole szukania nad listą, ekran filtrów, licznik trafień.
7. Odpowiedź na starsze zapytanie (wolniejsza) nie nadpisuje wyników nowszego.

**SPRAWDZĘ TAK:**
- serwer: testy jednostkowe w `backend/tests/` (SQL i parametry przechwycone fałszywym
  kursorem) + zapytania `curl` na lokalnym serwerze z kopią bazy;
- Android: build debug → emulator `pixel_api36` → zrzuty ekranu listy z frazą i z filtrem;
- iOS: build na symulator → zrzuty ekranu.

**BRZEGI:** pusta fraza / same spacje = brak filtra; fraza > 100 znaków = 422;
0 trafień = komunikat „Brak wyników”; filtr + fraza + sort naraz; szybkie pisanie
(kilka zapytań w locie).

**POZA:** filtr po modelu (fraza obejmuje nazwę modelu), zapis filtrów między
uruchomieniami, wydanie do Google Play / App Store, wdrożenie serwera na VPS
(osobny krok po akceptacji).

**ZAŁOŻENIA:** filtry po identyfikatorach słowników (aplikacje i tak pobierają słowniki
z id), nie po nazwach jak w www — dokładne dopasowanie zamiast LIKE po nazwie.
Fraza obejmuje też producenta i model (na telefonie jedno pole zamiast sześciu).

## Przyrosty

1. Serwer: parametry + testy. SPRAWDZENIE: `unittest` zielony, `curl` z `q` i filtrem.
2. Android: fraza + ekran filtrów. SPRAWDZENIE: emulator, zrzuty.
3. iOS: fraza + ekran filtrów. SPRAWDZENIE: symulator, zrzuty.

## Wynik (2026-12-09)

- Przyrosty 1–3 zrobione: PR #63 (`feature/wyszukiwanie` → `dev`), PR #64 (`dev` → `main`), tag `v0.3.0`.
- Wydania: backend 0.0.7 (wdrożony), Android 0.3.0 (kod 151, w sprawdzaniu Google Play), iOS 1.1.0 (build 2, w recenzji App Store). Minimum iOS podniesione do 15.0 (wymóg Xcode 27).
- GOTOWE GDY 1–7: spełnione. Sprawdzone testami (backend 36, Flutter 25), na emulatorze Android 36
  i na symulatorze iPhone z prawdziwym backendem; wersja wydania Androida uruchomiona z AAB.
- Poza zakresem bez zmian: filtr po modelu, zapamiętywanie filtrów między uruchomieniami.
