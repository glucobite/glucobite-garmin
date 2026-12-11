# ⌚ Sestavte si widget a ciferník GlucoBite na Windows

> **GlucoBite je aplikace ve vývoji. Sestavujete si ji a používáte na vlastní odpovědnost.**
> Widget ani ciferník **nejsou alarm** — alarmy hypoglykémie jsou v telefonu (aplikace GlucoBite).
>
> 🧭 Každý krok má **kód** (např. `K4-KLIC`) —
> stejný kód vypisuje skript `scripts\sestav-hodinky.ps1`, takže vy i váš AI pomocník hned víte, kde jste.
>
> 🧪 **Stav ověření (30. 10. 2026):** skript prošel celý (K1 → K8) na Windows 11 Home, PowerShell 5.1, Java Temurin 25,
> Connect IQ SDK 9.2.0, model `fenix9pro43mm`, se **zkušebním** serverem (testovací prostředí projektu „Zkušebna“, vymyšlená data, jednorázový klíč).
> Obrázky hodinek jsou ze simulátoru Connect IQ (fēnix 9 Pro 43 mm). Sestavení skriptem je ověřené ve zkušebním prostředí
> (virtuální stroj, simulátor). Text návodu prošel jeden nezávislý kontrolní průchod (30. 10. 2026).
> ⌚ **Na skutečných hodinkách:** widget **1.31.0** a ciferník **0.3.0** běží od 18. 11. 2026 na hodinkách **vívoactive 6**
> (nahrané kabelem, spárované; glykémie na widgetu, v glance i na ciferníku).
> ✅ Obrázky oken Windows: `WIN-I3`/`I4` jsou oficiální stránky ke stažení z 30. 10. 2026; ostatní okna Windows
> (`K0-01` až `K10-01`, kromě ilustrací `K9-MTP`) jsou z průchodu od nuly 13. 11. 2026 (viz níž). ✅ `WIN-K9-hodinky-garmin-apps.png` je **ilustrace** (kreslená,
> ne fotka; zdroj k úpravě `WIN-K9-hodinky-garmin-apps.svg`), `MOB-K10-parovani-appka.png` je skutečný snímek ze Zkušebny
> (emulátor, vymyšlený účet, pole pro kód prázdné). ✅ `K9-MTP-1`–`3` (režim přenosu souborů) jsou **ilustrace** podle
> oficiálního manuálu fēnix 8 (zdroje `K9-MTP-*.svg`) — simulátor nativní menu hodinek neukazuje.
>
> 🆕 **13. 11. 2026 — průchod od nuly na čistých Windows 11** (virtuální počítač, Java 21 a Git z návodu APK,
> SDK 9.3.0): kroky K0–K8 prošly po doinstalování **Visual C++ x86** (kap. 3.1 bod 2); kapitola 3.1 je přepsaná
> podle skutečného průvodce SDK Manageru. Obrázky `K0-01` až `K10-01` jsou z tohoto průchodu (účet `uzivatel`,
> vymyšlená adresa serveru, jméno Garmin účtu zakryté). K9–K11 v tomto průchodu jen v simulátoru; skutečné hodinky
> viz „Na skutečných hodinkách“ výš.
>
> 💻 **Na vašem PC to může vypadat jinak:** průchod běžel ve virtuálním počítači (česká Windows 11 Home, jen
> Microsoft Defender, bez připojených hodinek). Windows 10, anglická Windows, jiný antivirus nebo firewall můžou
> ukázat jiná okna nebo hlášky; časy berte jako odhad.

---

## 1 · 🎯 Co budete mít na konci

Na hodinkách Garmin **widget GlucoBite** (glykémie, trend, IOB, graf) a **ciferník GlucoBite Face**, oba sestavené
**vámi**, podepsané **vaším** klíčem a napojené na **váš** server GlucoBite.

| Widget (hlavní strana) | Přehled (glance) | Ciferník |
|---|---|---|
| ![Widget GlucoBite — hlavní strana](obrazky/W1-widget-hlavni.png) | ![Glance GlucoBite](obrazky/G1-glance.png) | ![Ciferník GlucoBite Face](obrazky/F1-cifernik.png) |

*(Simulátor, vymyšlená data ze Zkušebny.)*

---

## 2 · 🧰 Co potřebujete

| Co | Poznámka |
|---|---|
| 💻 PC s **Windows 10 nebo 11** | PowerShell je ve Windows už nainstalovaný |
| ⌚ **Hodinky Garmin** z tabulky podporovaných | `docs/MATICE-HODINEK-GARMIN.md` — 69 modelů (⛔ Instinct 3 Solar a Instinct E ne) |
| 🔌 **USB kabel** k hodinkám | ten, kterým hodinky nabíjíte |
| 📱 **Telefon s aplikací GlucoBite**, přihlášený na **váš** server | párování hodinek se potvrzuje v aplikaci |
| 🖥️ **Vlastní server GlucoBite** s adresou `https://…` | návod na server je zvlášť (`deploy/README.md`) |
| 👤 **Garmin účet** (zdarma) | jen kvůli stažení SDK v SDK Manageru |
| ⏱️ Čas | odhad: instalace programů **20–40 min** (včetně Javy a Gitu; máte-li je z návodu APK, asi 20 min), samotné sestavení **do 1 min** |
| 💾 Místo na disku | odhad: asi **2 GB** (SDK + data všech hodinek 1,8 GB) |

---

## 3 · 📥 Co si nainstalujete

| # | Program | Odkud (oficiálně) | Proč | ✅ Jak poznám, že je OK |
|---|---|---|---|---|
| 0 | **Microsoft Visual C++ 2015–2022 Redistributable (x86)** | <https://aka.ms/vs/17/release/vc_redist.x86.exe> | bez něj SDK Manager na čistých Windows nenaběhne (chyba `0xc000007b`) | instalátor napíše „Instalace byla úspěšná“ |
| 1 | **Garmin Connect IQ SDK Manager** | <https://developer.garmin.com/connect-iq/sdk/> | překladač pro hodinky (`monkeyc`) + simulátor + data vašich hodinek | v SDK Manageru je u SDK nápis *Current SDK* a v záložce *Devices* máte stažené své hodinky |
| 2 | **Java JDK 17 nebo novější** — např. **Eclipse Temurin** (Java 21 z návodu APK stačí) | <https://adoptium.net/> | překladač Garmin běží v Javě | skript v kroku K1 vypíše `OK Java: …` |
| 3 | **Git for Windows** | <https://git-scm.com/install/windows> | obsahuje `openssl` (výroba vašeho podpisového klíče) a umí stáhnout repo | skript v kroku K1 vypíše `OK openssl: …` |
| 4 | *(volitelně)* **Visual Studio Code** | <https://code.visualstudio.com/> | pohodlné čtení souborů a návodu | — |

