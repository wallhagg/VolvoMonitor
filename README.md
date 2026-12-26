# Volvo Monitor 1.7.3

Natywny projekt SwiftUI dla iPhone’a z iOS 26. Profil docelowy to Volvo V40 II, 2012, 2.0 D4 177 KM, pięć cylindrów. Języki polski i angielski. Brak konta, serwera, reklam i zewnętrznych bibliotek. Aplikacja niezależna od producenta samochodu.

**Status projektu** — kod aplikacji, widżetów i testów jest dostępny. Kompilację aplikacji i widżetów sprawdzono w Xcode na macOS, logikę także na Linuksie. Działanie na drodze, zgodność ECU, BLE, Wi-Fi i CarPlay wymagają prób na sprzęcie. Nie używaj jako jedynego przyrządu diagnostycznego.

## Błąd podczas pracy wskaźników w wersji 1.7.3

Po rozpoczęciu sesji z dodatnimi obrotami aplikacja zachowuje ostatni błąd przerywający monitorowanie lub powodujący pominięcie parametru o niewłaściwej długości. Na postoju wybierz **Diagnostyka → Ostatni błąd monitorowania → Udostępnij błąd JSON**. Sprawdź datę zdarzenia na ekranie. Po ponownym połączeniu wpis pozostaje dostępny do czasu wygaśnięcia raportu sesji. Wcześniejsze wpisy znajdziesz w raportach poszczególnych sesji w Historii.

Mały plik `VolvoMonitor-OBD-error.json` pomija datę, pomiary, odpowiedzi ECU i identyfikatory urządzeń. Podane polecenie to ostatnie zapytanie odnotowane przez transport. Samo jego wystąpienie nie wskazuje przyczyny usterki. Alarmy progowe i kody DTC mają osobne wpisy w dzienniku zdarzeń. Jeżeli ostrzeżenie pojawia się w samochodzie, przerwij monitorowanie i postępuj zgodnie z instrukcją pojazdu.

## IOS-Vlink w wersji 1.7.2

W **Ustawienia → BLE → GATT** wybierz **Automatycznie**, szczególnie jeśli w starszej wersji ręcznie wybrano FFF0. Wybierz własny adapter i wykonaj **Test połączenia OBD** na postoju zgodnie z instrukcją poniżej. Aplikacja rozpoznaje między innymi dwa warianty IOS-Vlink o usługach 18F0 oraz E7810A71. Nazwa urządzenia nie wystarcza do wyboru profilu. W teście sprawdzisz wykrytą usługę. Jeżeli test odczyta obroty i zgłosi ograniczoną dostępność DPF, wróć na pulpit i uruchom monitorowanie dostępnych pomiarów.

## Adapter BLE jest widoczny, ale nie ma pomiarów

Na postoju zamknij inne aplikacje łączące się z adapterem. Wybierz **Ustawienia → BLE → GATT → Automatycznie**, następnie **Szukaj** i swój adapter. Nazwa na liście pochodzi z ogłoszenia lub pamięci iOS. Zgodność potwierdza dopiero sprawdzenie usług i odpowiedzi. Przy pracującym silniku na zewnątrz i zabezpieczonym aucie wybierz **Pulpit → Test połączenia OBD**. Zatrzymaj wcześniej monitorowanie.

- Jeśli próba zatrzyma się przed konfiguracją ELM327, sprawdź zasilanie adaptera, dostęp aplikacji do Bluetooth, wybór urządzenia i obsługę wymienionych profili.
- Jeśli widzisz polecenie AT, aplikacja sprawdza sam adapter. Obowiązuje pełna lista wymaganych potwierdzeń z [opisu protokołu](OBD_PROTOCOL.md).
- Przy 0100 aplikacja sprawdza obsługę odczytów ECU, a przy 010C obroty. Odczyt 0 rpm jest odrębnym wynikiem. Brak części pól DPF nie blokuje pozostałych pomiarów.
- Po zakończeniu testu wróć na pulpit i wybierz **Uruchom**. Przy błędzie zachowaj zrzut sekcji **Ostatnia nieudana próba** lub JSON testu. Raport pomija nazwę i identyfikator adaptera, adres, pomiary i odpowiedzi.

## Dziennik zdarzeń i powiadomienia w wersji 1.7

Wejdź w **Historia → Dziennik zdarzeń**. Wybierz okres i rodzaj zdarzenia. W szczegółach pojedynczej sesji możesz otworzyć jej własny dziennik. Aplikacja grupuje kolejne przekroczenia tego samego progu. Rozwiń wpis, aby sprawdzić ustawiony wtedy próg, najwyższą temperaturę lub najniższe napięcie, liczbę odczytów, czas ostatniego przekroczenia i pierwszy odczyt po powrocie do zakresu. Brak danych, zmiana progu i koniec sesji mają osobne oznaczenia.

Dziennik pokazuje również cykle DPF, kody DTC i czas wykrycia przerw. Filtr okresu uwzględnia pierwszy odczyt zdarzenia. Dla wcześniejszych sesji pozostają znane kody i regeneracje. W pełnym eksporcie JSON znajdziesz także nowe wpisy. Zapis zdarzeń działa niezależnie od zgody na powiadomienia.

