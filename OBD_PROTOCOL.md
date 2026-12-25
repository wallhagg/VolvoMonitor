# ELM327 i bezpieczeństwo

Wymagany jest zgodny adapter ELM327 z CAN ISO 15765-4, identyfikatorami 11-bitowymi i transmisją 500 kbit/s. Ten wariant wymaga potwierdzenia dla auta. BLE to GATT, nie klasyczny port szeregowy Bluetooth. TCP działa wyłącznie przez Wi-Fi. ELM nie uwierzytelnia urządzenia ani nie szyfruje komunikacji. Używaj zaufanego skanera i prywatnej sieci.

## Granica READ ONLY

Request ma prywatny konstruktor i zamknięte listy. Zapis do CBPeripheral lub NWConnection korzysta wyłącznie z Request.wire(), które wymaga pełnej zgodności i dopisuje jeden CR. Brak wejścia tekstowego na komendy. Żadne zapytanie serwisowe UDS, kasowanie, adaptacja, zapis, reset ECU ani test elementów wykonawczych nie są dostępne.

| Etap | Polecenia | Znaczenie |
|---|---|---|
| Przygotowanie | ATZ, ATE0, ATL0, ATS1, ATH1 | Restart samego adaptera, wyłączenie echa i LF, odstępy i nagłówki |
| CAN | ATSP6, ATCAF1, ATCRA7E8 | Protokół 6, formatowanie CAN, filtr odpowiedzi silnika |
| Dostępność | 0100, 0120, 0140, 0160, 0180, 01A0 | Kolejna strona tylko przy ustawionym bicie kontynuacji |
| Pomiary | 01 z PID w bazie | Tylko przy potwierdzonym bicie wsparcia |
| Kalibracja | 0900, warunkowo 0904 | Tylko na żądanie, raz na połączenie. 0904 wymaga potwierdzenia w 0900. Brak 0902 (VIN) |
| DTC | 03, 07, 0A | Zapisane, oczekujące, trwałe |
| Freeze Frame | 020200, 020C00, 020D00, 020500, 020400 | Ramka 00, kod, obroty, prędkość, płyn, obciążenie |

ATZ wymaga identyfikacji ELM327, reszta konfiguracji odpowiedzi OK. Sterownik silnika odpowiada na 7E8. Używany jest domyślny funkcjonalny nagłówek OBD adaptera w protokole 6 (typowo 7DF). Nie wysyłamy własnych ramek surowych. Przepływem ISO-TP steruje adapter. Oczekiwany format to nagłówek, PCI i bajty bez oddzielnego pola DLC. Przykład `7E8 04 41 0C 1A F8` daje 1726 rpm. Wiele ramek wymaga zgodności długości oraz sekwencji od 21 z zawijaniem. Niekompletne ramki, mieszane ECU, obce PID, negatywne odpowiedzi lub wiele promptów są odrzucane. DTC na CAN wymagają licznika kodów. Odczyt błędów dotyczy ECU silnika, nie wszystkich modułów Volvo.

## BLE

Przy braku zapisanego urządzenia w pamięci CoreBluetooth skan szuka wyłącznie wybranego identyfikatora, bez wymogu reklamowania usługi. Automatyczny wybór sprawdza po kolei obecne usługi FFF0, FFE0, Nordic UART, 18F0 i E7810A71. Wymaga jednoznacznego dopasowania obu charakterystyk do profilu oraz odpowiednich właściwości zapisu i powiadomień. Do żadnego innego kanału nie wysyła danych. Dla wcześniejszych ustawień z domyślną wartością 0 pierwszeństwo ma FFF0 w trybie automatycznym. Pozostałe dotychczasowe wybory pozostają ręczne.

Dane BLE sprzed pierwszego zapisu są odrzucane, z limitem 4096 bajtów. Właściwa inicjalizacja nadal wymaga pełnej odpowiedzi na ATZ. Po znaku gotowości można odebrać spóźnione białe znaki ASCII. Dodatkowy znak gotowości lub treść poza odpowiedzią kończą komunikację. Przed parsowaniem 0100 aplikacja usuwa najwyżej jeden początkowy komunikat SEARCHING... i sprawdza dotychczasowe warunki dla wszystkich ramek.