### 3.1 · Connect IQ SDK Manager (nejdůležitější)

1. Otevřete <https://developer.garmin.com/connect-iq/sdk/> a klikněte na **Accept & Download for Windows** (stáhne se `.zip`).
   ![Stránka Garmin — Accept & Download for Windows](obrazky/K0-01-garmin-sdk-web.png)
2. ⭐ **Nejdřív Visual C++ (x86).** SDK Manager je 32bitový program a na čistých Windows mu chybí knihovny
   Microsoft Visual C++. Bez nich po spuštění vyskočí jen chyba:
   `Aplikaci (0xc000007b) se nepodařilo správně spustit. Kliknutím na tlačítko OK aplikaci ukončete.`
   ![Chyba 0xc000007b při spuštění sdkmanager.exe](obrazky/K0-06-sdkmanager-chyba-0xc000007b.png)
   Stáhněte **Microsoft Visual C++ 2015–2022 Redistributable (x86)** — pozor, **x86**, ne x64:
   <https://aka.ms/vs/17/release/vc_redist.x86.exe> › spusťte › zaškrtněte **Souhlasím s licenčními podmínkami** ›
   **Instalovat** › dotaz Windows (UAC) **Ano** › „Instalace byla úspěšná“ › **Zavřít**. Trvá to pár vteřin.
   ![Visual C++ x86 — souhlas s licencí a Instalovat](obrazky/K0-08-vcredist-licence.png)
   ![Visual C++ x86 — instalace byla úspěšná](obrazky/K0-10-vcredist-hotovo.png)
   Máte-li ho už nainstalovaný (na běžném PC častý případ — instalují ho hry a jiné programy), instalátor místo
   licence ukáže **Změnit instalaci** s tlačítky **Opravit / Odinstalovat / Zavřít** — stačí **Zavřít**.
   ![Visual C++ x86 už nainstalovaný — Změnit instalaci › Zavřít](obrazky/K0-10b-vcredist-uz-nainstalovano.png)
3. ZIP se SDK Managerem rozbalte (pravým tlačítkem → **Extrahovat vše…**) a ve složce spusťte **`sdkmanager.exe`**.
   ![Rozbalená složka se sdkmanager.exe](obrazky/K0-05-sdkmanager-exe.png)
4. Projděte **průvodce prvním spuštěním**:
   1. **Connect IQ License Agreement** — výchozí volba je *I do not accept…* ⇒ přepněte na **I accept the terms of
      the license agreement** › **OK**.
      ![SDK Manager — licence](obrazky/K0-11-sdk-manager-licence.png)
   2. *Welcome to Connect IQ! … log in to your developer account* › **Login** › v okně *Connect IQ SDK Manager
      Login* vyplňte **e-mail a heslo Garmin účtu** (stejného jako v aplikaci Garmin Connect) › **Sign In**.
      Účet nemáte? Odkaz *Create One*.
      ![Přihlášení Garmin účtem (e-mail zakrytý)](obrazky/K0-14-garmin-sign-in-vyplneno.png)
   3. Pod tlačítkem se objeví *Logged in as <vaše jméno>* › **Next**.
      ![Přihlášeno (jméno zakryté)](obrazky/K0-15-sdk-manager-prihlasen.png)
   4. *Would you like to allow the SDK manager to update automatically?* — nechte výchozí volbu › **Next**.
   5. *Would you like to update SDKs in the background?* — nechte výchozí volbu › **Next**.
      *(V textu okna může být rozbitá diakritika, např. `itâ€™s` — nevadí.)*
   6. *Would you like to update the Connect IQ device library in the background?* — výchozí **Automatically update
      the device library** stáhne data **všech** hodinek (asi 180 modelů, celkem s SDK asi **1,8 GB**, několik minut).
      Nechcete-li tolik stahovat, zvolte **Notify me when new device updates are available** a své hodinky pak
      stáhněte ručně (bod 6 níž). › **Finish**.
      ![Průvodce — aktualizace zařízení na pozadí](obrazky/K0-18-sdk-manager-zarizeni-pozadi.png)
   7. SDK Manager **sám** začne stahovat nejnovější SDK: `Info: SDK 9.3.0 is being downloaded.` › **OK**.
   8. S výchozí volbou hned potom okno *Devices Downloaded: New devices are being downloaded:* s dlouhým seznamem › **OK**.
      Nechte ho doběhnout a okno nezavírejte uprostřed stahování.
      ![Devices Downloaded](obrazky/K0-20-devices-downloaded.png)
   9. Dotaz *Set Connect IQ 9.3.0 as your current SDK?* › **Ano** (Yes).
      ![Dotaz na Current SDK](obrazky/K0-21-use-as-sdk-dotaz.png)
5. ✅ Kontrola — záložka **SDK**: u stažené verze svítí **Current SDK**. Křížek ✕ znamená „staženo“
   (⛔ neklikat, kliknutím byste SDK smazali). *(Kdyby Current SDK nesvítilo: u verze klikněte na **Use as SDK**.)*
   ![SDK Manager — záložka SDK, Current SDK](obrazky/K0-22-sdk-current.png)
6. ✅ Kontrola — záložka **Devices** › rozbalte skupinu podle *API level* (např. *fēnix 9 Pro 43mm* je v **API level 6.0**):
   u svých hodinek máte křížek ✕ = staženo (⛔ neklikat, smazal by je). Při volbě *Notify me…* v bodě 4.6 tady
   u svých hodinek klikněte na **šipku dolů** (stáhnout).
   ![SDK Manager — záložka Devices, fēnix 9 Pro 43mm staženo](obrazky/K0-24-devices-fenix9pro43mm.png)

⚠️ SDK Manager i později při spuštění sám stahuje aktualizace zařízení (okno *Devices Downloaded*) a může stáhnout
i novou verzi SDK. Nechte ho doběhnout.

