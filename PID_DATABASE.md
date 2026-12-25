# Baza parametrów

**Poziom weryfikacji** — porównanie publicznych implementacji i syntetyczne ramki. Brak potwierdzenia sprzętowego. Żaden niestandardowy DID Volvo nie jest w aplikacji włączony. Sam rok produkcji, moc i pojemność nie potwierdzają sufiksu D5204T. Potwierdź kod z tabliczki silnika, rok modelowy oraz numery sprzętu i oprogramowania ECM w dokumentacji serwisowej pojazdu lub w raporcie VIDA. Nie publikuj VIN.

## Standard OBD-II

Zapytanie 01 PID, odpowiedź 41 PID A B … w kolejności sieciowej. U(X,Y) = 256X + Y, S oznacza to samo słowo jako Int16 ze znakiem. Maska dostępności numeruje PID od najbardziej znaczącego bitu. Długości poniżej dotyczą danych po identyfikatorze. Wartości bez obsługi w masce są pomijane.

| PID hex | Bajty | Wielkość i przeliczenie |
|---|---:|---|
| 04, 2C, 49 | 1 | obciążenie, zadany EGR, pedał D, 100A/255 % |
| 05, 0F, 46, 5C | 1 | płyn, dolot, otoczenie, olej, A−40 °C |
| 0B, 33 | 1 | MAP i atmosfera, A kPa |
| 0C | 2 | U(A,B)/4 rpm |
| 0D | 1 | A km/h |
| 10 | 2 | U(A,B)/100 g/s |
| 1F | 2 | U(A,B) s od rozruchu |
| 23 | 2 | ciśnienie na listwie U(A,B)/10 bar |
| 42 | 2 | napięcie modułu U(A,B)/1000 V |
| 5E | 2 | U(A,B)/20 l/h |
| 69 | 7 | A bit 1, rzeczywisty EGR A, 100C/255 % |
| 6D | 11 | A bit 0, zadane ciśnienie paliwa U(B,C)/10 bar |
| 70 | 10 | A bity 0 i 1, ciśnienie bezwzględne A zadane U(B,C)/3200 bar oraz zmierzone U(D,E)/3200 bar. Odchyłka = pomiar − zadane w tej samej odpowiedzi |
| 78 | 9 | A bity 0–3, EGT bank 1, czujniki 1–4, kolejne pary B:C do H:I, U/10−40 °C. Położenie względem filtra nieustalone |
| 7A | 7 | A bit 0, różnica ciśnień DPF bank 1, S(B,C)/10 mbar |
| 7C | 9 | A bity 0 i 1, wlot i wylot DPF bank 1, U(B,C)/10−40 oraz U(D,E)/10−40 °C |
| 8B | 7 | A bit 0 udostępnia B bit 0 regeneracji. Przy trwającej regeneracji i ustawionym A bit 1, B bit 1 oznacza typ aktywny (1) lub pasywny (0). A bit 4 udostępnia 100C/255 % progu wyzwolenia. A bit 5 udostępnia średni odstęp U(D,E) min. A bit 6 udostępnia średni odstęp U(F,G) km |
| A6 | 4 | 32-bitowa liczba bez znaku /10 km |

Bit 0 jest najmniej znaczący. Wskaźnik wyzwolenia nie jest miarą masy ani zapełnienia sadzą. W danych rzeczywistych sadza, popiół i korekty wtrysków pozostają niedostępne. Obliczenia aplikacji obejmują doładowanie względne (MAP−atmosfera)/100 bar, chwilowe 100 × l/h / km/h powyżej 1 km/h, spalanie sesji i przybliżony dystans od końca na podstawie bieżącego i końcowego wskazania drogomierza. Czas od cyklu to czas kalendarzowy od zaobserwowanego końca.

Stan aktywny wymaga flagi ECU. Początek oznacza pierwszy zaobserwowany stan aktywny. Zanik flagi oznacza zaobserwowany koniec, bez gwarancji skutecznego oczyszczenia. Wyłączenie silnika przy aktywnej fladze daje wynik prawdopodobnego przerwania. Utrata danych lub zatrzymanie przez użytkownika daje wynik nieznany. Nie estymujemy regeneracji na podstawie samej temperatury. Statystyki obejmują wyłącznie obserwowane zdarzenia. Od wersji 1.2 zaobserwowany początek wymaga poprzedniej nieaktywnej flagi w tej samej sesji w ciągu 15 sekund, bez utraty statusu. To okno świeżości aplikacji. Starsze zapisy bez tej informacji oraz obserwacje częściowe są pomijane w średnich. Średni odstęp lokalny uwzględnia różnicę początkowych wskazań drogomierza wyłącznie między kolejnymi obserwacjami w okresie, gdy obie mają uchwycony początek, zakończenie oraz poprawną kolejność przebiegów. Brak monitorowania auta między sesjami może zawyżać ten odstęp. Typ mieszany oznacza, że w trakcie tej samej obserwacji ECU raportował oba typy. Maksimum temperatury przy DPF wykorzystuje wyłącznie 017C, a szczyt różnicy ciśnień pochodzi z 017A.

## Opcjonalny identyfikator kalibracji

