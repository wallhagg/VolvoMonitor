# Audyt READ ONLY — Volvo Monitor

## Zakres i wynik

Przegląd kodu aplikacji, testy symulowanego adaptera i kontrola formatu odpowiedzi. Wynik dotyczy bajtów przekazywanych przez aplikację do adaptera. Nie potwierdza zachowania firmware, faktycznego ruchu na CAN, ECU, homologacji ani bezpieczeństwa fizycznego pojazdu. Przed podłączeniem obowiązuje procedura stanowiskowa z TESTING.md.

1. W App/Transport.swift są dwa miejsca wysyłki, socket.send i radio.writeValue. Oba pobierają identyczne bajty Transmission z Core/Channel.swift. Inicjalizator jest dostępny wyłącznie w tym pliku. Ani UI, ani import danych, ani widżet nie udostępnia konsoli. Demo nie otwiera łącza.
2. Request ma prywatny konstruktor. Przed dodaniem pojedynczego CR sprawdzane są ASCII oraz pełna zgodność z enumeracją. Test testExactReadOnlyPolicy porównuje enumerację z osobną listą, sprawdza każdą jedno- i dwubajtową wartość zapisaną wielkimi literami hex oraz przykłady dłuższych komend i znaków sterujących. To nie jest dowód dla dowolnej przyszłej zmiany kodu.
3. Inicjalizacja akceptuje identyfikację ELM327 i jednoznaczne OK. ATZ restartuje adapter. Pozostałe polecenia AT ustawiają sposób pracy adaptera. Nie zawierają usług resetu ECU, programowania, odblokowania, testów wykonawczych, czyszczenia DTC ani wymuszenia regeneracji.
4. Przed odczytami wymagane są bitmapa 0100 i obsługa RPM. Kolejne strony wyłącznie po bicie kontynuacji. Na czas sesji udostępniane jest przecięcie dozwolonych czujników z bitmapami oraz stałe odczyty błędów i ramki 00. Tryby 02, 03, 07 i 0A nie są kodowane przez bitmapę 01. NO DATA usuwa dany czujnik do końca sesji. Brak kodu Freeze Frame pomija dalsze odczyty ramki.
5. Ograniczenie do jednej odpowiedzi naraz, odstęp minimum 250 ms między startami wysyłki w kanale, opóźnienie ponowienia po błędzie. Timeout lub zerwanie unieważnia uprawnienia kanału. Zabronione jest powtórne inicjalizowanie tego samego kanału. Trzy odczyty zerowych RPM zatrzymują pracę. Pełny brak odpowiedzi nie jest dowodem wyłączenia silnika.
6. Sprawdzone adres 7E8, PCI, długość, kolejność ramek, tryb odpowiedzi, PID, numer Freeze Frame i bity maski. Niepełne dane nie zastępują odczytu. Przerwa połączenia nie oznacza zakończenia regeneracji. Moduł nie prognozuje następnego cyklu.

7. W wersji 1.1 dodano odczyt temperatur 0178 po sprawdzeniu maski oraz wydzieloną metodę odczytu kalibracji. Kanał odrzuca 0900 i 0904 przez zwykłe send. Wyłącznie przycisk użytkownika zleca sekwencję po inicjalizacji. Jedna próba na połączenie, bez automatycznych ponowień. Brak bitu obsługi, błąd lub brak odpowiedzi bitmapy kończy próbę przed 0904. Testy obejmują odmowę przed inicjalizacją, drugą próbę, brak bitu oraz kolejność i format pozytywnej odpowiedzi. Dane raportu nie służą do tworzenia zapytań.

8. Wersja 1.3 rozdziela wyniki według kategorii. DTCScan.next wybiera zapytania ze stałych list Request.faults i Request.frozen. Po braku, błędzie lub zerowym kodzie ramki 00 omija dalsze odczyty ramki. Skan historyczny nie trafia do kolejki wysyłki. Porównanie pomija kategorię przy braku dwóch poprawnych odpowiedzi. Wynik kodów jest niezależny od dostępności ramki 00. Demo przetwarza syntetyczne odpowiedzi w pamięci, bez sprzętu.

9. Test 1.4 korzysta z istniejącego Channel i tej samej zamkniętej listy. Po inicjalizacji sprawdza wyłącznie 010C, 018B, 017A i 017C zgodnie z mapą ECU. Pomija DPF przy 0 rpm. Nie pobiera DTC, Freeze Frame, kalibracji ani VIN. Nie ponawia próby po błędzie. Tryb demonstracyjny używa wyłącznie odpowiedzi w pamięci. Sprawdzenie zakresu adresu dotyczy ręcznie wpisanego IPv4. Wybór usługi Bonjour wymaga rozpoznania własnego urządzenia przez użytkownika.