💡 SDK se uloží do `%APPDATA%\Garmin\ConnectIQ\Sdks\`, hodinky do `%APPDATA%\Garmin\ConnectIQ\Devices\<model>\`.
Skript si je tam najde sám.

### 3.2 · Java (Eclipse Temurin)

Na <https://adoptium.net/temurin/releases/> si stáhněte **JDK** (verze 17, 21 nebo novější, Windows x64, `.msi`).
V instalátoru zapněte **„Add to PATH“** (a klidně i **„Set JAVA_HOME“**).
💡 Máte-li už Javu 21 z návodu na sestavení APK, nic dalšího neinstalujte — stačí. (Pro APK musí být Java 21;
hodinkám stačí 17 a novější, takže jedna Java 21 poslouží oběma.)
![Stránka ke stažení Eclipse Temurin (adoptium.net) — tlačítko MSI](obrazky/WIN-I3-temurin-stazeni.png)

### 3.3 · Git for Windows

Na <https://git-scm.com/install/windows> si stáhněte instalátor a projděte ho s **výchozími volbami** (Next, Next…).
![Stránka ke stažení Git for Windows (git-scm.com) — odkaz Click here to download](obrazky/WIN-I4-git-stazeni.png)

⚠️ Po instalaci **zavřete a znovu otevřete** všechna okna PowerShellu — jinak nové programy neuvidí.

---

## 4 · 🪜 Kroky

> Kroky `K1`–`K8` dělá skript sám, jen se vás zeptá na adresu serveru a model hodinek. Tady je popsané, co při nich
> uvidíte a co dělat, když se něco nepovede. `K0`, `K9`–`K11` děláte rukama.

### KROK 0 — Stáhněte GlucoBite a otevřete PowerShell  (kód kroku: `K0-SPUSTENI`)

**Proč:** skript a zdrojáky widgetu jsou v repozitáři GlucoBite.

**Udělejte:**
1. Stáhněte repozitář **`glucobite-garmin`** (<https://github.com/glucobite/glucobite-garmin>, na GitHubu **Code → Download ZIP**)
   a rozbalte ho např. do `C:\GlucoBite` (krátká cesta bez diakritiky a mezer je nejbezpečnější).
   *(Server a aplikace do telefonu jsou v druhém repozitáři `glucobite`.)*
2. V Průzkumníku otevřete složku `C:\GlucoBite`, klikněte do **adresního řádku**, napište `powershell` a stiskněte **Enter**.
   ![Průzkumník — otevření PowerShellu ve složce repa](obrazky/K0-25-pruzkumnik-adresni-radek.png)
   *(Na obrázku je repo ve složce `C:\Users\uzivatel\glucobite` — na umístění nezáleží, hlavně spouštějte
   PowerShell v kořeni repa.)*
3. V okně PowerShellu spusťte skript:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\sestav-hodinky.ps1
```

💡 `-ExecutionPolicy Bypass` platí **jen pro tohle jedno spuštění** — nic se v systému nemění.

**Uvidíte:**

```text
GlucoBite - sestavte si widget a cifernik (skript 1.0.0)
GlucoBite je aplikace ve vyvoji - sestavujete si ji na vlastni odpovednost.
Widget ani cifernik NEJSOU alarm - alarmy hypoglykemie jsou v telefonu.

[K1-NASTROJE] Kontrola nastroju (Java, Connect IQ SDK, zarizeni, openssl)
```

![Spuštění skriptu v PowerShellu](obrazky/K0-26-spusteni-skriptu.png)

**Když ne:**
- `… cannot be loaded because running scripts is disabled on this system` (česky „… spouštění skriptů je v tomto
  systému zakázáno“) ⇒ spouštíte `.\scripts\sestav-hodinky.ps1` napřímo; použijte celý příkaz výš s `-ExecutionPolicy Bypass`.
- `The argument '.\scripts\sestav-hodinky.ps1' to the -File parameter does not exist.` (i v české verzi Windows bývá anglicky) ⇒ PowerShell není ve složce repa. Napište `cd C:\GlucoBite` a zkuste to znovu.

### KROK 1 — Kontrola nástrojů  (kód kroku: `K1-NASTROJE`)

**Proč:** bez Javy, Connect IQ SDK, stažených hodinek a `openssl` se nedá nic sestavit.

**Udělejte:** nic — skript to zkontroluje sám.

**Uvidíte:**

```text
[K1-NASTROJE] Kontrola nastroju (Java, Connect IQ SDK, zarizeni, openssl)
  OK Repo: C:\Users\uzivatel\glucobite
  OK Java: openjdk version "21.0.13" 2026-10-20 LTS
  OK Connect IQ SDK: connectiq-sdk-win-9.3.0-2026-10-20-95888f262
  OK Stazenych zarizeni v SDK: 180
  OK openssl: C:\Program Files\Git\usr\bin\openssl.exe
```

💡 Čísla verzí, počet zařízení a cesty se u vás můžou lišit (jiná Java, novější SDK, jen vaše hodinky = `1`,
jiná složka repa). Rozhoduje, že všech pět řádků začíná `OK`.

![Výpis kroku K1 — vše OK](obrazky/K1-01-nastroje-ok.png)

**Když ne:**
- `STOP [K1-NASTROJE] Java nenalezena.` nebo `Java je moc stara` ⇒ nainstalujte Javu (kap. 3.2), **zavřete a otevřete** PowerShell.
- `STOP [K1-NASTROJE] Connect IQ SDK nenalezeno (monkeyc.bat v %APPDATA%\Garmin\ConnectIQ\Sdks).` ⇒ v SDK Manageru stáhněte SDK a klikněte na **Use as SDK** (kap. 3.1).
- `STOP [K1-NASTROJE] V SDK Manageru neni stazene zadne zarizeni …` ⇒ SDK Manager → **Devices** → stáhněte své hodinky.
- `STOP [K1-NASTROJE] openssl nenalezen …` ⇒ nainstalujte Git for Windows (kap. 3.3).

### KROK 2 — Adresa vašeho serveru  (kód kroku: `K2-SERVER`)

**Proč:** widget posílá a čte data z **vašeho** serveru. Adresa se do widgetu „zapeče“ při sestavení.

**Udělejte:** na otázku napište adresu svého serveru a stiskněte Enter (stejnou, jakou máte v aplikaci GlucoBite):

```text
Adresa vaseho serveru (napr. https://server.example.org): https://server.example.org
```

