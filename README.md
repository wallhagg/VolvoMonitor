# Volvo Monitor

Natywny projekt SwiftUI dla iPhone’a z iOS 26. Profil docelowy to Volvo V40 II, 2012, 2.0 D4 177 KM, pięć cylindrów. Języki polski i angielski. Brak konta, serwera, reklam i zewnętrznych bibliotek. Aplikacja niezależna od producenta samochodu.

**Status projektu** — kod aplikacji, widżetów i testów jest dostępny. Kompilację aplikacji i widżetów sprawdzono w Xcode na macOS, logikę także na Linuksie. Działanie na drodze, zgodność ECU, BLE, Wi-Fi i CarPlay wymagają prób na sprzęcie. Nie używaj jako jedynego przyrządu diagnostycznego.

## Pierwsze uruchomienie

Otwórz [projekt Xcode](VolvoMonitor.xcodeproj) w Xcode 26 na Macu. Wybierz schemat VolvoMonitor i symulator iPhone’a z iOS 26. Na pulpicie wybierz **Uruchom**. Domyślne demo trwa około 140 s. Nie wymaga skanera. Pierwsza regeneracja zaczyna się po 30 s. Później pojawia się P0401, druga regeneracja, przerwanie i utrata połączenia. Dane symulowane mają własną bazę.

Do użycia w aucie najpierw przeczytaj [instalację](INSTALLATION.md) i [procedurę testów](TESTING.md). Zacznij na postoju. **Tylko odczyt**. Brak kasowania błędów, terminala, sterowania lub wymuszania regeneracji. Dane DPF wymagają obsługi odpowiednich PID przez ECU. Kreska oznacza brak aktualnego wyniku.

| Widok | Funkcje |
|---|---|
| Pulpit | Połączenie, zegary, stan regeneracji, źródło i czas pomiarów |
| DPF | Odczyty, zakończone i niepewne cykle, statystyki okresowe |
| Historia | Sesje, porównanie wykresów, eksport CSV i JSON |
| Diagnostyka | Kody zapisane, oczekujące i trwałe, ramka zamrożona, dostępność PID |
| Ustawienia | Adapter, kolejność i widoczność, jednostki, alarmy, częstotliwości, retencja |

## Dla programisty

Uruchom `swift test` w katalogu repozytorium. Pakiet SwiftPM obejmuje rdzeń i testy. Do budowania aplikacji użyj pliku xcodeproj. Workflow [ios.yml](.github/workflows/ios.yml) buduje aplikację i widżety na iPhone’a, udostępnia niepodpisany plik IPA przez 14 dni i uruchamia testy. Szczegóły w [instrukcji instalacji](INSTALLATION.md).

[Architektura](ARCHITECTURE.md) · [Audyt bezpieczeństwa](SAFETY.md) · [Protokół](OBD_PROTOCOL.md) · [Dane i źródła](PID_DATABASE.md) · [CarPlay](CARPLAY.md) · [Stan i ograniczenia](TODO.md) · [Zmiany](CHANGELOG.md)
