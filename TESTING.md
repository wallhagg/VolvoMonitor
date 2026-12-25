# Testy i kryteria odbioru

## Automatyczne

W katalogu głównym uruchom `swift test`. Na Linuksie sprawdzono 86 metod XCTest w Swift 6.2. Testy obejmują niezależną listę dozwolonych poleceń, składanie promptu, ISO-TP, długości, odpowiedzi negatywne, przeliczenia, DTC, bitmapy i kolejkę, inicjalizację symulowanego ELM, limit tempa, odłączenie, świeżość, demo, DPF, przerwy, archiwum oraz stan widżetów i aktywności. Test archiwum sprawdza serializację. Siedem dodatkowych testów StoreTests na macOS używa SwiftData w pamięci. Sprawdzają retencję raportów i próbek, odzyskiwanie, izolację magazynów oraz eksport z osobnego kontekstu. Na Linuksie są wyłączone. Test stanu nie uruchamia WidgetKit. GitHub Actions wymaga wypchnięcia gałęzi i działającego runnera macos-26-intel. Sprawdź wynik kroku xcodebuild przed podpisywaniem.

W wersji 1.1 sprawdź obsługę pojedynczych pól 0170, 0178 i 018B, brak danych, zero, format i dostępność CALID, odczyt sesji bez raportu oraz JSON raportu. Na emulatorze porównaj zarejestrowane bajty z raportem i potwierdź brak 0900 przed wybraniem przycisku. Przy zerowej masce 0900 nie powinno być 0904. Porównaj stan archiwalny po odłączeniu z pustym pulpitem.

W wersji 1.2 sprawdź granice kalendarzowe, zmianę typu regeneracji, ujemną i zerową różnicę ciśnień, brak ciągłości, wykluczenie cykli z nieznanym początkiem oraz odseparowanie eksportu DPF od raportu ECU. Test SwiftData sprawdza pobieranie próbek jednej sesji wraz z obiema granicami czasu i przerwą.

W wersji 1.3 sprawdź kolejność zapytań, zatrzymanie odczytów ramki przy braku kodu, częściową ramkę, przerwanie skanu, odmowę porównania brakującej kategorii, rozdzielenie trybów 03, 07 i 0A, eksport i retencję skanów. Demo zapisuje cztery skany. Porównaj skan z 70. sekundy z pierwszym, sprawdź P0401, 2000 rpm i 100 km/h w ramce. Przy porównaniu ze skanem z 90. sekundy oczekuj niedostępnej kategorii 03. Wyszukaj p0401 i udostępnij wybrany skan.

W wersji 1.4 testy sprawdzają ustawienia, kolejność i zakres poleceń, anulowanie, brak bitu RPM, zerowe RPM, odpowiedź z błędnego adresu, brak poszczególnych pól i zakres danych eksportowanych do JSON. W trybie DEMO na symulatorze przed uruchomieniem jazdy następuje anulowanie próby, ponowny test i kontrola wyniku z brakującą temperaturą za filtrem. Aplikacja weryfikuje brak zapisanej jazdy i danych na pulpicie po teście.

W wersji 1.5 testy obejmują migrację ustawień 1.4, osobne układy, przywracanie domyślnych kafelków, tryb dużych wskazań, granice alarmów, źródła próbek, okna czasowe, limit pamięci, luki i konwersję jednostek. W teście symulatora sprawdzany jest wykres temperatury przed DPF, czas RPM i wyczyszczenie serii po zerwaniu połączenia w demo.

W wersji 1.6 sprawdź różne długości sesji, zerowy przepływ, brak prędkości, przerwy, stary zapis bez liczników, datę graniczną, rozdzielenie trybów, cenę z przecinkiem i kropką oraz zawartość obu formatów eksportu. Test SwiftData usuwa przeterminowane próbki i odczytuje zachowane podsumowanie. Symulator sprawdza pomiar paliwa w obu sesjach i postój z dodatnim zużyciem.

Po zakończeniu pełnej symulacji na czystej instalacji wybierz w raporcie cały okres. Oczekuj dwóch sesji z pomiarem paliwa i jednej sesji z przerwą. Zmień filtr, wybierz słupek i przejdź do porównania. Sprawdź prezentację km i mil, litrów i galonów, duży tekst, VoiceOver oraz eksport wybranego zestawu w obu językach.