Pravidla: **jen `https://`**, bez cesty, **bez `/` na konci**, nejvýš 60 znaků za `https://`.
Příště skript nabídne poslední adresu (Enter = ponechat).

**Uvidíte:**

```text
[K2-SERVER] Adresa vaseho serveru GlucoBite
  OK Server: https://s***.org (plna adresa se nikam nevypisuje)
```

![Výpis kroku K2 — adresa serveru (vymyšlená)](obrazky/K2-01-server.png)

**Když ne:**
- `STOP [K2-SERVER] C:\Users\<vy>\.glucobite-hodinky\nastaveni.json neni platny JSON.` ⇒ soubor někdo ručně rozbil; vraťte ho ze zálohy (viz K5).
- `STOP [K2-SERVER] Adresa neni ve tvaru https://server.example.org (jen https, bez cesty, bez "/" na konci).` ⇒ smažte `/` na konci nebo `/api…`, zkontrolujte `https`.
- `STOP [K2-SERVER] localhost / 127.0.0.1 / 10.0.2.2 z hodinek nikam nevedou …` ⇒ hodinky jdou na server přes telefon a internet; zadejte veřejnou adresu.
- `STOP [K2-SERVER] Adresa serveru nezadana.` ⇒ skript běží bez možnosti ptát se; přidejte `-Server https://server.example.org`.

### KROK 3 — Model hodinek  (kód kroku: `K3-MODEL`)

**Proč:** každý model Garmin má jiný displej a paměť — sestavuje se pro jeden konkrétní.

**Udělejte:** najděte své hodinky v `docs/MATICE-HODINEK-GARMIN.md`, zkopírujte **ID pro build** a napište ho:

```text
Model hodinek (napr. fenix9pro43mm): fenix9pro43mm
```

Skript vám předtím vypíše modely, které máte stažené v SDK a GlucoBite je podporuje
(`Stazene v SDK a podporovane: approachs50, …, vivoactive6` — se všemi staženými zařízeními je seznam dlouhý).

![Výpis kroku K3 — seznam modelů a otázka na model](obrazky/K3-01-model-otazka.png)

**Uvidíte:**

```text
[K3-MODEL] Model hodinek
  OK Model: fenix9pro43mm (v manifestu widgetu i ciferniku, stazeny v SDK)
```

**Když ne:**
- `STOP [K3-MODEL] Model 'fenix99' widget nepodporuje (neni v <iq:products> manifest.xml).` ⇒ překlep, nebo hodinky nejsou podporované. ⛔ ID nehádejte — vezměte ho z matice.
- `STOP [K3-MODEL] Zarizeni 'fenix9pro43mm' neni stazene v SDK Manageru.` ⇒ SDK Manager → **Devices** → **Download** u svých hodinek.

### KROK 4 — Váš vlastní podpisový klíč  (kód kroku: `K4-KLIC`)

**Proč:** Garmin pustí do hodinek jen aplikaci podepsanou klíčem. Ten klíč je **váš** a **stejný** musí podepsat
widget i ciferník (ciferník jinak data widgetu neuvidí).

**Udělejte:** nic — při prvním spuštění skript klíč vyrobí (RSA 4096, `openssl`) do
`%USERPROFILE%\.glucobite-hodinky\developer_key.der`. Při dalších spuštěních použije ten samý.

**Uvidíte (poprvé):**

```text
[K4-KLIC] Vas vlastni podpisovy klic
  OK Vyroben NOVY klic: C:\Users\<vy>\.glucobite-hodinky\developer_key.der
  !! ZALOHUJTE ho hned (USB disk / spravce hesel). NIKOMU ho neposilejte, nedavejte do gitu ani do chatu.
  !! Bez nej nepujde widget na hodinkach aktualizovat a cifernik neuvidi data widgetu.
```

**Uvidíte (příště):**

```text
  OK Pouzivam vas existujici klic: C:\Users\<vy>\.glucobite-hodinky\developer_key.der (obsah se necte)
```

![Výpis kroků K4 a K5 — nový klíč, výzva k záloze, vlastní ID](obrazky/K4-01-klic-a-id.png)

*(Na obrázku je `C:\Users\uzivatel\…` — u vás bude vaše uživatelské jméno.)*

⭐ **Hned teď** zkopírujte celou složku `%USERPROFILE%\.glucobite-hodinky` na USB disk (nebo do správce hesel jako přílohu).
Do adresního řádku Průzkumníka napište `%USERPROFILE%\.glucobite-hodinky` a stiskněte Enter.

**Když ne:**
- `STOP [K4-KLIC] Cesta vede ke klici majitele projektu …` / `Klic nesmi lezet v repu …` ⇒ použili jste `-Domov` uvnitř složky GlucoBite. Vynechte `-Domov`.
- `STOP [K4-KLIC] openssl genrsa selhal: …` ⇒ zkuste `& "C:\Program Files\Git\usr\bin\openssl.exe" version`; když nefunguje, přeinstalujte Git for Windows.
- `STOP [K4-KLIC] Klic … je podezrele maly (poskozeny?). Obnovte ho ze zalohy.` ⇒ obnovte klíč ze zálohy.
- `!! Slozka s klicem je v OneDrive - klic se synchronizuje do cloudu. …` (jen varování, skript pokračuje) ⇒ bezpečnější je
  výchozí složka mimo OneDrive; vynechte `-Domov`.

### KROK 5 — Vlastní ID aplikací  (kód kroku: `K5-ID`)

**Proč:** ID je „jméno“ aplikace v hodinkách. Vlastní ID zajistí, že se váš build nepřepíše s cizím.

**Udělejte:** nic — skript vygeneruje dvě ID (widget, ciferník) a uloží je spolu s adresou a modelem do
`%USERPROFILE%\.glucobite-hodinky\nastaveni.json`.

**Uvidíte (poprvé):**

```text
[K5-ID] Vlastni ID aplikaci (widget + cifernik)
  OK Vygenerovano vlastni ID: widget_id, cifernik_id -> C:\Users\<vy>\.glucobite-hodinky\nastaveni.json
     ID uz NEMENTE - hodinky by aplikaci braly jako jinou (parovani znovu).
```

**Uvidíte (příště):** `OK Vlastni ID z …\nastaveni.json (widget …, cifernik …)` — ID jsou stejná jako minule.

