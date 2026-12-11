# ⌚ Matice hodinek Garmin — widget a ciferník GlucoBite

> **Stav k 18. 11. 2026** · widget **1.31.0** · ciferník **0.3.0** · Connect IQ SDK **9.2.0** (2026-06-09)
> Strojově čitelná verze (stejná data, pro web): [`matice-hodinek-garmin.json`](matice-hodinek-garmin.json).
> Postup sestavení: [`navody/hodinky-sestaveni/NAVOD.md`](navody/hodinky-sestaveni/NAVOD.md).

> ⚠️ **Testováno v simulátoru Connect IQ SDK 9.2.0 (všechny modely v matici); na fyzických hodinkách jen ty se značkou 🖐️.**
> Simulátor ověří překlad, paměťové limity a vykreslení na displeji daného modelu — ⛔ neověří baterii, Bluetooth,
> chování firmwaru ani běh pozadí na zápěstí. Data v simulátoru byla **vymyšlená** (zkušební server v počítači,
> glykémie 6,8 mmol/L, IOB 1,5 j) — ⛔ žádná skutečná data.
> 🖐️ **Fyzicky ověřeno:** **vívoactive 6** — widget **1.31.0** + ciferník **0.3.0** na hodinkách autora od 18. 11. 2026
> (předtím 1.30.1 + 0.2.1 od 26. 10. 2026) a **Venu Sq 2** (widget 1.30.0 + ciferník 0.2.0, denní provoz; 1.31.0 / 0.3.0
> na Venu Sq 2 jen simulátor).
> Widget ani ciferník **nejsou alarm** — alarmy hypoglykémie jsou v telefonu. Nejsem lékař ani právník.

## 🧭 Jak si vybrat své hodinky

