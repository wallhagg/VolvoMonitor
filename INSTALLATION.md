# Instalacja prywatna

## Pobieranie IPA z GitHub Actions

1. Zaloguj się do GitHub i otwórz [Actions](https://github.com/wallhagg/VolvoMonitor/actions). Wybierz przebieg Volvo Monitor IPA dla właściwego commitu. Push do main lub gałęzi build/ipa uruchamia kompilację. Po umieszczeniu workflow na main dostępny jest też przycisk Run workflow.
2. Sprawdź wynik kompilacji i testów. W sekcji Artifacts pobierz bezpośrednio VolvoMonitor-1.7.3-unsigned.ipa. Nie rozpakowuj tego pliku. Artefakt wygasa po 14 dniach. Porównaj SHA-256 pliku IPA z podsumowaniem przebiegu.
3. To aplikacja na fizyczny iPhone z iOS 26, przygotowana do lokalnego podpisania. W narzędziu podpisującym obsługującym rozszerzenia przypisz właściwe identyfikatory, App Group i profile zarówno aplikacji, jak i MonitorWidgets.appex. Zachowaj zgodność wartości SharedGroup w obu Info.plist z grupą w uprawnieniach. Podpisz najpierw rozszerzenie, następnie aplikację. Jeżeli własne ID lub obsługa grupy wymaga zmian, najprościej zbudować podpisaną wersję z kodu w Xcode według instrukcji poniżej. Samo pobranie nie pozwala na instalację.
4. Nie przesyłaj certyfikatu, klucza ani hasła do repozytorium lub serwisów internetowych. Workflow nie potrzebuje danych podpisu.

## Xcode i symulator

Wymagany jest Mac zgodny z Xcode 26 lub nowszym, SDK iOS 26 oraz symulator iPhone’a lub urządzenie iOS 26+. Otwórz VolvoMonitor.xcodeproj. Wybierz schemat VolvoMonitor, docelowy symulator i Product → Run. Pakiet Package.swift służy wyłącznie do testów logiki. Nie potrzeba CocoaPods, serwera ani konfiguracji API.

    swift test
    xcodebuild -project VolvoMonitor.xcodeproj -scheme VolvoMonitor -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

Druga komenda sprawdza kompilację bez podpisu. Nie instaluje aplikacji. Test BLE wymaga iPhone’a.

## Podpis na iPhone’a

1. W Xcode → Settings → Accounts dodaj konto zespołu. W Dostępie do pęku kluczy sprawdź certyfikat razem z kluczem prywatnym. Sam plik CER bez pasującego klucza nie wystarczy. Jeśli przenosisz własny podpis, zaimportuj chroniony P12 lokalnie do pęku kluczy. Nigdy nie zapisuj go w projekcie.
2. W ustawieniach projektu, w Build Settings → User-Defined zmień MONITOR_ID dla obu konfiguracji z domyślnego pl.private.VolvoMonitor na własne unikalne ID. Aplikacja używa tej wartości, rozszerzenie dodaje .widgets, a grupa używa prefiksu group. Sprawdź rozwinięte identyfikatory w obu celach.
3. W Certificates, Identifiers & Profiles zarejestruj dwa jawne App ID oraz tę samą App Group dla obu. Dla Development lub Ad Hoc zarejestruj UDID telefonu. W Signing & Capabilities obu celów wybierz ten sam Team i sprawdź App Groups. Monitor.entitlements jest wspólny. Jeżeli konto nie obsługuje grup, do testu samej aplikacji usuń ustawienie Code Signing Entitlements w obu celach lokalnie. Wtedy widżety nie otrzymają wspólnego stanu.
4. Przy automatycznym podpisywaniu pozwól Xcode dobrać profile. Przy ręcznym odznacz Automatically manage signing w obu celach, zainstaluj osobne profile dla aplikacji i rozszerzenia z tym samym zespołem, grupą i właściwym certyfikatem. Ustaw Apple Development dla instalacji deweloperskiej lub Apple Distribution dla odpowiedniej dystrybucji. Sprawdź ważność i listę urządzeń obu profili.
5. Podłącz iPhone’a, zaufaj Macowi, włącz Tryb deweloperski w Prywatności i ochronie, jeśli iOS wymaga. Wybierz telefon i uruchom Product → Run. Do instalacji prywatnej z Xcode nie jest konieczny osobny plik IPA.
6. Aby wyeksportować IPA, wybierz rzeczywiste urządzenie lub Any iOS Device i Product → Archive. W Organizer → Distribute App wybierz dostępny dla zespołu wariant Debugging/Development albo Release Testing/Ad Hoc. Sprawdź podpis obu celów i eksportuj lokalnie. Zainstaluj podpisany plik na uprawnionym urządzeniu przez Apple Configurator lub Devices and Simulators. Dostępność eksportu zależy od konta i profili. Nie dołączaj archiwum, profili ani sekretów do Git.

## Adapter

Na postoju zweryfikuj protokół auta i specyfikację skanera. Zatrzymaj demo, wybierz źródło w Ustawieniach. Zawsze wybieraj własny adapter. Nie podłączaj jednocześnie kilku aplikacji diagnostycznych.

- BLE — nadaj uprawnienie i wybierz GATT → Automatycznie. Ręcznie można wybrać FFF0 (zapis FFF2, odczyt FFF1), FFE0 (FFE1 w obie strony), Nordic UART (6E400001, końcówki 2/3), IOS-Vlink 18F0 lub IOS-Vlink E7810A71. Dla IOS-Vlink zacznij od ustawienia Automatycznie. Wybierz Szukaj i rzeczywisty adapter. Nazwa sama nie potwierdza zgodności. Wybór UUID jest zapamiętywany.
- Wi-Fi — połącz iPhone’a z siecią adaptera, zezwól na sieć lokalną, wprowadź prywatny IPv4 i port TCP z instrukcji. Domyślne 192.168.0.10 i 35000 to ustawienia przykładowe. Bonjour wykrywa tylko urządzenia rozgłaszające _obd2._tcp. Ręczny adres jest zapisywany. Usługę Bonjour wybiera się ponownie po restarcie. Bezprzewodowy CarPlay może zająć Wi-Fi, wówczas preferuj BLE lub przewodowy CarPlay.

Uruchom silnik i na Pulpicie wybierz Uruchom. Jeśli aplikacja ponawia połączenie, wciśnij Zatrzymaj i sprawdź UUID, protokół, kompatybilność filtra ELM i dostępność RPM. Po jeździe odłącz adapter, jeśli może rozładować akumulator. Instrukcja [widżetów](CARPLAY.md).