**Když ne:**
- `STOP [K2-SERVER] …\nastaveni.json neni platny JSON.` ⇒ soubor někdo ručně rozbil; vraťte ho ze zálohy.
  *(Hláška nese kód `K2-SERVER`, protože skript `nastaveni.json` čte už v kroku 2.)*
- `STOP [K5-ID] widget_id je stejne jako ID aplikace majitele …` ⇒ do `nastaveni.json` se dostalo ID z repa; smažte hodnotu (`""`), skript vyrobí novou.

### KROK 6 — Sestavení widgetu a ciferníku  (kód kroku: `K6-SESTAVENI`)

**Proč:** překladač Garmin z kódu vyrobí soubory `.prg`, které se nahrají do hodinek.

**Udělejte:** nic — trvá to zhruba 15–25 s (widget) + 10–15 s (ciferník); celý skript K1–K8 doběhne asi za minutu. Skript překládá **kopii** projektu v `hodinky-vystup\prace-glucobite-hodinky\`
(soubory v repu se nemění).

**Uvidíte:**

```text
[K6-SESTAVENI] Preklad widgetu a ciferniku (stejnym klicem)
  OK Kopie projektu: C:\GlucoBite\hodinky-vystup\prace-glucobite-hodinky (repo se nemeni)

--- widget 1.31.0 pro fenix9pro43mm
     Picked up JAVA_TOOL_OPTIONS: -Xmx3g
     WARNING: fenix9pro43mm: The launcher icon (24x24) isn't compatible with the specified launcher icon size of the device 'fenix9pro43mm' (60x60). The image will be scaled to the target size.
     WARNING: fenix9pro43mm: The entry point '$.GlucoBiteWidgetApp' was implicitly added to the glance process ...
     WARNING: fenix9pro43mm: ...GlucoBiteActivities.mc:533,16: Statement is not reachable.
     ...  (celkem asi 25–30 řádků WARNING)
     BUILD SUCCESSFUL
  OK Widget: GlucoBiteWidget-fenix9pro43mm.prg (270 kB) za 14 s

--- cifernik 0.3.0 pro fenix9pro43mm
     Picked up JAVA_TOOL_OPTIONS: -Xmx3g
     WARNING: fenix9pro43mm: The launcher icon (40x40) isn't compatible with the specified launcher icon size of the device 'fenix9pro43mm' (60x60). The image will be scaled to the target size.
     BUILD SUCCESSFUL
  OK Cifernik: GlucoBiteFace-fenix9pro43mm.prg (121 kB) za 10 s
```

✅ Řádky `WARNING:` jsou **neškodné** (viz kap. 6). Rozhoduje `BUILD SUCCESSFUL` a `OK`. Velikosti a časy se
u vás můžou o kousek lišit.

![Výpis kroku K6 — WARNING řádky a BUILD SUCCESSFUL](obrazky/K6-01-sestaveni-warning.png)

**Když ne:**
- `STOP [K6-SESTAVENI] Widget se neprelozil (exit …)` + ve výpisu `unknown product` ⇒ model není stažený v SDK Manageru.
- … + ve výpisu `OutOfMemoryError` ⇒ zavřete ostatní programy (prohlížeč) a spusťte skript znovu.
- … + jiný `ERROR:` ⇒ pošlete výpis a `hodinky-vystup\diagnostika.txt` (kap. 5).

### KROK 7 — Kontrola paměti pozadí  (kód kroku: `K7-PAMET`)

**Proč:** část widgetu, která běží na pozadí, má v hodinkách jen asi 30 kB. Když je větší, widget **potichu padá**
na nedostatek paměti. Skript proto změří velikost přímo ze souboru `.prg`.

**Udělejte:** nic.

**Uvidíte:**

```text
[K7-PAMET] Pamet pozadi widgetu (G6, limit 30500 B)
  OK Pozadi: 29836 B (kod 23836 + data 6000), limit 30500 B
```

*(Číslo se podle délky adresy serveru liší o desítky bajtů.)*

**Když ne:**
- `STOP [K7-PAMET] Pozadi widgetu … B je nad limitem 30500 B - NENAHRAVAT.` ⇒ ⛔ `.prg` nenahrávejte. Zkuste kratší adresu serveru; jinak pošlete diagnostiku.
- `STOP [K7-PAMET] Velikost pozadi NEVIM: … NENAHRAVAT (nevim = nevim, ne OK).` ⇒ `.prg` je zamčený (antivir, OneDrive); spusťte skript znovu.

### KROK 8 — Hotovo  (kód kroku: `K8-HOTOVO`)

**Proč:** shrnutí, kde jsou soubory a co dál.

**Uvidíte:**

```text
[K8-HOTOVO] Hotovo
  OK Widget:   C:\GlucoBite\hodinky-vystup\GlucoBiteWidget-fenix9pro43mm.prg
  OK Cifernik: C:\GlucoBite\hodinky-vystup\GlucoBiteFace-fenix9pro43mm.prg
  OK Diagnostika (bez tajemstvi): C:\GlucoBite\hodinky-vystup\diagnostika.txt

  Nahrani do hodinek:
     1. Pripojte hodinky USB kabelem k PC (v Pruzkumniku se objevi jako disk / zarizeni).
     ...  (body 1-7 = kroky K9-K11 tohoto navodu)
     Navod s obrazky: docs\navody\hodinky-sestaveni\NAVOD.md

  HOTOVO: widget 1.31.0 + cifernik 0.3.0 pro fenix9pro43mm, pozadi 29836 B.
