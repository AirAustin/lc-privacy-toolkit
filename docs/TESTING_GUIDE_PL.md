# Instalacja i testy na iPhonie

[README](../README.md) · [Zakres i ograniczenia](PARAMETER_AND_ISOLATION_MATRIX.md) · [Karty SIM](SIM_PL.md)

Do porównania potrzebujesz tej samej wersji PrivacyDiag w tym samym kontenerze. Do próby izolacji potrzebujesz dwóch kontenerów tej samej aplikacji. Użyj danych testowych i zachowaj kopię ważnych plików. Eksport ustawień PT nie jest kopią danych aplikacji.

## Przygotowanie plików

| Środowisko | Kroki |
| --- | --- |
| GitHub Actions | Wybierz [workflow ARM64](../.github/workflows/build-ios-arm64.yml) na karcie **Actions**, otwórz udany przebieg i pobierz **LiveContainer-PrivacyToolkit-ARM64**. Rozpakuj archiwum. |
| macOS z Xcode | Sprawdź `xcrun --sdk iphoneos --show-sdk-path`, a następnie uruchom `bash scripts/build_all.sh` w katalogu projektu. |
| Theos | Przy skonfigurowanym `THEOS`, SDK iPhoneOS, poleceniach `make` i `zip` uruchom ten sam skrypt w Bash. Skrypt wybiera Xcode, gdy jest dostępny. |

Wyniki lokalnego budowania trafiają do `dist/`. Artefakt z Actions zawiera dodatkowo `SHA256SUMS`. Sprawdź sumy po rozpakowaniu, przed ewentualnym ponownym podpisaniem. Na macOS użyj `shasum -a 256 -c SHA256SUMS`. W PowerShell porównaj wynik `Get-FileHash -Algorithm SHA256 -Path .\PrivacyToolkit.dylib, .\PrivacyDiagnostic.ipa` z plikiem sum.

## Pomiar przed i po

1. Przenieś `PrivacyDiagnostic.ipa` i `PrivacyToolkit.dylib` na telefon. W LiveContainer dodaj IPA przez **Apps → +**. Pozostaw PT wyłączony dla tej aplikacji na czas pierwszego pomiaru.
2. Uruchom PrivacyDiag i poczekaj na zakończenie odczytów, w tym WebKit. Wybierz **Zapisz Bazę**. Plik trafi do `Documents/PrivacyDiagnostic_Baseline.json`.
3. Zamknij aplikację. W LiveContainer zaimportuj bibliotekę do folderu **Tweaks** przypisanego do PrivacyDiag. Włącz ładowanie tweaków, jeśli było wyłączone. Sprawdź, czy w aktywnych folderach jest tylko jedna kopia PT.
4. Uruchom ponownie PrivacyDiag w tym samym kontenerze. Stuknij pływający przycisk **PT**, sprawdź nazwę kontenera i parametry na karcie, po czym zamknij panel.
5. Sprawdź zakładkę **Audyt** (podsumowanie spójności API oraz geometrii `UIScreen` / `UIWindow` / `UIWindowScene` / `safeAreaInsets` / `UIView`), a następnie przejdź do **Przed / Po** i przejrzyj zmienione odczyty. Jeśli brakuje bazy, sprawdź kontener lub użyj **Przed / Po → Wczytaj Bazę PRZED z pliku (.json)**.
6. Dotknij przycisku udostępniania (lub karty głównej w zakładce **Audyt**), aby wyeksportować czytelny raport Markdown 3.0 (`.md`) lub pełny raport JSON 3.0 (`.json`). Do zgłoszenia błędu wystarczy zanonimizowany fragment dotyczący problemu.

## Profil i stabilność