Wybierz **Ustawienia → Alarmy** i sprawdź stan powiadomień iOS. Po uzyskaniu zgody możesz wysłać lokalne powiadomienie testowe przy zatrzymanym monitorowaniu i teście OBD. Do symulacji uruchom DEMO z domyślnymi progami. W sekundach 12–16 napięcie spada do 11,4 V, a następnie wraca do 14,2 V. Te wartości pochodzą z symulacji.

## Raport podróży w wersji 1.6

Otwórz **Historia → Raport podróży**. Wybierz tydzień, miesiąc, rok lub całą historię. Data rozpoczęcia decyduje o przypisaniu sesji do okresu. Możesz wybrać sesje z pomiarem paliwa lub bez niego, z regeneracją DPF, z kodami DTC albo z przerwami. Dotknij słupka na wykresie, aby sprawdzić dystans, spalanie lub ilość paliwa. Pod wykresem znajdziesz podsumowanie i listę sesji do porównania.

Sprawdź, dla jakiej części zmierzonego dystansu dostępny był przepływ paliwa. Przy częściowym pokryciu wynik dotyczy tylko zarejestrowanych odcinków. Czas postoju z pracującym silnikiem i paliwo zużyte na postoju są dostępne dla nowych sesji z odpowiednimi odczytami. Wpisz cenę w PLN za litr, aby oszacować koszt zmierzonego zużycia.

Przyciski CSV i JSON w raporcie udostępniają tylko wybrane podsumowania w jednostkach metrycznych wraz z datami. Pełny eksport historii pozostaje na poprzednim ekranie. Cena paliwa nie jest zapisywana ani eksportowana.

## Pulpity i wykresy na żywo w wersji 1.5

W zakładce **Pulpit** wybierz **Jazda**, **Silnik**, **DPF** lub **Paliwo**. Przy aktualizacji z 1.4 układ **Jazda** zachowuje dotychczasowe kafelki. Przed jazdą użyj przycisku z suwakami, aby ustawić kolejność, dodać lub ukryć wskaźniki. Przywrócenie ustawień dotyczy tylko wybranego pulpitu. Przycisk ze strzałkami w prawym górnym rogu włącza duże wskazania dla pierwszych trzech kafelków. Widżet CarPlay ma osobną konfigurację.

Dotknij kafelka na postoju, aby sprawdzić źródło, czas ostatniej aktualizacji i wykres z jednej lub pięciu minut. Przesunięcie palcem po wykresie wybiera najbliższą próbkę. Min i Max dotyczą widocznego okna w wybranych jednostkach. Linia przerywana oznacza ustawiony próg temperatury lub napięcia. Przekroczenia tych progów pojawiają się także na pulpitach z ukrytym kafelkiem. Włączenie powiadomień pozostaje osobną decyzją.

Po utracie łączności wykres bieżący się zeruje. Zapisane wcześniej próbki jazdy pozostają w **Historii** zgodnie z ustawieniami retencji. Żaden pulpit nie rozszerza listy zapytań do sterownika. Dla niedostępnych parametrów zobaczysz kreskę.

## Test połączenia OBD w wersji 1.4

Wybierz **Pulpit → Test połączenia OBD** albo otwórz test w **Ustawieniach**. Na początek użyj trybu DEMO. W tym przykładzie aplikacja odczyta 800 rpm oraz temperaturę przed DPF. Sterownik symulowany nie zgłasza pola temperatury za filtrem. Pojawi się informacja o ograniczonym dostępie do danych.

Przed testem z autem przeczytaj [procedurę prób](TESTING.md). Zatrzymaj monitorowanie, wybierz własny adapter BLE i profil GATT lub sieć Wi-Fi i adres adaptera. Wybierz **Rozpocznij test**. Aplikacja sprawdza łącze, konfigurację ELM327, mapę parametrów, obroty i dostępność czterech pól DPF. Przy 0 rpm kończy próbę po odczycie obrotów. Brak standardowego pola nie przesądza o sprawności filtra.

Próba kończy się rozłączeniem. Możesz ją też anulować. Nie uruchamia zapisu jazdy. Wynik pozostaje w pamięci do rozpoczęcia monitorowania, kolejnej próby, zmiany konfiguracji połączenia lub zamknięcia procesu. **Udostępnij wynik testu JSON** przekazuje informacje o dostępności bez wartości czujników, czasu ani identyfikatorów. Odrębny pełny raport ECU zawiera więcej danych.

## Historia skanów DTC w wersji 1.3

Wybierz **Diagnostyka → Historia skanów DTC**. Wyszukaj kod, np. P0401, otwórz skan i wybierz wcześniejszy odczyt tego samego samochodu. Aplikacja porównuje osobno kody zapisane (03), oczekujące (07) i trwałe (0A) z ECU silnika. Brak lub błąd odpowiedzi w danej kategorii wyłącza jej porównanie. Samo zniknięcie kodu nie dowodzi usunięcia przyczyny. Aplikacja nie identyfikuje automatycznie pojazdu.

