# CarPlay na iOS 26

Aplikacja podstawowa nie wymaga specjalnego uprawnienia CarPlay. Rozszerzenie MonitorWidgets oferuje trzy widżety systemSmall i Live Activity dla DPF. Mały wariant ActivityFamily.small pokazuje czas i temperaturę. Szerszy wariant oraz Dynamic Island pokazują dodatkowe informacje. CarPlay decyduje o dostępności i miejscu prezentacji. Widżety i Live Activity nie są nakładką na mapę. Równoczesna widoczność obok Apple Maps lub Google Maps zależy od systemu, widoku i pojazdu.

## Konfiguracja

1. Skonfiguruj App Group dla obu celów. Uruchom aplikację, uruchom demo i sprawdź, czy baner DEMO jest widoczny.
2. Przytrzymaj ekran początkowy iPhone’a, wybierz edycję i dodanie widżetu Volvo Monitor. Sprawdź DPF, °C / V oraz ★. Trzy pola ★ ustawia się w Ustawieniach aplikacji, w sekcji CarPlay.
3. Po pierwszym sparowaniu, na postoju otwórz Ustawienia → Ogólne → CarPlay → samochód. Jeśli dostępne, wybierz widżety, dodaj Volvo Monitor do stosu i sprawdź kolejność. Na ekranie pojazdu przejdź do widoku widżetów. Starsze jednostki i konfiguracje mogą nie udostępniać wszystkich widoków.
4. Zezwól na Live Activities w ustawieniach iOS, sprawdź ustawienia CarPlay i włącz Live Activity w aplikacji. Rozpocznij demo na pierwszym planie. Przy pierwszej regeneracji sprawdź mały układ, następnie zablokuj iPhone’a i uruchom nawigację. Start lokalnej aktywności z tła może zostać odrzucony. Bez usług sieciowych nie ma zdalnego startu ani aktualizacji push.

Stan w App Group aktualizowany jest lokalnie co około 10 s i przy zmianach stanu. Żądania odświeżenia WidgetKit są ograniczone do zmian stanu, ustawień i około 5 min w stałym stanie. Wpis wygaszenia i staleDate są ustawione na 30 s. iOS może opóźniać wpisy, aktualizacje i ich zakończenie, przez co widżet często może pokazać brak aktualnych danych. Sprawdź godzinę na widżecie. Licznik aktywności nie dowodzi trwania połączenia. Nie używaj widżetu do alarmów krytycznych.

## Opcjonalna scena aplikacji

App/CarPlayScene.swift zawiera wyłączony widok CPListTemplate tylko do odczytu. Nie zakładamy, że aplikacja diagnostyczna kwalifikuje się do jakiejkolwiek kategorii Apple. Prywatny certyfikat nie przyznaje uprawnienia. Dopiero po pisemnej akceptacji kategorii i szablonu przez Apple skonfiguruj właściwy entitlement w celu aplikacji i profilu, dodaj APPROVED_CARPLAY do Active Compilation Conditions, w UIApplicationSceneManifest → UISceneConfigurations dodaj CPTemplateApplicationSceneSessionRoleApplication z klasą sceny CPTemplateApplicationScene oraz delegatem $(PRODUCT_MODULE_NAME).CarPlayScene. Dostosuj konfigurację scen i sprawdź wymagania przyznanej kategorii w aktualnym SDK. Nie włączaj sceny na bazie niewłaściwego profilu.

## Weryfikacja dokumentacji

W tym środowisku serwis developer.apple.com zwracał 403. Sprawdzono sygnatury WidgetLocation.carPlay, supplementalActivityFamilies, ActivityViewContext.isStale i Activity.request/update/end w publicznej [kopii interfejsów SDK 26.0](https://github.com/xybp888/iOS-SDKs/tree/master/iPhoneOS26.0.sdk/System/Library/Frameworks). To nie potwierdza bieżących zasad akceptacji ani działania sprzętu. Przed instalacją i publikacją sprawdź dokumentację Apple w Xcode lub online.

- [CarPlay i kategorie aplikacji](https://developer.apple.com/carplay/)
- [WidgetKit](https://developer.apple.com/documentation/widgetkit) i [odświeżanie](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)
- [ActivityKit](https://developer.apple.com/documentation/activitykit) i [Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [Core Bluetooth w tle](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html)