```

Otevře se Průzkumník se složkou `hodinky-vystup`: dva soubory `.prg` a `diagnostika.txt`.

![Výpis kroku K8 — hotovo](obrazky/K8-01-hotovo.png)
![Průzkumník — složka hodinky-vystup se dvěma .prg](obrazky/K8-02-pruzkumnik-prg.png)

💡 Vyzkoušet v simulátoru na PC (bez hodinek): spusťte skript s `-Simulator`
(`powershell -ExecutionPolicy Bypass -File .\scripts\sestav-hodinky.ps1 -Simulator`). Skript se znovu zeptá na adresu
a model (Enter = ponechat), znovu přeloží a otevře **CIQ Simulator**.
- **Když uvidíte** okno **Zabezpečení Windows** (brána firewall) pro aplikaci **`simulator`** (Vydavatel: Neznámé) —
  stačí **Zrušit**, simulátor funguje i tak. (S jiným firewallem, např. z antiviru, může dotaz vypadat jinak.)
  ![Zabezpečení Windows pro simulator — stačí Zrušit](obrazky/K9-01-simulator-firewall.png)
- V simulátoru uvidíte přehled (glance) *Zadejte kod* a po otevření widgetu párování *Ziskavam kod…*. Bez
  dosažitelného serveru kód nepřijde — skutečné párování (K10) zkoušejte s hodinkami a svým serverem.
  ![Simulátor — glance nespárováno](obrazky/K9-02-simulator-glance-nesparovano.png)
  ![Simulátor — párování, získávám kód](obrazky/K10-01-simulator-parovani-ziskavam-kod.png)
  ⚠️ Pod *Ziskavam kod…* je teď vidět i věta `Server zatim neumi parovani z hodinek` — ukazuje se, i když server
  jen **není dosažitelný** (v simulátoru s vymyšlenou adresou vždy). Nejdřív zkontrolujte adresu z K2 a že server běží.

### KROK 9 — Nahrání do hodinek  (kód kroku: `K9-NAHRANI`)

**Proč:** GlucoBite není v obchodě Connect IQ — do hodinek se nahrává kabelem.

#### K9a — Připojení v režimu přenosu souborů (MTP)

**Proč:** ⚠️ tady se zasekne nejvíc lidí. Hodinky se k PC umí připojit dvěma způsoby (volba **USB Mode** v nastavení
hodinek): **MTP** (*Media Transfer Protocol* = přenos souborů — v Průzkumníku uvidíte složky hodinek) a **Garmin**
(hodinky se nabíjejí a jdou dál používat, ale soubory na ně nenakopírujete). Podle oficiálních manuálů Garmin to
nastavení mají např. fēnix 7 a 8, Forerunner 255 a 945, Venu 4 a vívoactive 6.

**Udělejte (příklad podle manuálu fēnix 8):**
1. Na ciferníku **podržte tlačítko MENU** (u fēnixu 8 prostřední levé) → **Watch Settings** (*Nastavení hodinek*) → **System** (*Systém*):
   ![Ilustrace — Watch Settings › System](obrazky/K9-MTP-1-nastaveni.png)
2. Vyberte **Advanced** (*Pokročilé*) → **USB Mode** (*Režim USB*):
   ![Ilustrace — System › Advanced](obrazky/K9-MTP-2-system.png)
3. Zvolte **MTP**:
   ![Ilustrace — USB Mode › MTP](obrazky/K9-MTP-3-usb-rezim.png)

*(Obrázky jsou **ilustrace** — simulátor Connect IQ spouští jen aplikace, nativní menu hodinek neumí ukázat.)*

**Jiný model = jiná cesta** (podle oficiálních manuálů Garmin). 💡 Máte-li hodinky v češtině, položky se jmenují česky:
*Settings* = **Nastavení**, *System* = **Systém**, *Advanced* = **Pokročilé**, *USB Mode* = **Režim USB**,
*MTP* = **MTP (Media Transfer)**.

| Hodinky | Cesta k volbě |
|---|---|
| fēnix 8 | MENU › **Watch Settings › System › Advanced › USB Mode** ([manuál](https://www8.garmin.com/manuals/webhelp/GUID-EECCAC99-90D6-4AB1-9A3A-EC433D3365E2/EN-US/GUID-B6EEC065-0BAB-4A19-8350-A3A9DA44AD1D.html)) |
| fēnix 7 | MENU › **System › USB Mode** ([manuál](https://www8.garmin.com/manuals/webhelp/GUID-C001C335-A8EC-4A41-AB0E-BAC434259F92/EN-US/GUID-1500E73F-F386-49AF-A542-25D4B1655A08.html)) |
| Venu 4 | **Settings › System › Advanced › USB Mode** ([manuál](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-67C130E2-B01F-4253-8810-4762AB9DEB1D.html)) |
| vívoactive 6 | **Settings › System › Advanced › USB Mode** ([manuál](https://www8.garmin.com/manuals/webhelp/GUID-8C2C402F-55AC-431F-9CF2-1442B89CE149/EN-US/GUID-67C130E2-B01F-4253-8810-4762AB9DEB1D.html)) · ✅ **ověřeno na skutečných hodinkách v češtině** (30. 10. 2026): **Nastavení › Systém › Pokročilé › Režim USB › MTP (Media Transfer)** |
| jiné | na [support.garmin.com](https://support.garmin.com/) vyhledejte svůj model → manuál (*Owner's Manual*) → heslo **USB Mode**. Některé modely volbu nemají vůbec nebo ji jmenují jinak (starší hodinky např. *mass storage* místo MTP). |

**Uvidíte:** v hodinkách je u **USB Mode** vybráno **MTP**. Po připojení kabelem se v Průzkumníku pod **Tento počítač**
objeví hodinky jako **zařízení** (ne jako disk s písmenem) — např. *fēnix 9 Pro*.

**Když ne:**
- Hodinky se v Průzkumníku vůbec neobjeví ⇒ zapojte kabel **přímo do PC**, ne do USB rozbočovače (hubu) — tak to
  píše manuál Garmin. Zkuste jiný port a **originální kabel Garmin** — levné kabely často umí jen nabíjet.
- Hodinky jen nabíjejí ⇒ zkontrolujte **USB Mode = MTP** (výš), odpojte a znovu připojte kabel.
- Pořád nic ⇒ zavřete **Garmin Express**, pokud běží, a připojte znovu. *(Že Garmin Express „drží“ hodinky,
  oficiální manuál neuvádí — je to jen tip.)*
- Mac ⇒ ⚠️ podle manuálu Garmin má macOS jen omezenou podporu MTP; návod je psaný pro Windows.

#### K9b — Zkopírování souborů

**Udělejte:**
1. Připojte hodinky **USB kabelem** k PC. V Průzkumníku se objeví jako zařízení (např. *fēnix 9 Pro*).
2. Otevřete na hodinkách složku **`GARMIN\APPS`** (*Tento počítač › fēnix 9 Pro › Internal Storage › GARMIN › APPS*;
   název „Internal Storage“ se může podle modelu a jazyka Windows lišit).
3. Zkopírujte do ní **oba** soubory `GlucoBiteWidget-<model>.prg` a `GlucoBiteFace-<model>.prg` z `hodinky-vystup`.
4. Hodinky **bezpečně odpojte** (ikona vysunutí) a odpojte kabel.

![Průzkumník — GARMIN\APPS na hodinkách se zkopírovanými .prg](obrazky/WIN-K9-hodinky-garmin-apps.png)

**Uvidíte:** v seznamu přehledů (glance) / widgetů na hodinkách položku **GlucoBite** — zatím nespárovanou:

![Glance — nespárováno](obrazky/P0-glance-nesparovano.png)

**Když ne:**
- Hodinky se v Průzkumníku neobjeví ⇒ vraťte se na **K9a** (režim MTP, kabel, port).
- V Průzkumníku nevidíte `GARMIN` ⇒ otevřete nejdřív složku hodinek (*Internal Storage*), `GARMIN` je uvnitř.
- ⛔ Nemažte na hodinkách soubory, u kterých nevíte, k čemu jsou — manuál Garmin varuje, že jsou tam systémové soubory.
- Na hodinkách GlucoBite není ⇒ zkontrolujte, že `.prg` je pro **váš** model (název souboru) a leží přímo v `GARMIN\APPS`.

### KROK 10 — Spárování s aplikací v telefonu  (kód kroku: `K10-PAROVANI`)

**Proč:** hodinky musí vědět, ke kterému účtu na vašem serveru patří.

**Udělejte:**
1. Na hodinkách otevřete **GlucoBite**. Ukáže **osmiznakový kód** (platí 5 minut):
   ![Párovací kód na hodinkách](obrazky/P1-parovani-kod.png)
2. V telefonu: aplikace **GlucoBite → Menu → Zdraví & wearables → Připojit hodinky Garmin**.
   ![Aplikace GlucoBite — Připojit hodinky Garmin](obrazky/MOB-K10-parovani-appka.png)
3. Opište kód do pole a klepněte na **Spárovat**, v dialogu potvrďte.
4. Hodinky ukážou **Potvrď účet** se zamaskovaným e-mailem — zkontrolujte, že je váš, a potvrďte tlačítkem výběru (**Confirm**):

| Hodinky čekají na potvrzení | Potvrzení na hodinkách |
|---|---|
| ![Potvrď účet](obrazky/P2-potvrd-ucet.png) | ![Spárovat s … Confirm](obrazky/P3-potvrzeni-parovani.png) |

**Uvidíte:** hlavní stranu widgetu s glykémií (obrázek v kap. 1). Na stránce **16/19 „Zařízení“** je verze, kterou jste sestavili:

![Stránka 16/19 Zařízení](obrazky/W16-zarizeni.png)

**Když ne:**
- Kód vypršel ⇒ zavřete a znovu otevřete GlucoBite na hodinkách, ukáže nový.
- Aplikace hlásí chybu kódu ⇒ zkontrolujte opis (`XXXX-XXXX`) a že telefon i hodinky jdou na **stejný** server (adresa z K2).
- ⛔ Kód nikomu nepřeposílejte a nezadávejte cizí kód — připojil by k vašemu účtu cizí hodinky.

### KROK 11 — Ciferník  (kód kroku: `K11-CIFERNIK`)

**Proč:** ciferník ukazuje glykémii přímo na hlavní obrazovce hodinek. Data bere z widgetu (sám na internet nechodí).

**Udělejte:** na hodinkách: dlouze podržte tlačítko (menu) → **Ciferník** (*Watch Face*) → vyberte **GlucoBite Face**.
*(Přesný název položky se liší podle modelu hodinek.)*

**Uvidíte:** ciferník s glykémií (obrázek v kap. 1). Hned po nahrání může chvíli ukazovat „cekam na data widgetu“:

![Ciferník čeká na data widgetu](obrazky/F2-cifernik-cekam-na-widget.png)

**Když ne:**
- „cekam na data widgetu“ zůstává i po spárování a pár minutách ⇒ widget a ciferník **nejsou podepsané stejným klíčem**
  (např. ciferník z jiného PC). Sestavte oba znovu tímhle skriptem se **stejnou** složkou `.glucobite-hodinky` a nahrajte oba.

---

## 5 · 🆘 Když se zaseknete

1. Skript při **každé chybě** (a i na konci) uloží **diagnostický výpis bez tajemství** do
   `hodinky-vystup\diagnostika.txt` (verze Windows, PowerShellu, Javy, SDK, model, kód kroku, hláška; adresa serveru
   jen zamaskovaná `https://s***.org`, žádný klíč, žádné jméno uživatele).
