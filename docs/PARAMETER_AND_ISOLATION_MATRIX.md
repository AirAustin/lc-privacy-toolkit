# Parametry profilu i izolacja danych

[README](../README.md) · [Testy na urządzeniu](TESTING_GUIDE_PL.md) · [Karty SIM](SIM_PL.md)

Privacy Toolkit działa w procesie aplikacji gościa w LiveContainer. Zmienia wyniki wybranych wywołań Objective-C i C. Aplikacja może otrzymać inne wartości ze swoich zapisanych danych, bezpośrednio od systemu, z innego procesu lub z serwera. Wynik jednego odczytu nie potwierdza wszystkich pozostałych.

## Profil urządzenia

Katalog w [PTProfileCatalog.h](../Tweak/Sources/PTProfileCatalog.h) definiuje modele, zgodne wersje systemu, warianty pojemności i karty SIM. [PTConfig.m](../Tweak/Sources/PTConfig.m) wybiera wartości, odczytuje JSON i zapisuje stan kontenera.

| Obszar | Co ustawia PT | Co porównać w PrivacyDiag |
| --- | --- | --- |
| Sprzęt | Identyfikator modelu, płytę, rodzinę, nazwę urządzenia i nazwę GPU | `hw.machine`, `hw.model`, `uname`, `UIDevice` i nazwę Metal. Rodzina „iPhone” nie jest numerem modelu. |
| System | Numer iOS, kompilację i Darwin | Odczyty wersji z UIKit, Foundation i systemu. Wersja profilu nie dodaje urządzeniu nowych API. |
| Pamięć | RAM, liczbę rdzeni, całkowitą pojemność i wolne miejsce | Rozróżnij GB i GiB oraz pojemność nominalną i przestrzeń dostępną dla aplikacji. Różne API uwzględniają różne rezerwy. |
| Sensory | Dostępność czujników, biometrię i opcjonalne blokowanie aktualizacji ruchu | Raportowaną dostępność i rodzaj biometrii. Profil nie zmienia fizycznego sprzętu. |
| Czas i pliki | Czas pracy, opcjonalny zegar uptime i przesunięcie dat wybranych plików | Wzrost czasu pracy, datę wydania iOS i daty plików. Domyślne przesunięcie obejmuje ścieżki poza kontenerem. |
| Zasilanie | Stan termiczny, poziom baterii i ładowanie | Odczyty baterii i stanu termicznego po zmianie profilu. |
| Ekran | Punkty, piksele, skalę logiczną i natywną, częstotliwość odświeżania, jasność | `bounds`, `nativeBounds`, `scale`, `nativeScale` oraz `maximumFramesPerSecond`. |
| Interfejs | Wybrane flagi dostępności, wielkość tekstu, styl jasny lub ciemny i głośność | Odczyty aplikacji i zachowanie interfejsu. Generator pozostawia Guided Access wyłączony. |
| Region | Języki, PL, polskie ustawienia regionalne i klawiaturę, czas 24 h, strefę, kalendarz i jednostki | Wyniki Foundation, ustawień klawiatury oraz Intl w WebKit. |
| Identyfikatory | IDFV, IDFA, status ATT oraz wybrane identyfikatory Firebase | Przy odmowie ATT generator ustawia zerowy IDFA. Ten sam zerowy IDFA w A i B jest spodziewany. |
| Telefonia | Jedną linię, dostawcę karty, sieć partnerską i LTE lub 5G NSA | Pola zależą od SDK aplikacji. [Opis wariantów](SIM_PL.md). |
| Sieć i usługi | Lokalny adres IPv4 oraz opcje dotyczące informacji o interfejsach, Wi-Fi, bibliotekach, stanie przechwytywania ekranu, DeviceCheck i App Attest | Lokalny adres w profilu nie zmienia publicznego IP. Blokada DeviceCheck i App Attest jest domyślnie wyłączona. |

### Rozmiar ekranu

Przy włączonej symulacji rozdzielczości PT stosuje wymiary profilu do odczytów `UIScreen.bounds` głównego ekranu przez aplikację. Przełącznik **Nadpisuj też logiczne UIScreen.bounds** decyduje, czy obejmuje to także wywołania z bibliotek systemowych rozpoznanych przez PT.

| Ustawienie | Odczyt aplikacji | Odczyt systemowy |
| --- | --- | --- |
| Włączone, domyślnie | Rozmiar profilu | Rozmiar profilu |
| Wyłączone | Rozmiar profilu | Rzeczywisty rozmiar |

PT próbuje wycentrować mniejszy widok o wymiarach profilu w aktywnym oknie. Pomija m.in. prezentowane okna modalne. Wymiary sceny, ramki widoków, bezpieczne obszary i szerokość strony WWW mogą się różnić. Generator zachowuje ustawienie przełącznika przy kolejnym losowaniu.

