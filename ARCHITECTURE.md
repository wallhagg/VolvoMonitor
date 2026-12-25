# Architektura

## Przepływ danych

1. SwiftUI tworzy pojedynczy obiekt Monitor na głównym aktorze. Preferences zapisuje wybory w UserDefaults. Ustawienia połączenia są zablokowane w trakcie sesji. Zmiana trybu zamyka połączenie i przełącza historię.
2. Transport implementuje Adapter. Jeden odbiornik przetwarza fragmenty TCP lub notyfikacje BLE do promptu ELM. Channel ogranicza tempo, Request weryfikuje bajty tuż przed wysłaniem. Core nie zależy od Apple SDK.
3. PollQueue korzysta z map dostępności. OBD waliduje ramki i przelicza wartości. Demo pomija transport, po czym korzysta z tej samej logiki sesji, alarmów i udostępniania stanu.
4. Monitor przechowuje znaczniki czasu, odrzuca stare odczyty i wylicza wartości pochodne. Zerowe obroty nie zamykają sesji po jednej próbce. Przy trzech kolejnych zerach nasłuch kończy się. Start-stop również może zakończyć sesję. Kolejny start wymaga wybrania Uruchom.
5. Trip gromadzi ważone czasem sumy. Dystans to suma prędkości razy czas w godzinach. Czas jazdy obejmuje dodatnią prędkość. Średnie spalanie uwzględnia wyłącznie odcinki z jednoczesnym pomiarem prędkości i przepływu. Brak prędkości oznacza brak wkładu do dystansu. Bez żadnego mierzonego odcinka wynik dystansu pozostaje niedostępny. Przerwy nie są interpolowane.
6. Delivery publikuje stan do App Group i ActivityKit. Alarm wymaga włączenia. Przekroczenie progu wyzwala alert na zboczu, powtórzenie danego typu jest blokowane przez 60 s. Kody są deduplikowane według kategorii i kodu w obrębie historii. Mowa respektuje wskazówkę iOS o wyciszeniu i nie kolejkuje kolejnych wypowiedzi.

## Dane i prywatność

SwiftData używa dwóch lokalnych konfiguracji Simulation i Vehicle bez CloudKit. Summary zawiera zakodowane podsumowanie, Detail próbki co około 5 s i zdarzenia. Przy otwarciu magazynu lub zmianie retencji usuwane są stare szczegóły. Przetrwają podsumowania i regeneracje. Otwarte sesje po awaryjnym zamknięciu dostają przerwę. Zapisy mogą utracić ostatnie sekundy przed ubiciem procesu.

Opcjonalne pole Trip.vehicleReport przechowuje mapę obsługi, ostatni wynik dla każdego dozwolonego PID, czas, poprawne bajty danych i opcjonalny CALID. Raport wygasa z końcem okresu retencji liczonego od ostatniego pomiaru sesji przy kolejnym ładowaniu magazynu. Podsumowanie pozostaje. Demo nie tworzy raportu. Osobny eksport JSON używa Transferable i stałej nazwy pliku. Zwykły eksport historii JSON również zawiera zachowane raporty. Wygasanie danych w aplikacji nie usuwa udostępnionych kopii.

CSV ma wiersze trip, reading, gap, DTC, freeze oraz statusy cykli. JSON przechowuje pełne struktury, w tym Freeze Frame. Jednostki archiwum są metryczne niezależnie od preferencji. Czas eksportu zapisano w ISO 8601. Plik powstaje w chronionym katalogu tymczasowym. Udostępnij go świadomie. Eksport używa osobnego kontekstu SwiftData poza głównym aktorem. Próbki są pobierane dla jednej sesji naraz. CSV jest zapisywany porcjami około 256 KiB, a JSON po jednej sesji. Anulowanie lub błąd zapisu usuwa niekompletny plik. Pamięć potrzebna do eksportu i wykresów zależy nadal od długości pojedynczej sesji.

## Analiza DPF

CycleAnalysis przypisuje obserwacje do lokalnego okresu według daty pierwszej aktywnej flagi. Przedział obejmuje początek i wyklucza początek kolejnego okresu. Filtr wyniku zawęża listę i eksport. Wykresy korzystają z odczytu SwiftData w osobnym kontekście dla wybranej sesji i granic czasowych. Brak pola, przerwa w danych lub odstęp powyżej 15 sekund rozdzielają linie. Konwersja jednostek jest wspólna dla wykresów i etykiet.

CycleExport buduje osobny zestaw pól CSV/JSON w jednostkach metrycznych. Eksport obejmuje również wyniki nieznane, o ile obserwacja ma czas końcowy. Zachowuje informację o źródle, statusie i obserwacji początku. Brak pola observedStart w JSON lub pusta kolumna observed_start w CSV oznacza zapis sprzed 1.2. Czasy oznaczają ramy obserwacji. Eksport DPF pomija identyfikatory sesji i kalibracji, surowe ramki, kody usterek oraz próbki jazdy.

## Historia skanów od 1.3

Monitor tworzy nowy DTCScan dla każdego odczytu. Po każdej odpowiedzi zapisuje stan pod tym samym identyfikatorem w Trip.scans. Rozłączenie pozostawia zapis z odebranymi odpowiedziami. Niezakończony skan bez żadnej odpowiedzi nie tworzy wpisu. Lista aktywnych zapytań powstaje wyłącznie ze stałych Request. Historia nie jest wznawiana po połączeniu. Ostatnie polecenie Freeze Frame nie warunkuje ważności niezależnych odpowiedzi DTC. Zapisy skanu nie zmieniają czasu ostatniej próbki telemetrycznej.

