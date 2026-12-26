# Zmiany

## 1.7.3 (11)

- Podczas monitorowania pełna odpowiedź na właściwy opcjonalny PID z niewłaściwą długością danych wyłącza tylko ten parametr do końca połączenia. Odczyt obrotów nadal jest wymagany.
- Zapis ostatniego błędu monitorowania w raporcie sesji. Dostęp w Diagnostyce po ponownym połączeniu i osobny eksport JSON bez pomiarów.

## 1.7.2 (10)

- Dodano dwa profile BLE spotykane w urządzeniach IOS-Vlink. Dostępne w trybie automatycznym i ręcznym. Zachowano indeksy starszych profili.
- Test połączenia pokazuje dopasowaną usługę. Przy błędzie rozróżnia niezgodny ręczny wybór, brak obsługiwanej usługi, duplikaty, brak odpowiednich kanałów i błąd subskrypcji.
- Raport JSON zawiera wybór GATT, rozpoznane typy usług i liczbę pozostałych usług. Pomija nieznane UUID.

## 1.7.1 (9)

- Ponowne wyszukiwanie wybranego urządzenia BLE również bez usługi w ogłoszeniu. Automatyczny lub ręczny dobór znanego profilu GATT na podstawie usług i właściwości kanałów.
- Krótka stabilizacja po subskrypcji BLE, oczekiwanie na dostępność zapisu bez potwierdzenia, obsługa oddzielnych zakończeń linii po znaku gotowości i dłuższe oczekiwanie na ATZ oraz 0100.
- Informacja o etapie ostatniej nieudanej próby, usłudze i poleceniu w monitorowaniu oraz w teście. Obsługa pojedynczego prefiksu SEARCHING... przy pierwszej mapie ECU.

## 1.7 (8)

- Dziennik zdarzeń dla całej historii i pojedynczej sesji z filtrem okresu i rodzaju zdarzenia. Przekroczenia ustawionych progów, regeneracje DPF, kody DTC i przerwy w danych.
- Historia przekroczeń zachowuje próg użyty w chwili pomiaru, wartość skrajną i informację o powrocie do zakresu wyłącznie po odpowiednim odczycie.
- Stan uprawnień, przejście do ustawień iOS oraz lokalne powiadomienie testowe. Ujednolicone powiadamianie o utracie łączności po wykryciu ciszy i przy błędzie transportu.
- Symulacja krótkiego spadku napięcia i zapis zdarzeń w pełnym eksporcie JSON.

## 1.6 (7)

- Raport zakończonych podróży z filtrami, wykresem okresowym i przejściem do porównania sesji.
- Średnie spalanie ważone dystansem, stopień pokrycia pomiarem, czas i zużycie paliwa na postoju z pracującym silnikiem. Opcjonalny kalkulator kosztu w PLN.
- Eksport wybranych podsumowań CSV i JSON. Zachowana zgodność z historią 1.5.
- Brak odczytów prędkości w porównaniu sesji oznaczony kreską w polu czasu jazdy.

## 1.5 (6)

- Cztery edytowalne pulpity, duże wskazania i osobne przywracanie domyślnych układów. Zachowana konfiguracja kafelków z wersji 1.4.
- Szczegóły kafelka z wykresem z jednej lub pięciu minut, czasem pomiaru, minimum, maksimum, liczbą próbek i wyborem punktu.
- Wskaźnik trwania obserwowanej regeneracji, dystans sesji i średnie spalanie na pulpicie. Ostrzeżenia o przekroczeniach ustawionych progów widoczne na każdym pulpicie.
- Jednostki progów temperatury zgodne z preferencjami. Automatyczne czyszczenie bufora wykresów po rozłączeniu.

## 1.4 (5)

- Jednorazowy test BLE lub Wi-Fi z pulpitu i ustawień, etapy ELM327 i ECU, przerwanie przy 0 rpm oraz wynik dla każdego sprawdzanego pola DPF.
- Walidacja ręcznego adresu IPv4 i portu TCP oraz wyboru BLE przed połączeniem. Możliwość przerwania wyszukiwania i komunikaty o problemach Bluetooth.
- Ograniczony raport JSON bez wartości pomiarów i identyfikatorów. Osobny przykład w DEMO i test anulowania na symulatorze.

## 1.3 (4)

- Historia i wyszukiwanie skanów DTC, porównanie dwóch odczytów według kategorii oraz eksport pojedynczego skanu do JSON.
- Osobne wyniki dla 03, 07, 0A oraz Freeze Frame. Odróżnienie błędnej odpowiedzi, braku danych, przerwanego skanu i poprawnego wyniku z zerową liczbą kodów.
- Zachowanie wcześniejszych ramek w okresie retencji. Zapis postępu skanu nie opóźnia kolejnej próbki jazdy.
- Cztery odczyty demo, testy zgodności zapytań i czasu przechowywania. Bez nowych komend OBD.

## 1.2 (3)

- Szczegóły cyklu DPF z wykresem, szczytem różnicy ciśnień i zapisem typów zgłoszonych podczas regeneracji.
- Wybór okresu historycznego i wyniku obserwacji. Osobne pliki CSV i JSON dla wybranych cykli.
- Średnie uwzględniają wyłącznie zakończone obserwacje z uchwyconym początkiem. Starsze zapisy pozostają dostępne.
- Poprawione jednostki wykresów, przerwy w liniach przy utracie danych oraz odczyt próbek poza głównym aktorem. Zakres zapytań do auta bez zmian.

## 1.1 (2)

- Raport sesji w diagnostyce i historii, eksport JSON, maski dostępności i ostatnie odpowiedzi ECU. Starsze sesje otwierają się bez raportu.
- Opcjonalny CALID po osobnej bitmapie dostępności. Brak zapytań o VIN oraz usług producenta.
- Zmierzone i zadane doładowanie z odchyłką, cztery czujniki EGT, typ trwającej regeneracji i średni czas między cyklami, zależnie od obsługi przez ECU.
- Testy dekoderów i uprawnień kanału, retencja raportów, weryfikacja wersji obu pakietów IPA i nowych pomiarów w symulatorze.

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