| Próba | Oczekiwany wynik |
| --- | --- |
| Otwórz **Utwórz nowy spójny profil**, losuj ponownie, wybierz **Anuluj**. | Aktywny profil i jego identyfikatory pozostają bez zmian. |
| W podglądzie wybierz **Zastosuj** i uruchom aplikację ponownie. | Model, system, pojemność i karta SIM odpowiadają zaakceptowanemu podglądowi. |
| Wybierz **Presety → Wybierz model, iOS i pamięć** i ustaw iPhone’a 13 mini. | 1080 × 2340 px, 375 × 812 pkt, skala 3 i skala natywna 2,88. Identyfikatory zostają zachowane. |
| Wybierz SE 3. generacji, następnie iPhone’a 11. | W pierwszym przypadku oczekuj Touch ID i 60 Hz. W drugim karta powinna korzystać z LTE. |
| Wybierz a2mobile, a potem oba warianty lajt mobile. | W panelu PT a2mobile ma kod karty 260-15 i sieć Plus 260-01. Warianty lajt mobile rozróżnia sieć. [Ograniczenia CTCarrier](SIM_PL.md#zakres-symulacji). |
| Wyłącz **Nadpisuj też logiczne UIScreen.bounds**, wylosuj profil i uruchom ponownie. | Przełącznik pozostaje wyłączony. W nowym, niezależnym kontenerze jest domyślnie włączony. |
| Wykonaj pięć zimnych startów i dwadzieścia odświeżeń, również kilka szybkich stuknięć. | Aplikacja powinna wracać do odczytu. Zanotuj awarie i limity czasu WebKit osobno. |

## Test dwóch kontenerów

![Przykładowy przebieg testu A → B → A](assets/containers.svg)

1. Utwórz A oraz B bez kopiowania danych. W obu włącz tę samą wersję PT i te same opcje izolacji.
2. W A otwórz zakładkę **Kontenery A/B** i wybierz **1. Kontener A: Zapisz znaczniki i wyeksportuj plik A**. Zacznij od wariantu bez schowka (opcjonalny zapis do schowka zastąpi jego zawartość), a następnie zapisz plik `PrivacyDiag_ContainerA.json` w aplikacji Pliki.
3. Zamknij aplikację. W B najpierw sprawdź identyfikator kontenera w PT, a następnie w **Kontenery A/B** wybierz **2. Kontener B: Wczytaj snapshot Kontenera A** i wskaż zapisany plik `.json`. Aplikacja wyświetli bezpośrednie porównanie A vs B (`ODIZOLOWANO` / `PRZECIEK!`) dla każdego magazynu i identyfikatora.
4. Wróć do A i użyj odświeżenia odczytu (bez generowania nowych znaczników), aby potwierdzić trwałość zapisu w A. Nie używaj czyszczenia danych, zmiany UUID ani rotacji ID podczas tej próby.
5. Dla kontroli możesz teraz wygenerować osobny zestaw w B i sprawdzić, czy A zachowało swoje wartości.

| Obserwacja | Interpretacja |
| --- | --- |
| W B pojawia się dokładnie ten sam znacznik co w A | Dany magazyn jest współdzielony lub dane zostały skopiowane. Sprawdź także ustawienia izolacji. |
| W B brak znacznika, w A po powrocie jest ten sam | Wynik zgodny z izolacją tego magazynu w tej próbie. |
| Brak znacznika również po powrocie do A | Dane mogły być nietrwałe. Sprawdź tryb WebKit, cache i pliki tymczasowe. |
| Błąd, brak uprawnień, timeout lub niepotwierdzony zapis | Wynik nierozstrzygający. |

PrivacyDiag sprawdza m.in. Documents, Caches, tmp, App Group, preferencje, Keychain, cookies i cache HTTP, ustawienia sesji HTTP, magazyny WebKit oraz opcjonalnie schowek. Klucze testowe z prefiksami SDK nie sprawdzają stanu kont na serwerach producentów.

## Logowanie

Jeśli po potwierdzeniu logowania przeglądarka pozostaje otwarta, zamknij ją i **przed ponownym uruchomieniem aplikacji** odczytaj opis pod **PT → Izolacja danych → Prywatne logowanie Safari**.

| Komunikat | Co wiadomo |
| --- | --- |
| Sesja wystartowała z żądaniem trybu prywatnego | iOS przyjął start sesji z preferencją prywatności. Wynik logowania i powrót do aplikacji wymagają osobnego sprawdzenia. |
| Sesja wystartowała bez żądania trybu prywatnego | Sprawdź główny przełącznik PT i opcję prywatnego logowania. |
| iOS odrzucił start sesji | Próba uruchomienia wykrytej sesji się nie powiodła. |
| Brak wykrytego startu | Aplikacja mogła użyć innej przeglądarki. W starszym profilu sprawdź **Ekran i dostępność → Ustawienia dostępności → Guided Access**. |
| Nie udało się podłączyć obsługi sesji | PT nie może potwierdzić sposobu uruchomienia sesji. |

Status dotyczy ostatniego startu w pamięci bieżącego profilu. PT nie rejestruje w tym statusie adresu powrotnego ani kodu logowania. Zwykłe karty Safari i konta na ekranie aplikacji sprawdź niezależnie.

## Co obejmują testy automatyczne

- [Test C](../tests/profile_catalog.c) sprawdza 620 000 losowań profilu, 1882 kombinacje modelu, systemu i pojemności, 100 000 losowań SIM, obliczenia układu ekranu i metryki plików.
- [Test Objective-C](../tests/profile_config.m) sprawdza m.in. domyślne wartości, przełączanie kontenerów, zapis i odczyt JSON, import oraz wywołanie metody nadrzędnej. Workflow wykonuje go na macOS.
- Kompilacja ARM64 i poprawność paczki IPA nie zastępują prób interfejsu, logowania i izolacji na urządzeniu.

Zgłaszając błąd, podaj wersję projektu, system telefonu, model i iOS profilu, kroki oraz oczekiwany i rzeczywisty wynik. Nie dołączaj pełnego JSON, danych konta, cookies, adresów uwierzytelniania ani nieocenzurowanego raportu awarii.