## Magazyny danych

Identyfikator kontenera i przestrzeń danych profilu mają różne znaczenie. Zmiana profilu w A nie tworzy nowego katalogu dokumentów. Kod rozpoznaje katalog gościa na podstawie `HOME` i `CFFIXED_USER_HOME`, z uwzględnieniem katalogu hosta `LC_HOME_PATH`. Gdy PT nie potwierdzi katalogu gościa, blokuje zapis konfiguracji i reset.

| Magazyn | Co robi PT przy włączonej opcji | Ograniczenia |
| --- | --- | --- |
| Documents, Caches, tmp | Korzysta z katalogu gościa. Dla obsługiwanych odczytów katalogu tymczasowego wybiera `Library/Caches/PTTemporary`. | Pliki cache i tymczasowe mogą zniknąć. Aplikacja może użyć innej ścieżki. |
| App Groups | Dla obsługiwanych wywołań tworzy katalog w `Library/GroupContainers` gościa. | Rozszerzenie działające poza procesem może korzystać z innej lokalizacji. |
| UserDefaults | Rozdziela nazwane zestawy preferencji gościa. Wybranym kluczom SDK dodaje identyfikator kontenera i przestrzeni profilu. | Zwykłe preferencje i CFPreferences wymagają odrębnego sprawdzenia. |
| Keychain | Rozdziela obsługiwane zapytania m.in. według atrybutu usługi lub serwera. | Nie tworzy oddzielnego systemowego pęku kluczy. Zapytania bez rozpoznanego atrybutu mogą zachować pierwotny zakres. |
| Cookies HTTP | Używa natywnego magazynu z konfiguracji nietrwałej i zapisuje trwałe ciasteczka w katalogu gościa. | Ciasteczka sesyjne nie są zapisywane na dysku przez PT. |
| Cache HTTP | Udostępnia osobny `NSURLCache` dla obsługiwanych sesji. | Własna konfiguracja klienta HTTP może wskazywać inny magazyn. |
| WebKit | Dla domyślnego magazynu wybiera UUID na obsługiwanym systemie lub magazyn nietrwały. Obejmuje cookies WebKit, LocalStorage, IndexedDB i Cache Storage. | Jawnie wybrany niestandardowy magazyn może pozostać bez zmian. Tryb RAM nie zachowuje danych po zamknięciu procesu. |
| Schowek | Obsługuje tryb kontenera, blokadę i tryb systemowy. | Ręczne kopiowanie i wklejanie konfiguracji w panelu PT korzysta ze schowka systemowego. |
| Safari i OAuth | Prosi o prywatny tryb nowych sesji `ASWebAuthenticationSession`. | Nie obejmuje wszystkich rodzajów przeglądarek. [Diagnostyka logowania](TESTING_GUIDE_PL.md#logowanie). |

Opcja synchronizacji JavaScript w `WKWebView` działa osobno od wyboru magazynu. Obejmuje m.in. języki, rozmiar ekranu, strefę i wybrane dane przeglądarki. Liczbę rdzeni zwracaną przez `navigator.hardwareConcurrency` określa WebKit.

## Skutki operacji

| Operacja | Skutek |
| --- | --- |
| Przełączenie kontenera | PT wczytuje konfigurację tego kontenera. Do zwykłego przełączania nie potrzeba resetu. |
| Wybór sprzętu w presetach | Aktualizuje profil sprzętu i systemu, pozostawia identyfikatory. |
| Zastosowanie nowego profilu | Nadaje nowe identyfikatory i przestrzenie Keychain oraz WebKit. Nie usuwa automatycznie starych plików aplikacji. |
| Import JSON | Obcy identyfikator kontenera powoduje rotację identyfikatorów. Przy braku pola `containerIdentifier` PT zachowuje dotychczasowe przestrzenie Keychain i WebKit. |
| Czyszczenie HTTP i WebKit | Usuwa obsługiwane cookies i cache HTTP kontenera oraz dane wybranego izolowanego magazynu WebKit. Może wylogować użytkownika. |
| Rotacja ID i czyszczenie SDK | Zmienia identyfikatory, czyści schowek kontenera i usuwa wybrane katalogi SDK. |
| Czyszczenie cache aplikacji i tmp | Usuwa zawartość sprawdzonych katalogów w aktywnym kontenerze. Może objąć też pliki aplikacji niezwiązane z PT. |

[Obsługa plików i preferencji](../Tweak/Sources/PTIsolation_Storage.m) · [HTTP i WebKit](../Tweak/Sources/PTIsolation_NetworkAndWeb.m) · [SDK i schowek](../Tweak/Sources/PTIsolation_SDKAndPasteboard.m)
