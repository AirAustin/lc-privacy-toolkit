# Polska karta SIM i sieć w PT

**Utwórz nowy spójny profil** losuje urządzenie i jeden z 20 wariantów SIM. **Losuj ponownie** generuje kolejny podgląd. **Zastosuj** zapisuje dokładnie ten wariant, który widać w podglądzie. Wybór ręczny w sekcji **Operator SIM i sieć** jest opcjonalny.

Region profilu to `PL`, kod kraju karty to `pl`, a MCC to `260`. Kody MNC zachowują początkowe zera. W JSON pole `simProfileID` rozróżnia warianty, które dzielą kod lub markę. Pola `carrierName`, `mobileCountryCode` i `mobileNetworkCode` opisują kartę. Pola `networkOperatorName`, `networkOperatorMCC` i `networkOperatorMNC` opisują założoną sieć radiową w Polsce.

## Katalog

Podstawowe kody pochodzą z [rejestru UKE](https://numeracja.uke.gov.pl/pl/mnc_tables) i [wykazu ITU E.212 dla Polski](https://www.itu.int/dms_pub/itu-t/opb/sp/T-SP-OB.1280-2023-OAS-PDF-E.pdf#page=60). Gwiazdka oznacza, że kod SIM w danym wariancie przyjęto na podstawie sieci partnerskiej lub operatora marki. Rzeczywista karta może mieć inną nazwę prezentowaną przez iOS albo inny kod zależnie od serii i umowy.

| Marka karty | Kod SIM | Sieć w profilu | Podstawa wyboru |
|---|---|---|---|
| Plus | 260-01 | Plus | Polkomtel |
| T-Mobile | 260-02 | T-Mobile | T-Mobile Polska |
| Orange | 260-03 | Orange | Orange Polska |
| Play | 260-06 | Play | P4 |
| a2mobile | 260-15 | Plus | [Konfiguracja](https://www.a2mobile.pl/konfiguracja) i [zasięg](https://www.a2mobile.pl/faq) |
| Lyca Mobile | 260-09 | Plus | ITU i [sieć partnerska](https://www.lycamobile.pl/pl/general-faq/manual-network-latching/) |
| Fonia | 260-01 lub 260-03 | Plus lub Orange | [Instrukcja dla obu kart](https://fonia.app/centrum-pomocy/konfiguracja-telefonu/) |
| lajt mobile | 260-01 lub 260-03 | Plus lub Orange | [Konfiguracja](https://lajtmobile.pl/konfiguracja/) i [warianty kart](https://lajtmobile.pl/zasieg/) |
| Klucz Mobile | 260-01 | Plus | [Konfiguracja](https://klucz.net/faq-2/) |
| OTVARTA | 260-01 | Plus | [Instrukcja APN](https://otvarta.pl/uploads/user/Instr_APN_android_17.pdf#page=7) |
| Plush | 260-01* | Plus | [Plus](https://www.plus.pl/news/art-8576-nowy-abonament-w-ofercie-internetowej-plusha) |
| Heyah | 260-02* | T-Mobile | [Heyah](https://www.heyah.pl/) |
| Red Bull MOBILE | 260-02* | T-Mobile | [Wariant T-Mobile](https://www.redbullmobile.pl/o-nas/) |
| NJU | 260-03* | Orange | [NJU](https://www.njumobile.pl/obsluga/pomoc-techniczna%2Csiec-nju) |
| Orange Flex | 260-03* | Orange | [Orange Flex](https://flex.orange.pl/flex-dla-ciebie) |
| Fakt Mobile | 260-06* | Play | [Fakt Mobile](https://faktmobile.pl/kontakt) |
| Mobile Vikings | 260-06* | Play | [Sieć partnerska](https://mobilevikings.pl/pl/pomoc/uzytkowanie/nadajniki/) |
| Virgin Mobile | 260-06 | Play | [Konfiguracja](https://virginmobile.pl/pomoc-techniczna) |

## Zakres symulacji

PT modeluje jedną linię. [CTCarrier](https://developer.apple.com/documentation/coretelephony/cttelephonynetworkinfo/servicesubscribercellularproviders) opisuje dostawcę macierzystego. W PrivacyDiag pole **SIM do transmisji danych** łączy dane dostawcy i technologię radiową po identyfikatorze tej samej usługi. PT pokazuje także nazwę i kod sieci infrastrukturalnej w podglądzie. To dane symulowane w procesie aplikacji. Fizyczna SIM, eSIM, abonament i połączenie z nadajnikiem pozostają bez zmian.

Na systemie od iOS 16.4 dla aplikacji zbudowanych z SDK 16.4 lub nowszym PT może zwrócić stałe `--` dla nazwy i kraju oraz `65535` dla MCC i MNC. Znaczenie ma SDK aplikacji, a nie tylko wersja iOS w profilu. Gdy nie udaje się ustalić wersji SDK, PT na nowszym systemie również zakłada wartości stałe. Szczegóły opisuje [implementacja CoreTelephony](../Tweak/Sources/PTHooks_IdentifiersAndTel.m).

Generator wybiera LTE lub 5G NSA, jeśli pozwalają na to zarówno model, jak i wariant karty. Seria iPhone 11 oraz SE 2. generacji w katalogu korzystają wyłącznie z LTE. Wybór LTE w katalogu nie wyklucza dostępności 5G w innych taryfach. Profil zakłada obsługę VoIP. Nazwy w katalogu są nazwami handlowymi. Katalog obejmuje wybrane karty dostępne w Polsce.

Przy odczycie starszej konfiguracji PT rozpoznaje markę i MNC. Dla nieznanej marki ze znanym kodem wybiera podstawowy wariant tego kodu. Zagraniczna lub nierozpoznana karta otrzymuje ustawienia Play LTE. Ta migracja zachowuje pozostałe identyfikatory.