1. Najdi svůj model v tabulce níž (jsou seřazené podle řad: Venu, vívoactive, Forerunner, fēnix …).
2. Zkopíruj **ID pro build** (např. `fr265`).
3. Sestav jen pro svůj model:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\sestav-hodinky.ps1 -Model fr265
   ```
   (widget i ciferník; postup krok za krokem: [`navody/hodinky-sestaveni/NAVOD.md`](navody/hodinky-sestaveni/NAVOD.md))
4. Hotové `.prg` (složku vypíše skript) zkopíruj kabelem do `GARMIN\APPS\` na hodinkách.

💡 Jeden řádek může pokrývat víc obchodních názvů (Garmin je v SDK slučuje, např. `fenix847mm` = fēnix 8 47/51 mm,
tactix 8, quatix 8). ⛔ ID nehádej — když tvůj model v tabulce není, viz „Chybí v SDK“ a „Nepodporováno“ níž.

## 🏷️ Legenda

| Značka | Význam |
|---|---|
| ✅ | přeloženo a v simulátoru vykresleno bez chyby (hlavní strana s daty, glance s daty, ciferník s daty) |
| ⚠️ | funguje s výhradou — viz poznámka |
| ⛔ | nepodporováno — v `manifest.xml` není, viz poznámka |
| 🖐️ | ověřeno i na fyzických hodinkách (ve které verzi — viz poznámka) |

**Sloupce:** *Widget* = plná obrazovka (strana 1/19 s glykémií, IOB a grafem) · *Glance* = karta v seznamu
přehledů · *Ciferník* = GlucoBite Face (čte data z widgetu, bez widgetu na hodinkách ukáže „chybí widget“).

## 📊 Souhrn

| | Počet |
|---|---|
| Modelů v SDK 9.2.0 od generace Venu Sq 2 (Connect IQ ≥ 5.0, glance + ciferník) | **72** |
| ✅ / ⚠️ podporováno (v `manifest.xml` widgetu i ciferníku) | **69** |
| ↳ widget (hlavní strana) | ✅ 68 · ⚠️ 1 (Instinct Crossover AMOLED) |
| ↳ glance | ✅ 68 · ⚠️ 1 (Instinct Crossover AMOLED — ručičky přes text; G-2 / G-6 ořez a chybějící IOB opraveno 27. 10.) |
| ↳ ciferník | ✅ 68 · ⚠️ 1 (Instinct Crossover AMOLED) |
| ⛔ nepodporováno | **3** (Instinct 3 Solar, Instinct E 40 mm, Instinct E 45 mm) |
| 🖐️ fyzicky ověřeno | **2** (vívoactive 6 ve 1.31.0 / 0.3.0, dříve 1.30.1 / 0.2.1; Venu Sq 2 ve 1.30.0 / 0.2.0) |

## 🔬 Co se měřilo

| Co | Výsledek | Limit |
|---|---|---|
| Překlad widgetu (`monkeyc`, zkušební klíč, kopie zdrojů) | 69 ✅ · 3 ⛔ (pozadí 34 490 > 32 768 B) | — |
| Překlad ciferníku | 72 ✅ (jediné varování: ikona 40×40 se zvětší na velikost zařízení — neškodí) | — |
| ⭐ Pozadí widgetu z hlavičky `.prg` (brána G6) | **29 840 B na všech modelech** (zkušební adresa serveru; skutečná se liší o pár bajtů podle délky adresy) | G6 30 500 B; zařízení 64 kB (Instinct 3 Solar / E: 32 kB) |
| Paměť hlavní strany (simulátor, stavový řádek) | ~89,5 kB | 763,6 kB (fr255 / fr255s: 507,6 kB) |
| Paměť glance (simulátor) | ~50 kB | 59,9 kB (Instinct 3 Solar / E: 32 kB ⇒ ⛔) |
| Paměť ciferníku (simulátor) | ~20 kB | 123,9 kB |

⚠️ Glance využívá ~84 % svého limitu na **všech** modelech (limit 64 kB je všude stejný) — kdo do glance přidá kód,
musí měřit (simulátor Connect IQ, „View Memory“).

## 📋 Matice po modelech

### Venu Sq

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Venu Sq 2 | `venusq2` | 320×360 hranatý, AMOLED | ✅ | ✅ | ✅ | Hranatý; referenční model majitele (widget i ciferník denně v provozu). 🖐️ **fyzicky ověřeno ve verzi 1.30.0 / 0.2.0**; 1.31.0 / 0.3.0 jen simulátor |
| Venu Sq 2 Music | `venusq2m` | 320×360 hranatý, AMOLED | ✅ | ✅ | ✅ |  |

### Venu

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Venu 2 | `venu2` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 2 Plus | `venu2plus` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 2S | `venu2s` | 360×360 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 3 | `venu3` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 3S | `venu3s` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 4 41mm | `venu441mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Venu 4 45mm / D2 Air X15 | `venu445mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### Venu X

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Venu X1 | `venux1` | 448×486 hranatý, AMOLED | ✅ | ✅ | ✅ | Hranatý se zaoblenými rohy: patička hlavní strany byla useknutá rohem ⇒ opraveno ve widgetu 1.31.0 (#15), v simulátoru po opravě OK. |

### vívoactive

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| vívoactive 5 | `vivoactive5` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| vívoactive 6 | `vivoactive6` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Majitel 26. 10. 2026: widget 1.30.1 + ciferník 0.2.1 OK, glance byl oříznutý ⇒ opraveno v 1.31.0. 🖐️ **fyzicky ověřeno ve verzi 1.31.0 / 0.3.0** (18. 11. 2026: glance celý, strany 1/19, 10/19, 16/19, 17/19) i dříve 1.30.1 / 0.2.1 |

### Forerunner

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Forerunner 165 | `fr165` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): IOB vpravo bez jednotky („IOB 1,5“); širší IOB (≥ 10 j) vlevo dole místo „mmol/L“ — nikdy useknuté obloukem. |
| Forerunner 165 Music | `fr165m` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): IOB vpravo bez jednotky („IOB 1,5“); širší IOB (≥ 10 j) vlevo dole místo „mmol/L“ — nikdy useknuté obloukem. |
| Forerunner 170 | `fr170` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): IOB vpravo bez jednotky („IOB 1,5“); širší IOB (≥ 10 j) vlevo dole místo „mmol/L“ — nikdy useknuté obloukem. |
| Forerunner 170 Music | `fr170m` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): IOB vpravo bez jednotky („IOB 1,5“); širší IOB (≥ 10 j) vlevo dole místo „mmol/L“ — nikdy useknuté obloukem. |
| Forerunner 255 | `fr255` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Paměť aplikace 512 kB (ostatní 768 kB) — widget potřebuje ~90 kB, rezerva dost. |
| Forerunner 255 Music | `fr255m` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ |  |
| Forerunner 255s | `fr255s` | 218×218 kulatý, MIP | ✅ | ✅ | ✅ | Nejmenší displej v matici (218×218). Paměť aplikace 512 kB — widget ~90 kB. Glance (G-6): IOB se vpravo nevejde ⇒ krátké „IOB 1,5“ vlevo dole místo „mmol/L“ (dřív chybělo úplně). |
| Forerunner 255s Music | `fr255sm` | 218×218 kulatý, MIP | ✅ | ✅ | ✅ | Nejmenší displej v matici (218×218). Glance (G-6): IOB se vpravo nevejde ⇒ krátké „IOB 1,5“ vlevo dole místo „mmol/L“ (dřív chybělo úplně). |
| Forerunner 265 | `fr265` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Forerunner 265s | `fr265s` | 360×360 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Forerunner 570 42mm | `fr57042mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Forerunner 570 47mm | `fr57047mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Forerunner 70 | `fr70` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): IOB vpravo bez jednotky („IOB 1,5“); širší IOB (≥ 10 j) vlevo dole místo „mmol/L“ — nikdy useknuté obloukem. |
| Forerunner 955 / Solar | `fr955` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ |  |
| Forerunner 965 | `fr965` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Forerunner 970 | `fr970` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### fēnix

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| fēnix 7 / quatix 7 | `fenix7` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7 Pro | `fenix7pro` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7 Pro - Solar Edition (no Wi-Fi) | `fenix7pronowifi` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7S | `fenix7s` | 240×240 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7S Pro | `fenix7spro` | 240×240 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7X / tactix 7 / quatix 7X Solar / Enduro 2 | `fenix7x` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7X Pro | `fenix7xpro` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 7X Pro - Solar Edition (no Wi-Fi) | `fenix7xpronowifi` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 8 43mm | `fenix843mm` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 8 47mm / 51mm / tactix 8 47mm / 51mm / quatix 8 47mm / 51mm | `fenix847mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 8 Pro 47mm / 51mm / MicroLED / quatix 8 Pro 47mm / 51mm | `fenix8pro47mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 8 Solar 47mm | `fenix8solar47mm` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 8 Solar 51mm / tactix 8 Solar 51mm | `fenix8solar51mm` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ |  |
| fēnix 9 43mm | `fenix943mm` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 9 47mm / 51mm | `fenix947mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 9 Pro 43mm | `fenix9pro43mm` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 9 Pro 47mm | `fenix9pro47mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 9 Pro 51mm | `fenix9pro51mm` | 466×466 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| fēnix 9 Pro Solar 47mm | `fenix9prosolar47mm` | 260×260 kulatý, MIP | ✅ | ✅ | ✅ | Glance (G-2, simulátor s „IOB 1,5 j“ i „IOB 12,5 j“): úzká karta má okraj 16 % (dřív 9 % — „IOB 12,5“ useklo číslici); když se IOB nevejde, bez jednotky nebo vlevo dole místo „mmol/L“. |
| fēnix 9 Pro Solar 51mm | `fenix9prosolar51mm` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ |  |
| fēnix E | `fenixe` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### epix

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| epix (Gen 2) / quatix 7 Sapphire | `epix2` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| epix Pro (Gen 2) 42mm | `epix2pro42mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| epix Pro (Gen 2) 47mm / quatix 7 Pro | `epix2pro47mm` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| epix Pro (Gen 2) 51mm / D2 Mach 1 Pro / tactix 7 – AMOLED Edition | `epix2pro51mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### Enduro

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Enduro 3 | `enduro3` | 280×280 kulatý, MIP | ✅ | ✅ | ✅ |  |

### Instinct

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Instinct 3 AMOLED 45mm | `instinct3amoled45mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-6): pravý konec karty před kruhovým okénkem displeje (40 % šířky) ⇒ IOB i stáří viditelné (dřív pod okénkem). Hlavní strana a ciferník OK. |
| Instinct 3 AMOLED 50mm | `instinct3amoled50mm` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ | Glance (G-6): pravý konec karty před kruhovým okénkem displeje (40 % šířky) ⇒ IOB i stáří viditelné (dřív pod okénkem). Hlavní strana a ciferník OK. |
| Instinct 3 Solar 45mm / 50mm | `instinct3solar45mm` | 176×176 poloosmiúhelník, MIP 1 bit | ⛔ | ⛔ | ⛔ | Pozadí jen 32 kB: překladač odmítl widget (34 490 > 32 768 B), glance má taky jen 32 kB (widget potřebuje ~50 kB). Ciferník by se přeložil, ale bez widgetu nemá data a v simulátoru glykémie koliduje s kruhovým okénkem displeje. ⇒ v manifestu ⛔ není. |
| Instinct Crossover AMOLED | `instinctcrossoveramoled` | 390×390 kulatý, AMOLED | ⚠️ | ⚠️ | ⚠️ | Hybrid s fyzickými ručičkami: v simulátoru ručičky leží přes text (glykémie čitelná, část řádků zakrytá). Jak se ručičky chovají při widgetu na zápěstí, neověřeno. |
| Instinct E 40mm | `instincte40mm` | 166×166 poloosmiúhelník, MIP 1 bit | ⛔ | ⛔ | ⛔ | Totéž co Instinct 3 Solar: pozadí a glance 32 kB, displej 1 bit s kruhovým okénkem. ⇒ v manifestu ⛔ není. |
| Instinct E 45mm | `instincte45mm` | 176×176 poloosmiúhelník, MIP 1 bit | ⛔ | ⛔ | ⛔ | Totéž co Instinct 3 Solar: pozadí a glance 32 kB, displej 1 bit s kruhovým okénkem. ⇒ v manifestu ⛔ není. |