10. Wersja 1.5 przetwarza już odebrane próbki. Wybór pulpitu, duże wskaźniki i wykresy nie wysyłają poleceń do adaptera. Zakresy graficzne prędkości i obrotów służą wyłącznie prezentacji. Alarmy na pulpicie wykorzystują progi użytkownika. Nie dodano progów serwisowych dla silnika ani DPF.

11. Wersja 1.6 korzysta z istniejących danych sesji i nie zmienia listy poleceń, transportu ani częstotliwości odczytów. Wartości brakujące pozostają nieznane. Raport podróży zawiera daty i podsumowania, w tym informację o obecności DTC. Pomija treść kodów, identyfikatory kalibracji, surowe ramki, próbki i cenę. Udostępnienie wymaga działania użytkownika.

12. Dziennik 1.7 korzysta z odebranych wartości, dotychczasowych cykli DPF i kodów DTC. Widok dziennika i test powiadomień nie wysyłają poleceń do auta. Przekroczenie dotyczy progu użytkownika. Sam brak dalszych pomiarów nie potwierdza ustąpienia przekroczenia. Pełny JSON zawiera czasy zdarzeń i wartości progów. Dane symulowane są oddzielone od danych pojazdu.

13. Poprawka 1.7.1 nie rozszerza listy poleceń, dozwolonych usług GATT ani adresów ECU. Wybór urządzenia wymaga działania użytkownika. Po połączeniu automatyczny dobór kanałów ogranicza się do trzech dotychczasowych profili. Nie wykonuje prób zapisu na nieznanych charakterystykach. Raport nieudanej próby obejmuje nazwę kroku, stały identyfikator znanej usługi i polecenie z listy aplikacji. Nie zapisuje nazwy urządzenia ani surowej odpowiedzi.

14. Wersja 1.7.2 rozszerza listę profili transportu BLE o dwa zestawy stałych UUID opisane w OBD_PROTOCOL.md. Wykrywanie typów usług dotyczy tylko wybranego urządzenia. Dopasowanie po samej nazwie, dowolnym kanale zapisu lub fragmencie identyfikatora jest niedozwolone. Nie ma prób wysyłania danych do nieznanych usług. Zachowano listę zapytań, weryfikację ELM327, bitmapy i filtr adresu ECU. Eksport testu zawiera wyłącznie znane typy usług oraz licznik innych usług, bez identyfikatora urządzenia.

15. W 1.7.3 przy odczycie czujników na żywo sprawdzenie nagłówka 7E8, PCI, sekwencji, trybu i PID poprzedza dekodowanie danych. Jeśli dopiero dekoder odrzuci długość danych opcjonalnego PID, kanał odbiera uprawnienie do tego odczytu i kolejka pomija go do końca połączenia. Wartości są usuwane. Błąd ramkowania, obcy nadawca, obcy PID lub błąd RPM unieważniają kanał. Lista poleceń, tempo zapytań i test połączenia pozostają bez zmian. Zapisany błąd służy wyłącznie do wyświetlenia i eksportu.

## Znalezione ryzyka i zmiany

- Wcześniej wyłącznie kolejka uwzględniała bitmapy. Dodatkową blokadę wprowadzono w samym kanale. Transport przyjmuje wyłącznie pakiet utworzony przez kanał.
- Wcześniej odpowiedź z błędem poprzedzającym OK mogła przejść konfigurację. Teraz mieszana odpowiedź jest odrzucana. Anulowanie sprawdzane jest przed przekazaniem bajtów.
- Usunięto przechowywanie starej wartości przy zaniku bitu dostępności i ograniczono niepotrzebne zapytania Freeze Frame. Po zamknięciu transportu opóźniony callback nie powinien odnawiać skanowania.
- Wykrywanie ELM327 nie uwierzytelnia urządzenia. Obcy lub niezgodny adapter może zwracać arbitralne dane. Wybieraj wyłącznie własny sprzęt. W przypadku utraty zasilania ECM, bez trzech zer, zatrzymaj ponawianie ręcznie.
- Przepływem ISO-TP steruje adapter. Nie zakładamy, że limit aplikacji jest limitem wszystkich fizycznych ramek magistrali. Na stanowisku porównaj rzeczywiste ramki i czas z OBD_PROTOCOL.md.

## Profil silnika

D5204T4 i Bosch EDC17CP48 są oznaczeniami wskazanymi przez właściciela. Nie istnieje w kodzie ścieżka włączająca DID po podaniu tych nazw. Stan dowodów i brakujące dane identyfikacyjne opisano w PID_DATABASE.md.
