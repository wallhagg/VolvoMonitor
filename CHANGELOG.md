# Zmiany

## 1.0 (1) — wersja rozwojowa, niewydana

- Pierwszy projekt iOS 26 i rozszerzenie WidgetKit, języki PL/EN oraz symulacja.
- Kanał ELM327 BLE i TCP z kontrolą dozwolonych zapytań, standardowe PID, DTC i Freeze Frame.
- Analiza DPF, historia, wykresy, eksport, alerty, Live Activity i opcjonalna scena CarPlay.
- Pakiet testów SwiftPM oraz konfiguracja CI macOS. Bez aktywnych DID producenta.

## Weryfikacja gałęzi build/ipa

- Odrębne typy widżetów WidgetKit i weryfikacja plików wykonywalnych w IPA.
- Obowiązkowe potwierdzenie PID przez sterownik przed odczytem czujnika. Weryfikacja uprawnień kanału po utracie łączności.
- Weryfikacja zatrzymania silnika na podstawie kolejnych odczytów RPM. Dystans od regeneracji na podstawie drogomierza.
- Eksport CSV i JSON w tle oraz testy protokołu, SwiftData i demonstracji w symulatorze.