### MARQ

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| MARQ (Gen 2) Athlete / Adventurer / Captain / Golfer / Carbon Edition / Commander - Carbon Edition | `marq2` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| MARQ (Gen 2) Aviator | `marq2aviator` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### D2

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| D2 Air X10 | `d2airx10` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| D2 Mach 1 | `d2mach1` | 416×416 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| D2 Mach 2 | `d2mach2` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| D2 Mach 2 Pro | `d2mach2pro` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### Descent

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Descent G2 | `descentg2` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Descent Mk3 43mm / Mk3i 43mm | `descentmk343mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Descent Mk3i 51mm | `descentmk351mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

### Approach

| Model | ID pro build (`-Model`) | Displej | Widget 1.31.0 | Glance | Ciferník 0.3.0 | Poznámka |
|---|---|---|:-:|:-:|:-:|---|
| Approach S50 | `approachs50` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Approach S70 42mm | `approachs7042mm` | 390×390 kulatý, AMOLED | ✅ | ✅ | ✅ |  |
| Approach S70 47mm | `approachs7047mm` | 454×454 kulatý, AMOLED | ✅ | ✅ | ✅ |  |

## 🔧 Opravy z tohoto průchodu (widget 1.31.0)

| Co | Kde | Oprava |
|---|---|---|
| Glance na **kulatých** displejích: „IOB 1,5 j" vpravo (a „GlucoBite" vlevo nahoře) useknuté obloukem — skoro všechny kulaté modely (vívoactive 6 „j", epix Pro 51 mm půlka textu) | `GlucoBiteGlanceView.mc` | pravý okraj 18 % šířky karty (karta < 200 px: 16 % — G-2, dřív 9 %); když se IOB nevejde, zkusí se ⛔ ne původních 5 % (za obloukem), ale bez jednotky („IOB 1,5“); když ani to, krátké IOB vlevo dole místo „mmol/L“ (G-6) ⇒ IOB nikdy nezmizí potichu ani se neusekne. Instinct 3 AMOLED: pravý konec karty před okénkem. Hranaté displeje beze změny. |
| **Venu X1** (448×486): patička hlavní strany „vyber: obnovit / dalsi >" useknutá zaobleným rohem | `GlucoBiteDrawFg.mc` `footerTop` | na hranatém displeji s výškou ≥ 400 px patička o h/32 výš. Venu Sq 2 (360 px) beze změny. |

⛔ Do pozadí (`(:background)`) se nesahalo — G6 po opravách stále **29 840 B** (ověřeno).

## ⛔ Nepodporováno — a proč

| Skupina | Proč |
|---|---|
| **Instinct 3 Solar 45/50 mm, Instinct E 40/45 mm** (`instinct3solar45mm`, `instincte40mm`, `instincte45mm`) | Pozadí jen **32 kB** — překladač widget odmítne (34 490 > 32 768 B); glance taky jen 32 kB (widget potřebuje ~50 kB). Displej 176×176 / 166×166 černobílý (1 bit) s kruhovým okénkem, do kterého v simulátoru vjíždí glykémie ciferníku. Ciferník bez widgetu nemá data ⇒ ⛔ ani ciferník. Podpora by znamenala zvláštní odlehčený widget — ⛔ v plánu není. |
| Starší hodinky s Connect IQ < 5.0 (Venu / Venu Sq 1. gen., vívoactive 4, fēnix 6, Forerunner 245/745/945/55, Instinct 2 / 2X / Crossover (MIP), MARQ 1. gen., Enduro 1, Descent G1 / Mk2) | `minApiLevel` widgetu i ciferníku je **5.0.0** (Venu Sq 2 = strop 5.0). Do matice nepatří (starší generace než Venu Sq 2). |
| Cyklopočítače Edge, ruční GPS (eTrex, GPSMAP) | Nemají ciferníky / glance; GlucoBite je pro hodinky. |

## 📭 Chybí v SDK (nestaženo — nevyzkoušeno)

Garmin je na stránce *Compatible Devices* (27. 10. 2026) uvádí s Connect IQ ≥ 5.0, ale v nainstalovaném SDK 9.2.0 nejsou,
takže se pro ně nedalo nic přeložit ani spustit:

- **Approach S72** 43 mm a 47 mm
- **Enduro 4**
- **MARQ (Gen 3)**

⇒ Nejdřív je stáhnout v SDK Manageru, pak přidat do `manifest.xml` a projít stejný postup (překlad + simulátor).

## 🔁 Jak se to testovalo (aby to šlo zopakovat)

1. Kopie zdrojů widgetu a ciferníku **mimo repo**, podepsaná **vlastním zkušebním klíčem** (⛔ ne `developer_key` majitele),
   všech 72 modelů v `<iq:products>`.
2. Překlad `monkeybrains.jar … -d <ID>` pro každý model; velikost pozadí přečtená z hlavičky `.prg` (sekce `0xD000D00D`,
   jako kontrola velikosti při sestavení).
3. Simulátor SDK 9.2.0 (`monkeydo <prg> <ID>`): zkušební server v počítači vracel vymyšlenou odpověď `GET /garmin-ciq/current`
   (glykémie, trend, IOB, meze, řada 3 h); simulátor s vypnutým „Use Device HTTPS Requirements“. Pro každý model
   snímek hlavní strany (spuštění v normálním režimu), glance (režim „Launch in Glance Mode“) a ciferníku (vymyšlený řetězec
   „GB DATA“ místo complication). Kontrola: ořez textu, překryv, čitelnost, kulaté × hranaté, MIP × AMOLED, pády.
4. ⛔ Neověřeno simulátorem: běh pozadí každých 5 min (paměť pozadí jen z hlavičky `.prg`), párování na zápěstí,
   spotřeba baterie, AOD / úsporný režim ciferníku, ostatní strany widgetu 2–19.

## 🖐️ Co ověřit na zápěstí po buildu

- **Venu Sq 2**: hlavní strana, glance, ciferník beze změny proti 1.30.1 / 0.2.1 (patička se mění jen na h ≥ 400).
- **vívoactive 6**: glance už nesmí být oříznutý (oprava 1.31.0; 🖐️ ověřeno 18. 11. 2026).
- Kdokoli s jiným modelem: strana 16/19 „Zarizeni“ ukazuje verzi; glance a ciferník ukazují glykémii; fotku můžeš poslat
  na lukas@glucobite.app.
