# Volvo Monitor — stan prac
Każdy etap dotyczy implementacji w repozytorium. Walidacja iOS i auta jest osobna.

- [x] 1. Analiza źródeł. Sprawdzono struktury JSON OBDb i python-OBD. Brak identyfikacji ECU tego egzemplarza. Apple i Volvo zwróciły HTTP 403.
- [x] 2. Modele SwiftPM i MVVM. Swift 6.2 na Linux, test świeżości i jednostek przeszedł.
- [x] 3. Pulpit i symulacja. Test cyklu demo oraz analiza składni SwiftUI.
- [x] 4. BLE, TCP, Bonjour, lista odczytów i granice wiadomości. Testy parsera strumienia i odmowy niedozwolonych komend.
- [x] 5. ISO-TP, kolejka, bitmapy, DTC, Freeze Frame i standardowe PID. Testy poprawnych i uszkodzonych ramek.
- [x] 6. Przegląd profilu Volvo. Brak potwierdzenia pary D5204T4 i EDC17CP48 dla egzemplarza. Rozszerzenia zablokowane, test odmowy 22.
- [x] 7. DPF z flagi 018B, statystyki cyklu i wyniki niepewne. Test zakończenia, przerwania i utraty danych.
- [x] 8. Historia, wykresy i eksport. Test JSON, CSV, średnich i przerwy. SwiftData do sprawdzenia na iOS.
- [x] 9. Trzy widżety i Live Activity. Test zakodowania, odtworzenia i wygaśnięcia stanu. Prezentacja CarPlay do sprawdzenia.
- [x] 10. Projekt Xcode, dokumentacja, testy rdzenia, kontrola składni, konfiguracja CI.

- [x] 11. Raport ECU 1.1, odczyt kalibracji na żądanie, standardowe pola doładowania, EGT i regeneracji.

- [x] 12. Analiza i filtrowanie cykli DPF, wykresy próbek z zakresu czasu, dedykowany eksport, zgodność z historią 1.1.

- [x] 13. Historia DTC, porównania, częściowe odpowiedzi, zachowanie ramek i eksport wybranego skanu.

- [x] 14. Test połączenia OBD, walidacja konfiguracji, wyniki pól DPF i ograniczony eksport JSON.

- [x] 15. Cztery pulpity, duże wskazania, indywidualne wykresy bieżące, zachowanie konfiguracji 1.4.

- [x] 16. Raport podróży 1.6, pokrycie pomiarem paliwa, postój z pracującym silnikiem, szacowany koszt i eksport wybranego okresu.

- [x] 17. Dziennik zdarzeń 1.7, historia przekroczeń progów, stan uprawnień i lokalny test powiadomień.

## Otwarte punkty
- [ ] Sprawdzić interaktywne działanie alertów, widżetów, SwiftData na dysku i ActivityKit na iPhonie.
- [ ] Sprawdzić podpis obu celów, profile i instalację na iPhonie. Weryfikacja CarPlay i bieżących wytycznych Apple pozostaje otwarta.
- [ ] Przeprowadzić procedurę z TESTING.md dla każdego rzeczywistego adaptera, w tym zablokowanego ekranu i start-stop.
- [ ] Potwierdzić dokładny silnik oraz wersję ECM. Nie aktywować dedykowanych DID bez dokumentacji i danych referencyjnych. Sadza i popiół wyłącznie w demo. Korekty wtrysków niedostępne.
- [ ] Rozszerzać ograniczony słownik DTC o zweryfikowane tłumaczenia. Zmierzyć zużycie energii i pamięci przy długiej jeździe i eksporcie na iPhonie.