W wersji 1.7 sprawdź brakujące i przeterminowane pola, równoległe alarmy, odczyt równy progowi, zmianę ustawień, odtworzenie otwartej sesji, zachowanie danych po przekroczeniu limitu wpisów i odczyt historii 1.6. Symulator z domyślnymi ustawieniami powinien zapisać jeden spadek napięcia z pięcioma odczytami i pierwszym odczytem w zakresie oraz wykrytą przerwę.

Na iPhonie zatrzymaj monitorowanie, odmów zgody na powiadomienia, a następnie włącz ją w ustawieniach iOS. Po powrocie sprawdź stan uprawnienia i wybierz test. Sprawdź prezentację z trybem skupienia i bez niego. Uruchom DEMO. Przy wyłączonym powiadomieniu o niskim napięciu wpis nadal powinien pojawić się w dzienniku. Zweryfikuj filtry, zgodność dat z pełnym JSON, przejścia do DTC i DPF, działanie w obu językach oraz zmianę jednostek przy historycznych temperaturach.

W 1.7.1 sprawdź wybór profilu automatycznego i ręcznego, zgodność starszych ustawień, błędne kierunki kanałów, podwójne UUID, nadmiarowe prompty, osobne zakończenia linii, treść sprzed pierwszego zapisu i odpowiedź 0100 z prefiksem SEARCHING... oraz z obcym ECU. Na iPhonie sprawdź połączenie po wybraniu urządzenia i po ponownym uruchomieniu, ze skanerem bez reklamowanej usługi i drugim urządzeniem o tej samej nazwie. Wymagaj zgodności identyfikatora wybranego skanera. Porównaj etap błędu na pulpicie z testem, sprawdź ponawianie, anulowanie, brak poleceń CAN po odrzuconej konfiguracji i usunięcie ostrzeżenia po prawidłowym odczycie. Symulator i testy Swift nie weryfikują fizycznego łącza BLE.

W 1.7.2 sprawdź automatyczny i ręczny wybór IOS-Vlink 18F0 oraz E7810A71, rozwinięte UUID, odwrotny kierunek kanału, brak właściwości, duplikaty, niewłaściwy ręczny profil i usuwanie nieznanych UUID z raportu. Dodatkowy test na macOS przeprowadza konwersję przez CBUUID. Na stanowisku sprawdź, czy przy wyniku bleServices / invalidProfile nie wysłano żadnego polecenia. Po rozpoznaniu profilu sprawdź subskrypcję, pełną inicjalizację ELM327 oraz pierwszą odpowiedź na 0100. Symulator nie testuje fizycznego adaptera.

## GitHub Actions

W zadaniu iPhone · Release sprawdź komunikaty o ukończeniu kompilacji, platformie iOS, architekturze ARM64, sumie SHA-256 IPA i wyniku XCTest. Skrypt pakujący analizuje nagłówki Mach-O aplikacji i widżetu już wewnątrz IPA, poprawność ZIP, uprawnienia plików i identyfikatory pakietów. Plik wymaga podpisania.

Drugie zadanie uruchamia aplikację na czystym symulatorze iPhone’a z iOS 26. Argument -MonitorDemoSmoke jest kompilowany wyłącznie w symulatorze i uruchamia standardowe demo, gdy historia jest pusta. Skrypt odczytuje bazę SwiftData w trybie tylko do odczytu. Wymaga dwóch zamkniętych sesji, cyklu zakończonego i przerwanego, czterech skanów, kodu P0401 z ramką, częściowego wyniku, próbek nowych parametrów, braku raportów ECU oraz znacznika przerwy. W razie migracji schematu SwiftData zaktualizuj nazwy tabel i kolumn w skrypcie. Test nie symuluje pojazdu ani radia Bluetooth.

## Xcode i symulator — testy ręczne