Wczytanie magazynu usuwa szczegółowe skany starsze niż okres retencji. Zachowane zostają kody wykryte w sesji. Zbiorczy JSON historii zawiera zachowane skany, a dotychczasowy CSV podsumowuje kody sesji i jej ostatnią ramkę. Dedykowany JSON skanu zawiera tylko wyniki kategorii, czasy, kody i odczyty ramki z jednostkami. Historia pojazdu jest wspólna dla BLE i Wi-Fi. Użytkownik wybiera skany tego samego auta. Tryb demo korzysta z osobnego magazynu.

## Jednorazowa próba łącza

Monitor rozdziela wyszukiwanie, test połączenia i monitorowanie. Test tworzy osobny Channel z Transport albo DemoCheckAdapter. Identyfikator próby chroni wynik przed spóźnionymi odpowiedziami po anulowaniu. Callback po konfiguracji ELM rozdziela etap adaptera i etap odczytu map PID. Model ConnectionCheck przechowuje tylko próbkę z bieżącego testu. Wartości i status flagi są wyłączone z CodingKeys. Test nie zapisuje próbek w SwiftData ani nie publikuje odczytów w widżetach. Raport możliwości zawiera tylko tryb, etap, wynik, ewentualny powód, liczbę obsługiwanych PID aplikacji i wyniki pól.

## Pulpity i próbki bieżące

Preferences zachowuje pole order z 1.4 dla pulpitu Jazda. Opcjonalne pola przechowują aktywną stronę, pozostałe układy i duży rozmiar. Widżet korzysta z osobnej listy. Zmiany pulpitu nie uruchamiają od nowa PollQueue ani sesji.

LiveHistory przechowuje w pamięci do 1201 punktów na parametr. Przy dopisaniu próbki usuwa punkty starsze niż pięć minut w danej serii. Widok zawsze filtruje po czasie. Do serii odczytów ECU trafiają wyłącznie pola z bieżącej odpowiedzi. Przeliczenia doładowania, spalania i dystansu są próbkowane po aktualizacji danych wejściowych. Zaniki pól i odstępy powyżej 15 sekund rozdzielają linie. Zmiana jednostek przelicza widoczne próbki przed obliczeniem minimum i maksimum. Utrata łączności lub zakończenie sesji usuwa bufor. Próbki trwałe i raporty pozostają w dotychczasowym magazynie.

## Raport podróży

Trip przechowuje opcjonalny FuelObservation w dotychczasowym JSON podsumowania. Prędkość równa zero i dodatnie RPM wyznaczają postój z pracującym silnikiem. Przepływ w l/h razy czas w sekundach podzielony przez 3600 daje zużycie w litrach. Liczniki rozróżniają dostępność pomiaru, postój i część postoju z pomiarem przepływu. Brak licznika w starszych sesjach nie pozwala ustalić postoju. Dodatnia objętość lub dystans z przepływem potwierdzają pomiar w starszej sesji.

TripAnalysis wybiera zakończone sesje z bieżącego trybu na podstawie początku sesji w półotwartym przedziale kalendarzowym. TripTotals sumuje litry, w tym postój, i dystans dla okresów ze znaną prędkością i przepływem. Powyżej 0,01 km oblicza 100 × suma litrów / suma kilometrów z pomiarem. Pokrycie odnosi się do dystansu z dostępnej prędkości. Średnia prędkość uwzględnia zera. Dane z przerw nie zwiększają liczników. Statystyki pozostają po wygaśnięciu próbek.

TripReport zapisuje osobny wiersz dla każdej sesji, daty ISO 8601 i wielkości metryczne. Brak wyniku to puste pole CSV lub pominięty klucz JSON. JSON zawiera również łączne podsumowanie. Cena jest lokalnym stanem widoku.

## Dziennik zdarzeń

Trip.events to opcjonalny SessionEvents w JSON podsumowania SwiftData. Wcześniejsze podsumowania nie mają tego pola. Rejestr zlicza tylko nowe odczyty trzech parametrów z Preferences.watchedMetrics. Próg pochodzi z bieżących ustawień. Dalsze przekroczenia aktualizują skrajną wartość i czas ostatniego odczytu poza zakresem. Po upływie 15 s bez odczytu, utracie pola lub zmianie progu następny pomiar rozpoczyna odrębną obserwację. Utrata łączności, koniec sesji i odzyskanie otwartego zapisu nie oznaczają powrotu do zakresu. Każda sesja mieści do 256 przekroczeń i do 256 znaczników przerw. Po osiągnięciu limitu usuwane są najstarsze zakończone wpisy danego rodzaju. Licznik pominiętych wpisów jest widoczny w dzienniku.

EventJournal łączy wpisy z dotychczasowymi regeneracjami i kodami sesji, oddzielając DEMO od auta. Obowiązuje data pierwszej obserwacji w lokalnym kalendarzu. Wpisy podsumowania pozostają po wygaśnięciu próbek i są dostępne w pełnym JSON. Format CSV pozostaje bez zmian. Powiadomienia użytkownika zachowują ograniczenie częstotliwości w Delivery. Test ręczny korzysta z osobnego identyfikatora i nie uruchamia mowy ani zapisu sesji.

## Rozbudowa

Nowe adaptery dodawaj jako GATT z osobnymi UUID usługi, zapisu i odbioru. Nowy silnik wymaga odrębnego zestawu udokumentowanych odczytów, identyfikacji ECU i testów odpowiedzi. Nie rozszerzaj otwarcie zakresu usług. Nie przyjmuj ciągów poleceń z konfiguracji. Przed zmianą typów Codable zapewnij migrację i test odczytu starszych archiwów.
