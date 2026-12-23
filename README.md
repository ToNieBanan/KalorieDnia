# KalorieDnia

Pionowa aplikacja APK tylko dla Mateusza: dziennik posiłków i kalorii.
Czarno-żółty wygląd, 3 ekrany jak na grafice.

- **Dzień**: data, Śniadanie / Obiad / Drugie danie / Przekąski / Kolacja z kcal,
  łącznie dziś, żółty plus w prawym dolnym rogu, dolne zakładki Dzień / Jedzenie / Statystyki.
  Kliknięcie posiłku pokazuje wpisy, dzisiejsze można usuwać ✕.
- **Dodaj posiłek**: wybierasz z utworzonego jedzenia, ilość porcji −/+,
  kategoria, żółty przycisk Zapisz. Przy daniu ze składnikami możesz
  odznaczyć składnik, np. bez mizerii — kalorie przeliczą się same.
- **Jedzenie**: osobna zakładka tworzenia jedzenia — nazwa, kategoria,
  kalorie na porcję i zdjęcie wybrane z galerii telefonu. Składniki są opcjonalne (w niektórych daniach
  nie trzeba): np. ziemniaki + mięso + mizeria, każdy z własnymi kaloriami,
  porcja to suma składników. Danie bez składników działa jak wcześniej. Zdjęcie wybierasz
  z galerii telefonu (przycisk 🖼️ przy tworzeniu jedzenia, systemowy picker);
  zmniejszona kopia zapisuje się tylko w aplikacji i pokazuje jako miniatura
  przy jedzeniu i wpisach dnia. Bez uprawnienia do aparatu.
- **Statystyki**: dni tygodnia Pon–Pt z datami, suma kalorii, lista posiłków,
  poprzednie dni tylko do oglądania, bez edycji.
- Dane zapisują się tylko na telefonie.

Pobierz `KalorieDnia.apk` z Releases. Instalacja wymaga zgody na aplikacje
z nieznanych źródeł (i ewentualnie Family Link).

- Galeria: siatka zdjęć z aparatu/galerii (DCIM/Camera), nie foldery plików.
- Po wejściu aplikacja sprawdza `version.json` w repo i pokazuje powiadomienie o aktualizacji z przyciskiem pobrania nowego APK z GitHub Releases.