Po wybraniu odczytu aplikacja sprawdza bitmapę 09 00. Odczyt 09 04 wymaga maski 0x10 w pierwszym bajcie danych bitmapy. Po 49 04 wymagany jest dodatni licznik i dokładnie tyle rekordów po 16 bajtów ASCII z dopuszczalnym dopełnieniem spacjami lub zerami. Błędne rekordy unieważniają całość. CALID pozwala porównać wersję kalibracji z dokumentacją. Identyfikacja wariantu sprzętowego i odczyty producenta pozostają niepotwierdzone. Źródła porównawcze to [python-OBD](https://github.com/brendan-w/python-OBD/blob/a378bdd81d58c67d08050e4244173a9a7dbda73d/obd/commands.py) i [OBD2-Scantool](https://github.com/AustinMurphy/OBD2-Scantool/blob/2a1412330b58a6eea010d724b690034dea7175c1/obd2.py).

## Volvo — wyłącznie notatki z przeglądu

W [OBDb Volvo-V40](https://github.com/OBDb/Volvo-V40/blob/main/signalsets/v3/default.json) są wpisy oznaczone dbg dla 7E0 → 7E8, usługa 22, oczekiwana odpowiedź 62 + DID + dane. Brakuje dowodu zgodności z tym ECM. Poniżej wyłącznie hipotezy z tego profilu, **wszystkie zablokowane**, bez procedury prób w aucie.

| DID | Pole | Interpretacja w źródle |
|---|---|---|
| D941 | ciśnienie doładowania | U/10 kPa |
| D9E4 | zadane ciśnienie doładowania | U/10 kPa |
| D96D | zadana pozycja EGR II | U/100 % |
| D9DC | temperatura oleju | U/10−273,14 °C |

Nie znaleziono w tym profilu potwierdzonego zestawu DPF dla wskazanego pięciocylindrowego silnika. Strona wsparcia Volvo była niedostępna (HTTP 403). Przed zmianą wymagane są wiarygodna dokumentacja dla danego ECM, porównanie z zapisem odczytów referencyjnych, zakresy, jednostki, identyfikacja brakujących danych i testy regresji.

## Źródła porównawcze

- [python-OBD, tabela poleceń](https://github.com/brendan-w/python-OBD/blob/master/obd/commands.py) — standardowe tryby i PID.
- [OBDb SAEJ1979](https://github.com/OBDb/SAEJ1979/blob/main/signalsets/v3/default.json) — maski, położenie pól i skale, w tym 7A, 7C, 8B. Dane OBDb i powyższe zestawienie na ich podstawie podlegają [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Zestawienie jest skrócone, przetłumaczone i przeliczone na jednostki projektu. OBDb prosi o kontakt przed dystrybucją produktu. Nie dołączono baz JSON.
- Do walidacji warsztatowej użyj aktualnych SAE J1979 / ISO 15031-5 oraz dokumentacji konkretnego adaptera. Publiczne implementacje nie zastępują tej weryfikacji.

## Weryfikacja D5204T4 / Bosch EDC17CP48

Stan dla V40 II D4 177 KM (około 130 kW) — **nie potwierdzono przypisania ECM dla konkretnego auta ani rozszerzonych DID**. Nazwa wariantu pochodzi od użytkownika. Nie wykonano odczytu VIN ani identyfikacji sprzętu przez magistralę.

| Sprawdzone dane | Wynik i ograniczenie |
|---|---|
| [autodiag2, V40](https://github.com/autodiag2/database/blob/11e73fd6d105a071fa472f426d23225344921a19/data-src/vehicle/Volvo/V40/versions/generic/D5204T6_EDC17CP48.yml) | Identyfikator Bosch EDC17CP48 występuje z D5204T6 o mocy 110 kW. Różny kod, moc i niepewne oznaczenia lat. Brak podstaw do przeniesienia konfiguracji. |
| [OBDb V40, zestawy odpowiedzi](https://github.com/OBDb/Volvo-V40/tree/5199eb9266a3c800dda30edc4ecdea807f197eb3/tests/test_cases) | Dane dla lat 2015, 2016, 2018 i 2019. W plikach command_support.yaml tych roczników występują 010C i 010D. Nie znaleziono 017A, 017C ani 018B. Brak przypadku z roku 2012 identyfikującego wskazany zestaw i odczyty DPF. Nie przesądza to o dostępności w konkretnym aucie. |
| [volvo-p3-dashboard](https://github.com/Sebastian-Gebus/volvo-p3-dashboard/blob/a1e510ee484c3d95ccb277ad45866cb0c5ede9bb/README.md) | Autor wskazuje rodzinę P3 i silnik 163 KM. Nie przeniesiono progów temperatur ani parametrów sadzy. |
| [Volvo DPF Indicator](https://github.com/Mario19831983/Volvo-DPF-indik-tor) | Opis dotyczy obserwacji XC60 z 2010. Brak dowodu dla V40 D4. |
| [OBDb, standardowe sygnały](https://github.com/OBDb/SAEJ1979/blob/8fc4199d59d90983013153938572ee7020353179/signalsets/v3/default.json) | Udokumentowany format pól standardowych. Dostępność w danym aucie wymaga zarówno bitu PID, jak i bitu pola, jeśli występuje. |

Publiczne wyszukiwanie GitHub dokładnego ciągu D5204T4 nie dostarczyło dowodów. Brak trafień nie wyklucza faktycznej zgodności. Do zmiany statusu potrzebne są kod z oznaczenia silnika, numery Bosch i Volvo ECM, wersja oprogramowania i porównanie dokumentacji dla tego wariantu z zapisem diagnostyki referencyjnej bez danych właściciela. Sam napis EDC17CP48 nie definiuje identyfikatorów ani skal. Kod nie wysyła eksperymentalnych zapytań.