W szczegółach widać daty, opisy dostępnych kodów i parametry ramki Freeze Frame 00, o ile sterownik je zwrócił. Skorzystaj z **Udostępnij skan JSON**, aby przekazać pojedynczy odczyt. Plik może zawierać czas i prędkość. Szczegóły skanów podlegają retencji próbek. W starszych sesjach pozostaje dotychczasowe podsumowanie. Demo generuje cztery skany, w tym P0401 z ramką i niepełny odczyt. Funkcja kasowania błędów pozostaje niedostępna.

## Historia DPF w wersji 1.2

Na karcie **DPF** wybierz okres, a następnie dowolny dzień z interesującego tygodnia, miesiąca lub roku. Sekcja statystyk pokazuje wyniki z całego okresu. Poniżej możesz ograniczyć listę i eksport do jednego wyniku obserwacji. Otwórz cykl, aby obejrzeć temperatury przed i za filtrem, różnicę ciśnień lub inne dostępne pomiary. Dotknięcie wykresu pokazuje wartość i czas próbki. Po wygaśnięciu próbek nadal można otworzyć podsumowanie.

Aplikacja odróżnia zaobserwowany początek od pierwszego odczytu w trakcie wypalania. Starsze zapisy i niepełne obserwacje widać w historii. Do średnich trafiają tylko cykle z zaobserwowanym początkiem i końcem. Litera **n** oznacza liczbę cykli lub par użytych do obliczeń. Osobny eksport DPF do CSV lub JSON obejmuje wybrane zamknięte obserwacje. Zawiera daty, przebiegi i pomiary. Przed udostępnieniem sprawdź zawartość.

## Raport odczytów ECU

Po rozpoczęciu sesji z adapterem wejdź w **Diagnostyka → Raport odczytów ECU**. Sprawdź flagę regeneracji, różnicę ciśnień i temperatury DPF. Przy każdym PID znajdziesz czas ostatniej odpowiedzi i rozwijane bajty danych, jeśli udało się je odczytać. Raport odróżnia brak obsługi PID, brak konkretnego pola, oczekiwanie na odczyt, brak danych oraz nieprawidłową odpowiedź. W historii sesji otworzysz zachowany raport. Demo pokazuje przykładowe pomiary i pomija raport ECU.

Na postoju możesz wybrać **Odczytaj identyfikator kalibracji**. Aplikacja nie pobiera VIN. Raport JSON może zawierać CALID, prędkość, przebieg i czasy odczytów. Udostępniaj go świadomie. Nazwy D5204T4 i EDC17CP48 opisują zakładany profil. Weryfikacja egzemplarza wymaga danych referencyjnych.

## Pierwsze uruchomienie

Otwórz [projekt Xcode](VolvoMonitor.xcodeproj) w Xcode 26 na Macu. Wybierz schemat VolvoMonitor i symulator iPhone’a z iOS 26. Na pulpicie wybierz **Uruchom**. Domyślne demo trwa około 140 s. Nie wymaga skanera. Pierwsza regeneracja zaczyna się po 30 s. Później pojawia się P0401, druga regeneracja, przerwanie i utrata połączenia. Dane symulowane mają własną bazę.

Do użycia w aucie najpierw przeczytaj [instalację](INSTALLATION.md) i [procedurę testów](TESTING.md). Zacznij na postoju. **Tylko odczyt**. Brak kasowania błędów, terminala, sterowania lub wymuszania regeneracji. Dane DPF wymagają obsługi odpowiednich PID przez ECU. Kreska oznacza brak aktualnego wyniku.

| Widok | Funkcje |
|---|---|
| Pulpit | Połączenie, zegary, stan regeneracji, źródło i czas pomiarów |
| DPF | Odczyty, zakończone i niepewne cykle, statystyki okresowe |
| Historia | Dziennik zdarzeń, sesje, porównanie wykresów, eksport CSV i JSON |
| Diagnostyka | Kody zapisane, oczekujące i trwałe, ramka zamrożona, dostępność PID |
| Ustawienia | Adapter, kolejność i widoczność, jednostki, alarmy, częstotliwości, retencja |

## Dla programisty

Uruchom `swift test` w katalogu repozytorium. Pakiet SwiftPM obejmuje rdzeń i testy. Do budowania aplikacji użyj pliku xcodeproj. Workflow [ios.yml](.github/workflows/ios.yml) buduje aplikację i widżety na iPhone’a, udostępnia niepodpisany plik IPA przez 14 dni i uruchamia testy. Szczegóły w [instrukcji instalacji](INSTALLATION.md).

[Architektura](ARCHITECTURE.md) · [Audyt bezpieczeństwa](SAFETY.md) · [Protokół](OBD_PROTOCOL.md) · [Dane i źródła](PID_DATABASE.md) · [CarPlay](CARPLAY.md) · [Stan i ograniczenia](TODO.md) · [Zmiany](CHANGELOG.md)
