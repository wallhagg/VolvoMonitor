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
| 70 | 10 | A bit 0, zadane ciśnienie bezwzględne U(B,C)/3200 bar |
| 7A | 7 | A bit 0, różnica ciśnień DPF bank 1, S(B,C)/10 mbar |
| 7C | 9 | A bity 0 i 1, wlot i wylot DPF bank 1, U(B,C)/10−40 oraz U(D,E)/10−40 °C |
| 8B | 7 | A bit 0 udostępnia B bit 0 regeneracji. A bit 4 udostępnia 100C/255 % progu wyzwolenia. A bit 6 udostępnia średni odstęp U(F,G) km |
| A6 | 4 | 32-bitowa liczba bez znaku /10 km |

Bit 0 jest najmniej znaczący. Wskaźnik wyzwolenia nie jest miarą masy ani zapełnienia sadzą. W danych rzeczywistych sadza, popiół i korekty wtrysków pozostają niedostępne. Obliczenia aplikacji obejmują doładowanie względne (MAP−atmosfera)/100 bar, chwilowe 100 × l/h / km/h powyżej 1 km/h, spalanie sesji i przybliżony dystans od końca na podstawie przebiegu początkowego i zintegrowanej prędkości. Czas od cyklu to czas kalendarzowy od zaobserwowanego końca.

Stan aktywny wymaga flagi ECU. Początek oznacza pierwszy zaobserwowany stan aktywny. Zanik flagi oznacza zaobserwowany koniec, bez gwarancji skutecznego oczyszczenia. Wyłączenie silnika przy aktywnej fladze daje wynik prawdopodobnego przerwania. Utrata danych lub zatrzymanie przez użytkownika daje wynik nieznany. Nie estymujemy regeneracji na podstawie samej temperatury. Statystyki obejmują wyłącznie obserwowane zdarzenia. Średni odstęp lokalny liczony jest między przebiegami początkowymi zakończonych cykli.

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
