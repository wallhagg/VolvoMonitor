# Testy i kryteria odbioru

## Automatyczne

W katalogu głównym uruchom `swift test`. Na Linuksie sprawdzono 19 metod XCTest w Swift 6.2. Testy obejmują niezależną listę dozwolonych poleceń, składanie promptu, ISO-TP, długości, odpowiedzi negatywne, przeliczenia, DTC, bitmapy i kolejkę, inicjalizację symulowanego ELM, limit tempa, odłączenie, świeżość, demo, DPF, przerwy, archiwum oraz stan widżetów i aktywności. Test archiwum sprawdza serializację. Dodatkowy test StoreTests na macOS używa SwiftData w pamięci, sprawdza retencję, odzyskiwanie i izolację magazynów. Test SwiftData przeszedł na macOS, na Linuksie jest wyłączony. Test stanu nie uruchamia WidgetKit. GitHub Actions wymaga wypchnięcia gałęzi i działającego runnera macos-26-intel. Sprawdź wynik kroku xcodebuild przed podpisywaniem.

## Xcode i symulator — do wykonania

- Uruchom demo w obu językach, ciemnym i jasnym wyglądzie oraz zwiększonym rozmiarze tekstu. Ukryj RPM, przestaw kafelki, zmień jednostki i uruchom ponownie. Zweryfikuj zachowanie wyborów.
- Przed startem włącz próbne alerty. Porównaj znaczniki czasu z przebiegiem demo w README. Oczekuj jednej zakończonej i jednej prawdopodobnie przerwanej regeneracji. Sprawdź P0401, trzysekundową utratę i brak liczb na pulpicie podczas przerwy.
- Porównaj dwie sesje, przesuń kursor na wykresie. Udostępnij CSV i JSON, porównaj stan cykli. Zamknij aplikację podczas aktywnego cyklu, otwórz ponownie. Sprawdź nieznany wynik oraz oddzielne magazyny po przełączeniu na BLE. Zweryfikuj wygaśnięcie szczegółów po wybranym okresie.
- Sprawdź [scenariusze CarPlay](CARPLAY.md) w symulatorze i na telefonie. Nie zakładaj natychmiastowych aktualizacji. Sprawdź zachowanie po wyłączeniu powiadomień i Live Activities.

## Auto — do wykonania na postoju i z pasażerem

1. Potwierdź kod silnika i ECM, CAN 11/500 oraz sprawność adaptera. Zacznij w bezpiecznym miejscu na zewnątrz, na postoju z zabezpieczonym autem. Nie uruchamiaj silnika w zamkniętym garażu. Nie wywołuj usterek, nie prowokuj regeneracji ani jej przerwania.
2. Najpierw przetestuj adapter na stanowisku z emulatorem ECU. W logu transportu sprawdź dokładną listę z OBD_PROTOCOL, jeden aktywny odczyt, odstęp 250 ms i zatrzymanie po trzech zerach. Sprawdź błędne nagłówki, timeout i brakujące ramki. Nie podłączaj do samochodu w przypadku niezgodności.
3. Uruchom silnik, wybierz adapter i odczyt. Porównaj RPM i temperaturę z niezależnym odczytem serwisowym z oddzielnej sesji w porównywalnych warunkach. Zanotuj listę zgłoszonych PID, szczególnie 7A, 7C i 8B. Przy braku flagi oczekuj stanu nieznanego. Porównaj kody z raportem serwisowym bez kasowania błędów. Przy niespójnościach lub ostrzeżeniach auta zatrzymaj aplikację.
4. Sprawdź oddzielnie BLE i Wi-Fi, a na postoju także utratę zasięgu, powrót do aplikacji po blokadzie, odmowę uprawnień, przerwę w historii i brak starych wskazań. Po normalnym wyłączeniu silnika sprawdź trzy odczyty zerowe. Jeśli ECU przestanie odpowiadać przed odczytem zer, zakończ ręcznie, aby przerwać próby połączenia.
5. Na czas bezpiecznej podróży konfigurację pozostaw pasażerowi. Obserwuj naturalne zdarzenia, stabilność nawigacji, zachowanie audio, zużycie baterii, czytelność małego widżetu i godzinę pomiaru. Nie podejmuj decyzji o jeździe na podstawie aplikacji. Porównaj czasy i pomiary z danymi referencyjnymi po zatrzymaniu.
6. Zapisz wersje iOS i aplikacji, identyfikację ECM bez VIN, adapter, firmware, objawy i wynik każdego kroku. Przed udostępnieniem usuń dane identyfikujące pojazd i właściciela.