2. Otevřete ho v Poznámkovém bloku a **zkontrolujte**, že v něm není nic, co nechcete sdílet.
3. Vezměte **tenhle návod**, **výpis z okna PowerShellu** a **diagnostika.txt** a vložte je do svého AI pomocníka s větou:

> 🤖 *„Tady je návod GlucoBite ‚Sestavte si widget a ciferník na Windows‘. Zasekl jsem se u **KROKU <číslo> (<kód, např. K6-SESTAVENI>)**.
> Skript píše tohle: `<vlož výpis>`. Diagnostický výpis je níž. Pomoz mi krok za krokem, jsem začátečník na Windows.“*

*(Věta je psaná vaším hlasem k AI pomocníkovi, proto v ní tykáte vy jemu.)*

⛔ Nikdy nevkládejte `developer_key.der`, hesla ani tokeny — AI je k pomoci nepotřebuje.

---

## 6 · 🪤 Časté chyby

| Hláška (doslova) | Co znamená | Co udělat |
|---|---|---|
| `sdkmanager.exe - Chyba aplikace` / `Aplikaci (0xc000007b) se nepodařilo správně spustit.` | chybí Microsoft Visual C++ (x86) | nainstalujte <https://aka.ms/vs/17/release/vc_redist.x86.exe> (kap. 3.1 bod 2), pak spusťte `sdkmanager.exe` znovu |
| okno **Zabezpečení Windows** pro aplikaci `simulator` | simulátor chce přístup k síti | stačí **Zrušit**, simulátor funguje |
| `… cannot be loaded because running scripts is disabled on this system` | Windows nepustí skript spuštěný napřímo | spusťte `powershell -ExecutionPolicy Bypass -File .\scripts\sestav-hodinky.ps1` |
| `STOP [K1-NASTROJE] Java nenalezena.` | chybí Java | kap. 3.2, pak nové okno PowerShellu |
| `STOP [K1-NASTROJE] Connect IQ SDK nenalezeno (monkeyc.bat v %APPDATA%\Garmin\ConnectIQ\Sdks).` | SDK není stažené / nastavené | SDK Manager → SDK → šipka dolů (stáhnout) → **Use as SDK** |
| `STOP [K1-NASTROJE] openssl nenalezen (potrebuji ho na vyrobu podpisoveho klice).` | chybí Git for Windows | kap. 3.3 |
| `STOP [K2-SERVER] Adresa neni ve tvaru https://server.example.org (jen https, bez cesty, bez "/" na konci).` | překlep v adrese | `https://server.example.org` bez `/` na konci |
| `STOP [K3-MODEL] Model '…' widget nepodporuje (neni v <iq:products> manifest.xml).` | špatné ID modelu | ID z `docs/MATICE-HODINEK-GARMIN.md` |
| `STOP [K3-MODEL] Zarizeni '…' neni stazene v SDK Manageru.` | data hodinek nejsou v SDK | SDK Manager → Devices → Download |
| `WARNING: fenix9pro43mm: The launcher icon (40x40) isn't compatible with the specified launcher icon size of the device 'fenix9pro43mm' (60x60). The image will be scaled to the target size.` | ikonka se zvětší | ✅ neškodné, nic nedělejte (u widgetu stejná hláška s `(24x24)`) |
| `WARNING: … Statement is not reachable.` / `WARNING: … Cannot determine if container access is using container type.` | upozornění překladače na kód | ✅ neškodné |
| `WARNING: … The entry point '$.GlucoBiteWidgetApp' was implicitly added to the glance process …` (i `… background process …`) | překladač jen oznamuje, jak widget poskládal | ✅ neškodné |
| `STOP [K2-SERVER] localhost / 127.0.0.1 / 10.0.2.2 z hodinek nikam nevedou - zadejte verejnou adresu sveho serveru.` | zadali jste adresu, která funguje jen v PC | veřejná adresa `https://…` vašeho serveru |
| `STOP [K4-KLIC] Klic nesmi lezet v repu …` | `-Domov` ukazuje do složky GlucoBite | vynechte `-Domov` |
| `Picked up JAVA_TOOL_OPTIONS: -Xmx3g` | skript dal Javě víc paměti | ✅ normální, skript to po sobě uklidí |
| `unknown product` (ve výpisu překladače) | model není v SDK | SDK Manager → Devices → Download |
| `java.lang.OutOfMemoryError` (ve výpisu překladače) | málo paměti | zavřete ostatní programy, spusťte znovu |
| `STOP [K7-PAMET] Pozadi widgetu … B je nad limitem 30500 B - NENAHRAVAT.` | widget by v hodinkách padal | ⛔ nenahrávat; kratší adresa serveru / diagnostika do AI |
| hodinky se po připojení kabelem v Průzkumníku **neobjeví** | kabel jen nabíjí, rozbočovač (hub), nebo hodinky nejsou v režimu přenosu souborů | K9a: **USB Mode = MTP**, kabel přímo do PC, originální kabel Garmin, jiný port |
| hodinky se **jen nabíjejí**, žádná složka | hodinky jsou v režimu **Garmin** | K9a: na hodinkách **USB Mode → MTP**, kabel odpojit a připojit |
| hodinky se objeví, ale **bez souborů** / hned zmizí | často běží **Garmin Express** a hodinky si bere sám | zavřete Garmin Express, připojte znovu |
| v nastavení hodinek **USB Mode** není | model volbu nemá nebo ji jmenuje jinak | manuál svého modelu na [support.garmin.com](https://support.garmin.com/) |
| na ciferníku trvale `cekam na data widgetu` | widget nespárovaný, nebo jiný klíč | K10; oba `.prg` ze stejného běhu skriptu |
| `!!!! ZKUSEBNI BUILD (http://127.0.0.1:18765) - NENAHRAVAT DO HODINEK, jen simulator. !!!!` | spuštěno s `-Zkusebna` (jen pro test) | spusťte bez `-Zkusebna` se svou adresou |

---

## 7 · 📦 Co je na GitHubu (a co ne)

| ✅ Dostanete v repozitáři | ⛔ Nedostanete (a nepotřebujete) |
|---|---|
| zdrojáky widgetu `garmin-widget/` a ciferníku `garmin-cifernik/` | podpisový klíč majitele projektu (`developer_key`) — ⛔ nikdy ho nehledejte ani nepoužívejte |
| skript `scripts/sestav-hodinky.ps1` | skutečnou adresu serveru (v kódu je jen šablona `@@GB_API_BASE_URL@@`) |
| tenhle návod + obrázky, matici hodinek `docs/MATICE-HODINEK-GARMIN.md` | hesla, tokeny, jakákoli osobní data majitele nebo testerů |
| interní příručku sestavení autora (stojí na neveřejných skriptech; veřejný postup = tento návod) | hotové `.prg` — každý si je sestaví sám pro svůj server |

Co vznikne **u vás** a na GitHub **nepatří**: `%USERPROFILE%\.glucobite-hodinky\` (klíč + nastavení) a složka
`hodinky-vystup\` (je v `.gitignore`).

---

## 8 · 🔐 Bezpečnost

- 🔑 **`developer_key.der` nikdy nikomu** — ani kamarádovi, ani do chatu / AI, ani na GitHub. Kdo ho má, může vydávat
  aplikace „za vás“.
- 💾 **Zálohujte** složku `%USERPROFILE%\.glucobite-hodinky` (USB disk / správce hesel). **Ztracený klíč** = widget
  v hodinkách nejde aktualizovat bez odinstalace (a nového párování) a ciferník musíte sestavit znovu s novým klíčem.
- 🆔 **ID v `nastaveni.json` neměňte** — hodinky by aplikaci vzaly jako jinou.
- 🌐 Adresu svého serveru klidně mějte v `nastaveni.json` (je jen u vás). Diagnostika ji ukazuje jen zamaskovaně.
- 🔢 Párovací kód z hodinek zadávejte jen do **své** aplikace a nikomu ho neposílejte.
- 🧪 `-Zkusebna` je jen pro testy v simulátoru — takový `.prg` ⛔ nikdy do hodinek.
- 📡 Skript **nic neposílá ven** a nic nestahuje; jen čte soubory v repu a volá nainstalované programy.
- ℹ️ GlucoBite je aplikace ve vývoji; hodnoty z hodinek ověřujte podle oficiální aplikace senzoru.
  Widget ani ciferník **nejsou alarm**.