- Na postoju przełączaj cztery pulpity. Ustaw inną kolejność na każdym, ukryj wszystkie kafelki jednego i przywróć układ. Sprawdź pierwsze trzy pozycje w trybie dużych wskazań. Otwórz wykres, wybierz obydwa okresy i przesuń kursor. Porównaj °F i °C. Próbne obniżenie progu temperatury w demo powinno wyświetlić ostrzeżenie także przy ukrytym kafelku. Przywróć właściwy próg przed połączeniem z autem.
- Uruchom demo w obu językach, ciemnym i jasnym wyglądzie oraz zwiększonym rozmiarze tekstu. Ukryj RPM, przestaw kafelki, zmień jednostki i uruchom ponownie. Zweryfikuj zachowanie wyborów.
- Przed startem włącz próbne alerty. Porównaj znaczniki czasu z przebiegiem demo w README. Oczekuj jednej zakończonej i jednej prawdopodobnie przerwanej regeneracji. Sprawdź P0401, trzysekundową utratę i brak liczb na pulpicie podczas przerwy.
- Po demo w DPF wybierz bieżący tydzień. Oczekuj jednego zakończenia i jednego prawdopodobnego przerwania. Otwórz cykl, porównaj obie temperatury, sprawdź odczyt kursora, jednostki i eksport CSV/JSON wyłącznie dla przerwania. Wybierz starszy okres i sprawdź pustą listę. Po otwarciu historii 1.1 oczekuj informacji o niepotwierdzonym początku.
- Porównaj dwie sesje, przesuń kursor na wykresie. Udostępnij CSV i JSON, porównaj stan cykli. Zamknij aplikację podczas aktywnego cyklu, otwórz ponownie. Sprawdź nieznany wynik oraz oddzielne magazyny po przełączeniu na BLE. Zweryfikuj wygaśnięcie szczegółów po wybranym okresie.
- Sprawdź [scenariusze CarPlay](CARPLAY.md) w symulatorze i na telefonie. Nie zakładaj natychmiastowych aktualizacji. Sprawdź zachowanie po wyłączeniu powiadomień i Live Activities.

## Auto — do wykonania na postoju i z pasażerem

1. Potwierdź kod silnika i ECM, CAN 11/500 oraz sprawność adaptera. Zacznij w bezpiecznym miejscu na zewnątrz, na postoju z zabezpieczonym autem. Nie uruchamiaj silnika w zamkniętym garażu. Nie wywołuj usterek, nie prowokuj regeneracji ani jej przerwania.
2. Najpierw przetestuj adapter na stanowisku z emulatorem ECU. W logu transportu sprawdź dokładną listę z OBD_PROTOCOL, jeden aktywny odczyt, odstęp 250 ms i zatrzymanie po trzech zerach. Sprawdź błędne nagłówki, timeout i brakujące ramki. Nie podłączaj do samochodu w przypadku niezgodności.
3. Na stanowisku zweryfikuj też test z pulpitu, anulowanie, wyjście z widoku i tło. Sprawdź odmowę dostępu do Bluetooth, wyłączone radio, błędny profil, zły adres i port, brak odpowiedzi i wygaśnięcie czasu. Po teście nie powinno być automatycznej kolejnej próby ani wpisu w historii. W aucie po weryfikacji stanowiskowej uruchom silnik, wybierz adapter i odczyt. Porównaj RPM i temperaturę z niezależnym odczytem serwisowym z oddzielnej sesji w porównywalnych warunkach. Zanotuj listę zgłoszonych PID, szczególnie 7A, 7C i 8B. Przy braku flagi oczekuj stanu nieznanego. Porównaj kody z raportem serwisowym bez kasowania błędów. Przy niespójnościach lub ostrzeżeniach auta zatrzymaj aplikację.
4. Sprawdź oddzielnie BLE i Wi-Fi, a na postoju także utratę zasięgu, powrót do aplikacji po blokadzie, odmowę uprawnień, przerwę w historii i brak starych wskazań. Po normalnym wyłączeniu silnika sprawdź trzy odczyty zerowe. Jeśli ECU przestanie odpowiadać przed odczytem zer, zakończ ręcznie, aby przerwać próby połączenia.
5. Na czas bezpiecznej podróży konfigurację pozostaw pasażerowi. Obserwuj naturalne zdarzenia, stabilność nawigacji, zachowanie audio, zużycie baterii, czytelność małego widżetu i godzinę pomiaru. Nie podejmuj decyzji o jeździe na podstawie aplikacji. Porównaj czasy i pomiary z danymi referencyjnymi po zatrzymaniu.
6. Zapisz wersje iOS i aplikacji, identyfikację ECM bez VIN, adapter, firmware, objawy i wynik każdego kroku. Przed udostępnieniem usuń dane identyfikujące pojazd i właściciela.