### Profile spotykane pod nazwą IOS-Vlink

| Usługa | Zapis do adaptera | Odbiór odpowiedzi |
|---|---|---|
| 18F0 | 2AF1 | 2AF0 |
| E7810A71-73AE-499D-8C15-FAA9AEF0C3F2 | BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F | ta sama charakterystyka |

Dla 18F0 sprawdzono [zapis pomiarów stanowiskowych Vgate iCar Pro BLE](https://github.com/SumedhSankhe/interceptor650-mfd/blob/30848a10855a6dd4e7b8dc8038350addf992f86f/docs/verification/obd/vgate-bench.md#ble-identification) i [tabelę kanałów OBD](https://github.com/Gnzlt/ESP32-S3-Touch-OBD2/blob/5496bea7337f73a3d9cad6525b446fa84f1dda00/main/ble/obd_link.c#L21-L26). Dla drugiego wariantu porównano [CanZE4iOS](https://github.com/fesch/CanZE4iOS/blob/ef5caeb861ca647a6ea4dcf93871e82a7ea32dce/CanZE/CanZE/SettingsViewController.swift#L388-L392) i [EdiabasLib](https://github.com/uholeschak/ediabaslib/blob/875a7b89eff4b6d3eef2e3259e268728cbfc3458/EdiabasLib/EdiabasLib/BtLeGattSppAndroid.cs#L46-L47). Są to źródła dotyczące transportu BLE. Wariant konkretnego urządzenia potwierdza dopiero próba na sprzęcie.

Aplikacja pobiera listę usług tylko z wybranego urządzenia. Rozpoznaje pełne UUID i krótką postać UUID w standardowej bazie Bluetooth. E7810A71 w interfejsie jest skrótem prezentacyjnym. Porównanie UUID producenta zawsze dotyczy pełnej wartości. Aplikacja sprawdza charakterystyki tylko w jednoznacznie dopasowanej usłudze znanego profilu. Pierwsze polecenie ATZ następuje dopiero po włączeniu subskrypcji.

## Test jednorazowy

Test używa takiej samej konfiguracji, kolejnych map dostępności, filtra odpowiedzi i czasów jak kanał monitorowania. Wysyła 010C raz. Tylko przy dodatnich obrotach odpytuje jednokrotnie dostępne 018B, 017A oraz 017C w tej kolejności. Rozróżnia brak PID w mapie, brak pola w odpowiedzi, NO DATA i błąd formatu. Nieprawidłowa ramka kończy próbę. Przy rezygnacji użytkownika, opuszczeniu widoku lub przejściu aplikacji do tła połączenie testowe jest zamykane.

## Harmonogram

Jedno oczekujące zapytanie, odstęp co najmniej 250 ms, priorytet RPM około 2 s. Pozostałe wartości mają preferowane minima od 1 do 10 s. Wszystkie pola jednego PID są wspólne. Diagnostyka po rozpoczęciu sesji, potem co około 180 s lub na żądanie, po jednym odczycie na sekundę. Brak zadanego tempa gwarantowanego. PID bez danych jest pomijany do ponownego połączenia. Brak RPM uniemożliwia bezpieczne monitorowanie.

Limit otwarcia łącza wynosi 12 s. Po subskrypcji BLE aplikacja czeka na 300 ms ciszy, maksymalnie 2 s. Przy zapisie bez potwierdzenia czeka do 2 s na gotowość kanału. Limit odpowiedzi wynosi 10 s dla ATZ i 0100 oraz 5 s dla pozostałych poleceń. Po przekroczeniu limitu połączenie zostaje zamknięte. Ponawianie z opóźnieniem 2–60 s trwa do zatrzymania. Po utracie łącza odczyty znikają. Próbki starsze niż 15 s wygasają. Przerwa procesu jest oznaczana po wznowieniu. Używane jest wyłącznie bluetooth-central, iOS może wstrzymać kod i TCP. Aplikacja nie przywraca automatycznie połączenia po wymuszonym zamknięciu.
