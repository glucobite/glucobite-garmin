import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
//! ⚠️ Kvůli `Math.rand()` / `Math.srand()` v `deviceId()` — viz sekce
//! „Identita hodinek". `Toybox.Math` je od API 1.0.0 a je dostupné
//! i v background procesu.
import Toybox.Math;
import Toybox.System;
import Toybox.Time;

//! PÁROVÁNÍ — hodinky ukážou kód, uživatel ho opíše v appce (2026-08-27).
//!
//! ═══ PROČ SE SMĚR OTOČIL ═══
//! Do 27. 8. to chodilo obráceně: appka vydala kód, uživatel ho zadal
//! v **App Settings widgetu v Garmin Connect Mobile** a hodinky ho vyměnily
//! za token. ⛔ Tahle cesta se **nedá použít**, dokud widget není v Connect IQ
//! Store: **sideloadovaná** Connect IQ aplikace se v Garmin Connect Mobile
//! vůbec neobjeví, takže žádné App Settings nemá a kód není kam zadat.
//!
//! Nový směr je stejný jako párování televize:
//!   1. `POST /garmin-ciq/pair-init` (BEZ auth) → server vrátí kód
//!   2. hodinky ho **ukážou na displeji** (`pair_code` + `pair_code_exp`,
//!      kreslí `GlucoBiteWidgetView._drawPairCode`)
//!   3. uživatel ho opíše v mobilní appce, ta si nejdřív zjistí, o jaké
//!      hodinky jde (`/pair-lookup`), ukáže mu to a po jeho potvrzení párování
//!      dokončí (`/pair-confirm`) — ⚠️ **hodinek se ten krok netýká**, ať ho
//!      appka rozdělí na kolik volání chce. Pro widget se tím jen prodlouží
//!      doba, po kterou `/pair-poll` vrací `202`, o délku dialogu.
//!      *(Do 27. 8. to bylo jedno volání `/pair-claim`; rozdělilo se proto, že
//!      jednokrokové svázání dělalo z potvrzovacího dialogu v appce pouhou
//!      dekoraci — „Zrušit" už nic neodvolalo.)*
//!   4. `POST /garmin-ciq/pair-poll` (BEZ auth) → 202 = ještě ne, ptej se dál;
//!      200 = device token; 400 = kód neplatí, zahoď ho a vyžádej nový
//!   5. ⛔ token **se nepoužije hned** — odloží se do `pair_pending_token`
//!      a widget se v POPŘEDÍ zeptá „Sparovat s l***@…?". Teprve po **„Ano"
//!      zmáčknutém na hodinkách** jde do `jwt_token`. Viz železné pravidlo
//!      o podstrčeném párování níž a `confirmPending()` / `rejectPending()`.
//!
//! Kontrakt: `docs/API-KONTRAKT-WIDGET-V2.md`, sekce **2b**.
//! Server: `backend/routers/garmin_ciq.py`, `backend/services/garmin_pair_service.py`.
//!
//! ═══ ⭐⭐ ODPÁROVÁNÍ (2026-08-27) ═══
//! Opačný směr má tenhle modul taky: `revokeToken()` + `GlucoBiteUnpairRequest`
//! zavolají `POST /garmin-ciq/unpair` a token na serveru zneplatní. Volá se
//! z `GlucoBiteDiag.unpair()`, tedy po výslovném „Odparovat" na hodinkách.
//! ⛔ **Odvolání je BONUS, ne podmínka.** Lokální smazání proběhne vždycky —
//! i bez telefonu, bez internetu a bez serveru. Podrobnosti u `revokeToken()`.
//! Kontrakt: sekce **2b-5**.
//! ⭐ Od 2026-09-08 obojí bydlí v `GlucoBitePairingFg.mc` (viz níž).
//!
//! ═══ ⭐⭐ ROZDĚLENÍ PODLE SCOPE (2026-09-08, po 1.23.0) ═══
//! Tenhle modul je `(:background)` celý a byl největší v 32 kB pozadí (~7 kB
//! kódu), ⭐ přitom pozadí potřebuje jen polling (`tryPair(true)` → `_send`
//! → `_onInit/_onPoll` → `_stashToken`). Všechno, co spouští
//! VÝHRADNĚ stisk v otevřeném widgetu, se přestěhovalo DOSLOVA do
//! neanotovaného **`GlucoBitePairingFg`**: `confirmPending`, `rejectPending`,
//! `_activate`, `bumpGeneration`, `revokeToken`, `_sendBusy` a třída
//! `GlucoBiteUnpairRequest`. Klíče, konstanty, `_setMsg`, `_num`, `_str`,
//! `_noteUnpair` i `_req` zůstávají TADY a druhá půlka je volá plným jménem.
//! ⛔ Odsud (pozadí) se ⛔ NIKDY nevolá nic z `GlucoBitePairingFg` — v pozadí
//! ten symbol neexistuje (runtime „Symbol Not Found", ne chyba překladu).
//! ⛔ Kdo sem přidává funkci, kterou pozadí nevolá, ať ji dá do `…Fg`.
//!
//! ═══ ŽELEZNÁ PRAVIDLA ═══
//! ⛔⛔ **DO `jwt_token` SE NIKDY NEZAPÍŠE NEPOTVRZENÝ TOKEN** (P0, 2026-08-27).
//!    Kód se na displeji rozsvítí SÁM, bez akce uživatele. Kdo ho přečte —
//!    přes rameno, z fotky, na videohovoru, spolubydlící, personál ambulance —
//!    opíše ho ve SVÉ appce a **připojí cizí hodinky ke svému účtu**. Pak
//!    (a) zdravotní data majitele hodinek tečou přes `/batch` do účtu útočníka
//!    a (b) `/current` začne majiteli na zápěstí ukazovat **cizí glykémii,
//!    cizí trend a cizí IOB**. To je klinický problém, ne jen soukromí.
//!    ⚠️ Dialog v mobilní appce proti TOMUHLE SMĚRU nechrání — potvrzuje ho
//!    útočník. Jediná obrana, na kterou útočník nedosáhne, je stisk na CIZÍM
//!    ZÁPĚSTÍ. Proto `_stashToken` (odložit) + `confirmPending` (použít).
//!    ⚠️ Platilo to i pro STAROU cestu (`_onLegacy`, smazaná v 1.28.1).
//!
//! ═══ ⭐ 1.28.1 (30. 9. 2026): STARÁ CESTA (kód z App Settings → `/pair`) SMAZÁNA ═══
//! `_tryLegacy`, `_onLegacy`, `tryLegacyNow`, `_v1Only` (`pair_v1`), `rawCode`,
//! `normalize`, `hasPendingCode`, `clearCodeField`, `PROP_CODE`, `URL_PAIR`,
//! `REQ_LEGACY`, `CODE_LEN`, `COOL_RATE_S`, `V1_RECHECK_S`, abecedy `A_*`
//! + `resources/properties.xml`, `settings/settings.xml` a
//! `GlucoBiteWidgetApp.onSettingsChanged`. Podmínka smazání z komentáře
//! u `_tryLegacy` („⛔ KDY SE SMÍ SMAZAT", varianta b) je splněná: obě hodinky
//! v provozu mají build 1.27.0 z 27. 9. 2026 (⛔ žádný starší než 27. 8.)
//! a server má `/pair-init` + `/pair-poll` od 27. 8. 2026 (backend 1.5.0).
//! Navíc sideloadovaný widget App Settings v Garmin Connect vůbec nemá.
//! Důvod: 1.28.0 přetekla 32 kB pozadí (hlavička `.prg`: 32 333 B).
//! ⭐ Nová cesta i potvrzení účtu na hodinkách beze změny. 404 na
//! `/pair-init`/`/pair-poll` = obyčejná chyba (`_netText`), ⛔ žádný
//! 24h přepínač. Záznam: `docs/tester1/zaznamy/W1281.md`.
//! ⛔ **KÓD SE NIKDY NELOGUJE** do diagnostiky ani do chybové hlášky. Do UI jde
//!    vždycky jen DŮVOD. (Do `pair_code` se ukládá schválně — právě proto, aby
//!    se dal NAKRESLIT; je to jediné místo, kde smí být.)
//! ⛔ **Nikdy dva souběžné requesty.** Venu Sq 2 umí při dvou paralelních
//!    requestech odpojit BLE (známý problém z v1, viz komentář u `_fetchCurrent`
//!    v `GlucoBiteBackground`). Proto jednoprůchodový zámek `pair_busy` ve
//!    Storage (platí NAPŘÍČ PROCESY) a v background cyklu párování MÍSTO dávky.
//! ⛔ **ŽÁDNÉ `WatchUi` V TOMHLE SOUBORU.** Modul běží i v background service,
//!    kde UI neexistuje. Překreslení popředí se řeší callbackem (`setDoneCallback`),
//!    tikání odpočtu dělá `GlucoBitePairPoll` (samostatný soubor, jen popředí).
//! ⛔ **Z GLANCE SE NEPÁRUJE.** Hlídá to `_fgAllowed`, které odemyká až
//!    `GlucoBiteWidgetView.onShow()`.
//!    ⚠️ W31 (2026-08-28): důvod ⛔ NENÍ „glance nesmí na síť" — ⭐ **smí**
//!    (`GlucoBiteGlanceNet`, doloženo v hlavičce `GlucoBiteGlanceView`).
//!    Důvody jsou dva a oba platí dál: ① párování se dokončuje **potvrzením
//!    na plné obrazovce**, z karty se tedy dotáhnout nedá; ② tenhle modul je
//!    ⛔ mnohem těžší než jedno `GET /current` a glance má 32 kB.
(:background)
module GlucoBitePairing {

    // ═══ Endpointy ═══════════════════════════════════════════════════════════
    // ⭐ 1.31.0 (vlna 2026-10, Q6): ⛔ ŽÁDNÁ ADRESA SERVERU V GITU.
    // `URL_API`, `URL_CURRENT`, `URL_INIT`, `URL_POLL` a `URL_UNPAIR` jsou
    // konstanty TOHOTO modulu, ale leží ve vygenerovaném `GlucoBiteServer.mc`
    // (⛔ git, ⛔ ruční úprava). Vyrobí ho `garmin-widget/build-widget.ps1`
    // ze šablony `GlucoBiteServer.mc.sablona` a z `glucobite.config.json`
    // (klíč `GB_API_BASE_URL`). Bez platné konfigurace build ZASTAVÍ.
    // ⚠️ Proč ne vlastní modul: změřeno hlavičkou `.prg` — doplnění do
    // tohoto modulu = pozadí beze změny (29 816 B), nový modul +44 B.
    // ⚠️ ZÁMĚRNĚ celé literály, ne `URL_API + "/pair-init"`: skládání řetězců
    // ve `const` výrazu je v Monkey C past, kterou nejde odladit bez SDK.
    //
    // ⭐ 1.28.1: `URL_PAIR` (stará cesta `/pair`) smazáno — viz hlavička.
    // ⭐⭐ `URL_UNPAIR` — hodinky odvolají SVŮJ VLASTNÍ device token; jediný
    // endpoint párování S AUTENTIZACÍ (Bearer device token — právě ten, který
    // se ruší). Server si `jti` bere z ověřeného tokenu, ne z těla
    // (`backend/routers/garmin_ciq.py`, `unpair_device`). ⛔ Tělo se NEPOSÍLÁ.

    // ── Druh requestu ────────────────────────────────────────────────────────
    // Odpověď se zpracovává jinak pro každý z nich, a `Communications` nám
    // v callbacku neřekne, na co odpovídá. Proto si druh neseme s requestem.
    const REQ_INIT = 0;
    const REQ_POLL = 1;
    // ⚠️ 1.28.1: `REQ_LEGACY = 2` smazáno; hodnota 2 se ⛔ NEPOUŽÍVÁ znovu
    // (druh leží ve Storage `pair_busyk`, starý zápis by se spletl s novým).

    //! ⭐ Odvolání tokenu (`/unpair`). ⚠️ Nese ho `GlucoBiteUnpairRequest`,
    //! ne `GlucoBitePairRequest` — ostatní dva posílají tělo a žádnou hlavičku
    //! `Authorization`, tenhle přesně naopak.
    const REQ_UNPAIR = 3;

    // ⭐ 1.28.1: `PROP_CODE` („pairCode", App Settings) a `CODE_LEN` smazány
    // se starou cestou — viz hlavička.

    // ── Klíče v Application.Storage ──────────────────────────────────────────
    // ⚠️ Prefix `pair_`. `needs_pairing` (bez prefixu) je STARŠÍ klíč sdílený
    // s `GlucoBiteCurrent` a `GlucoBiteBackground` — ten se nepřejmenovává.
    const K_HINT     = "pair_hint";      //! „l***@…" — jen pro zobrazení
    const K_AT       = "pair_at";        //! kdy se spárovalo (čas hodinek)
    const K_MSG      = "pair_msg";       //! DŮVOD pro UI, ⛔ nikdy kód
    const K_MSG_AT   = "pair_msgat";
    const K_COOL     = "pair_cool";      //! do kdy se nemá volat server (unix)
    const K_BUSY     = "pair_busy";      //! jednoprůchodový zámek (unix startu)

    //! Který druh requestu zrovna běží. ⚠️ NENÍ to duplikát `K_BUSY`:
    //! `isBusy()` (zámek proti souběhu) musí být `true` u KAŽDÉHO requestu, ale
    //! UI má překreslit obrazovku na „Paruji…" jen u těch, které něco mění.
    //! Bez tohohle rozlišení by kód na displeji **problikával každých 10 s**,
    //! kdykoli odejde tichý dotaz `/pair-poll` — přesně ve chvíli, kdy si ho
    //! uživatel opisuje.
    //! ⚠️ `GlucoBiteDiag.unpair()` tenhle klíč nemaže, ale nevadí to: čte se
    //! výhradně tehdy, když platí `K_BUSY`, a ten se maže.
    const K_BUSY_KIND = "pair_busyk";

    //! ⭐ Kód NA DISPLEJI a jeho expirace. ⚠️ JMÉNA JSOU DOHODNUTÁ
    //! s `GlucoBiteWidgetView._drawPairCode` — **neměnit**. Tenhle modul je
    //! plní, view je jen čte.
    const K_CODE     = "pair_code";      //! String „K7M4-P2XQ" (s oddělovačem)
    const K_CODE_EXP = "pair_code_exp";  //! Number, unix konec platnosti

    //! ⭐⭐ ODLOŽENÝ, JEŠTĚ NEPOTVRZENÝ TOKEN (P0 oprava 2026-08-27).
    //!
    //! Sem padne token z `/pair-poll` (do 1.28.0 i ze starého `/pair`). ⛔ Do `jwt_token`
    //! se přesune **až po „Ano" na hodinkách** (`confirmPending`).
    //!
    //! ⚠️ PROČ TŘI KLÍČE A NE JEDEN SLOVNÍK: `Application.Storage` sdílí
    //! background service i popředí a v tomhle projektu se všude ukládají
    //! ploché hodnoty (`Number`/`String`). Slovník by byl jediná výjimka
    //! a při částečném zápisu by se nedal rozumně ověřit.
    //!
    //! ⛔ `pair_pending_hint` může CHYBĚT (server ho neposlal). To NENÍ důvod
    //! potvrzení přeskočit — je to důvod ukázat VAROVÁNÍ „Ucet nelze overit!".
    const K_PEND      = "pair_pending_token";
    const K_PEND_HINT = "pair_pending_hint";
    const K_PEND_AT   = "pair_pending_at";   //! kdy token dorazil (unix)

    //! Jak dlouho se na potvrzení čeká, než se odložený token zahodí.
    //!
    //! ⚠️ NENÍ to nula ani nekonečno. Nula by znamenala, že token dorazivší
    //! v background cyklu je k ničemu (uživatel widget hned neotevře).
    //! Nekonečno by znamenalo, že nepotvrzený token — tedy přesně to, co se
    //! může vyklubat jako útok — leží na hodinkách navěky. Den je kompromis:
    //! kdo párování začal, otevře widget týž den; kdo ne, začne znovu a nic
    //! neztratí (server vydá nový kód).
    const PENDING_TTL_S = 24 * 60 * 60;

    // ⭐ 1.28.1: `K_V1` („pair_v1" = 24 h jet starou cestou po 404) smazáno.
    // Zbytek klíče na hodinkách nikdo nečte (neškodí).

    // ═══ ⭐⭐ STOPA PO ODVOLÁNÍ TOKENU (diagnostika) ═════════════════════════
    //
    //! Jak dopadl poslední pokus o `/unpair` a kdy byl.
    //!
    //! ⛔ ZÁMĚRNĚ SE Z TOHO NEDĚLÁ HLÁŠKA PRO UŽIVATELE (`pair_msg`). Odpárování
    //! je z jeho pohledu HOTOVÉ v okamžiku, kdy `unpair()` doběhne — lokální
    //! stav je smazaný, tečka. Serverové odvolání je bonus a jeho selhání není
    //! nic, s čím by uživatel na hodinkách mohl pohnout; hláška „nepovedlo se"
    //! by mu jen na půl hodiny zablokovala obrazovku s novým párovacím kódem.
    //!
    //! ⚠️ Klíče mažou `GlucoBiteDiag.unpair()` (aby záznam patřil VŽDY jen
    //! poslednímu odpárování) — jsou proto vyjmenované i tam.
    //!
    //! 🟡 OTEVŘENÉ: hodnota se zatím NIKDE NEKRESLÍ. Je to vědomý kompromis
    //! (zadání znělo „tiše zapiš"), ne opomenutí — ale znamená to, že se dá
    //! přečíst jen přes debug. Kdo bude přidávat řádek do `drawErrors`, ať
    //! napřed přepočítá rozpočet místa na stránce.
    const K_UNPAIR_RC = "pair_unp_rc";
    const K_UNPAIR_AT = "pair_unp_at";

    //! Hodnoty `K_UNPAIR_RC`, které NEJSOU odpovědí serveru.
    //!
    //! ⚠️ ZÁMĚRNĚ malá kladná čísla: HTTP kódy začínají na 100 a chyby
    //! Connect IQ jsou záporné (−1 `BLE_ERROR`, −104 bez telefonu, −300 bez
    //! internetu), takže se s ničím nepotkají.
    const RC_SENDING = 1;   // request odešel, odpověď (zatím) nedorazila
    const RC_SKIPPED = 2;   // ⛔ vůbec se neodeslal — běžel jiný request
    const RC_THROWN  = 3;   // `makeWebRequest` vyhodil výjimku

    //! Zámek se po téhle době uvolní i bez odpovědi. Pád před callbackem by
    //! jinak zablokoval párování navždy — stejná pojistka jako `is_sending`
    //! v `GlucoBiteBackground`.
    const BUSY_TIMEOUT_S = 120;

    // ═══ KADENCE DOTAZOVÁNÍ — z čeho vychází ═════════════════════════════════
    //
    //! ⭐ Jak často se smí volat `/pair-poll`.
    //!
    //! POČÍTÁNO Z RATE LIMITU SERVERU, ne odhadem:
    //!   `backend/middleware/rate_limit.py`, `garmin_pair_poll_rate_limit`
    //!   → **90 dotazů / 300 s na IP**.
    //! Kód platí 300 s (`INIT_TTL` v `garmin_pair_service.py`), takže:
    //!   * kontrakt doporučuje 5 s → 60 dotazů / párování = 67 % rozpočtu,
    //!   * my bereme **10 s → 30 dotazů / 300 s = 33 % rozpočtu**.
    //!
    //! PROČ DVOJNÁSOBEK PROTI DOPORUČENÍ:
    //!   1. **Venu Sq 2 odpojuje BLE při příliš častých requestech** (známý
    //!      problém z v1, kvůli kterému je i sběr dat na 5 minutách). Párování
    //!      běží přesně ve chvíli, kdy je spojení nejčerstvější a nejkřehčí.
    //!   2. Do téhož kbelíku (per IP, tedy per telefon) padá i dotaz
    //!      z background cyklu, opakování po síťové chybě a případné druhé
    //!      hodinky v domácnosti. Se 30 dotazy zbývá ~60 requestů rezervy;
    //!      s 60 dotazy by stačil jeden souběh a párování by skončilo na 429.
    //! Cena: uživatel čeká po opsání kódu nejvýš 10 s. To je přijatelné.
    const POLL_INTERVAL_S = 10;

    //! Po 429 na `/pair-poll` počkat, až okno serveru (300 s) proteče.
    const COOL_RATE_POLL_S = 5 * 60;

    //! Po 429 na `/pair-init` totéž pro jeho okno (6 / 600 s).
    const COOL_RATE_INIT_S = 10 * 60;

    //! Po 400 na `/pair-poll`. ⚠️ NENÍ to nula: 400 znamená „kód neexistuje /
    //! už byl vyzvednutý / patří jinému zařízení". Propadlý kód poznáme sami
    //! z `pair_code_exp` a nový si vyžádáme HNED (viz `tryPair`), takže tenhle
    //! cooldown brzdí jen situaci, kdy je něco systematicky špatně — bez něj
    //! by se točila smyčka init → poll → 400 → init a za minutu by spálila
    //! rate limit vydávání kódů.
    const COOL_POLL_BAD_S = 30;

    //! Po síťové chybě nebo 5xx stačí krátká pauza — kód pořád platí.
    const COOL_NET_S = 2 * 60;

    //! Jak dlouho se hláška ukazuje. Starší se přestane zobrazovat, aby
    //! na obrazovce netrčelo „Kod neplati" tři dny po tom, co se to vyřešilo.
    const MSG_TTL_S = 30 * 60;

    // ── Platnost kódu z odpovědi ────────────────────────────────────────────
    //! Když `expires_in_seconds` nedorazí nebo je nesmyslné. ⚠️ Meze jsou tu
    //! proto, že z expirace počítáme ODPOČET NA DISPLEJI: záporná nebo obří
    //! hodnota by uživateli tvrdila nesmysl a zablokovala automatickou obnovu.
    const TTL_DEFAULT_S = 300;
    const TTL_MIN_S = 30;
    const TTL_MAX_S = 3600;

    // ⭐ 1.28.1: abecedy `A_LOWER`/`A_UPPER`/`A_DIGIT` (normalizace kódu z App
    // Settings) smazány se starou cestou.

    //! Drží běžící request, dokud nedorazí odpověď.
    //! ⚠️ Bez téhle reference není jisté, že instanci nesebere GC dřív,
    //! než se zavolá callback.
    var _req = null;

    //! Volitelný callback „hotovo" pro POPŘEDÍ (překreslení obrazovky).
    //! ⛔ V background service zůstává `null` — tam žádné UI není.
    var _done = null;

    //! ⛔ SMÍ POPŘEDÍ NA SÍŤ? Odemyká se AŽ otevřením plné obrazovky widgetu.
    //!
    //! PROČ: `AppBase.onStart()` běží i tehdy, když se aplikace spustí jako
    //! GLANCE (karta v seznamu po přejetí z ciferníku). ⛔ A z glance se
    //! **nepáruje** — ⚠️ W31: ne proto, že by glance nesměla na síť (⭐ smí),
    //! ale proto, že párování se dokončuje potvrzením na plné obrazovce
    //! a tenhle modul je na 32kB glance rozpočet příliš těžký.
    //!
    //! Proměnná je per-proces: glance, otevřený widget a background service
    //! jsou tři samostatné procesy. V glance procesu tudíž zůstane `false`.
    var _fgAllowed = false;

    //! Volá `GlucoBiteWidgetView.onShow()` — jsme v plné obrazovce widgetu.
    function enableForeground() as Void {
        _fgAllowed = true;
    }

    // ═══ Stav párování ═══════════════════════════════════════════════════════

    //! Máme vůbec přístup k datům? (Jestli token PLATÍ, se pozná až z odpovědi
    //! serveru — to hlídá `needs_pairing`.)
    function hasToken() as Lang.Boolean {
        var v = null;
        try { v = Application.Storage.getValue("jwt_token"); } catch (e) { return false; }
        return v instanceof Lang.String && !v.equals("");
    }

    //! Odmítl server náš token? Nastavuje `GlucoBiteCurrent` / `GlucoBiteBackground`
    //! po 401 — je to STAV „musíš se spárovat znovu".
    function needsPairing() as Lang.Boolean {
        var v = null;
        try { v = Application.Storage.getValue("needs_pairing"); } catch (e) { return false; }
        return v != null;
    }

    // ═══ ⛔⛔ STAV „ČEKÁ NA NOVÉ SPÁROVÁNÍ" (bod 5 rozboru, 1.17.0) ══════════
    //
    // 🔴 CO SE OPRAVUJE. Po `401` se nastavil `needs_pairing`, ⛔ **ale token
    // zůstal uložený** — a všechny další větve kontrolovaly ⛔ jen jeho
    // EXISTENCI. Background cyklus se tedy choval takhle:
    //     `shouldPair()` → true → `tryPair(true)` → z pozadí se nový kód
    //     nevyžaduje → `false` → ⛔ **a hned o pár řádků níž odešla dávka
    //     s týmž odmítnutým tokenem.** Každých pět minut. Donekonečna.
    // ⛔ Text kontraktu, že hodinky přestanou zkoušet, se s kódem ⛔ nekryl.
    //
    // ⭐ NOVĚ JE TO EXPLICITNÍ STAV. `awaitingRepair()` ⇒ ⛔ žádný běžný
    // požadavek (dávka, `/current` z pozadí, `/current` z popředí, glance).
    // ⭐ SBĚR DAT JE OD TOHO ODDĚLENÝ: vzorky i aktivity se čtou a ukládají
    // do fronty dál — přijít o tep jen proto, že neplatí přihlášení,
    // ⛔ nedává smysl. Odejdou po novém spárování.
    // ⭐ Párovací requesty (`/pair-init`, `/pair-poll`) tím dotčené ⛔ NEJSOU —
    // ty jsou právě ta cesta ven.

    //! ⭐ Čeká widget na nové spárování? ⇒ ⛔ ŽÁDNÉ běžné síťové požadavky.
    //! ⚠️ Je to synonymum `needsPairing()`; ⭐ existuje kvůli tomu, aby se dalo
    //! na volajícím místě přečíst, K ČEMU se ptáme (autorizace, ⛔ ne UI).
    function awaitingRepair() as Lang.Boolean {
        return needsPairing();
    }

    //! Kdy server naposledy odmítl token (401), případně kdy proběhlo poslední
    //! ověření. ⚠️ Zapisuje ho i `GlucoBiteCurrent.store` (viz `PAIR_REJECT_KEY`
    //! tam) — příznak a razítko ⛔ nesmí jít rozdělit.
    const K_REJECT_AT = "pair_rej_at";

    //! ⭐⭐ JAK ČASTO SE SMÍ ODMÍTNUTÝ TOKEN ZNOVU OVĚŘIT.
    //!
    //! ⚠️⚠️ **TOHLE JE VĚDOMÁ VÝJIMKA z pravidla o řádek výš** a patří k ní
    //! odůvodnění, ⛔ ne jen číslo:
    //!   * ⛔ Kdyby se ⛔ NIKDY nezkusilo, jediný přechodný `401` (výpadek
    //!     evidence tokenů na serveru, restart uprostřed požadavku) by hodinky
    //!     ⛔ **umlčel natrvalo** — u uživatele, který widget neotevře, klidně
    //!     na týdny. Data by se hromadila ve frontě, až by se začala zahazovat.
    //!   * ⭐ Šest hodin = **4 požadavky denně místo 288**, tedy 98,6 % pryč.
    //!     To ⛔ není „zkouší to dokola"; to je pojistka proti slepé uličce.
    //!   * ⭐ Ověřuje se ⛔ VÝHRADNĚ drobným `GET /current`, ⛔ **nikdy
    //!     odesláním dávky** — vzorky se s odmítnutým tokenem ⛔ neposílají.
    //! 📌 Kdo tuhle výjimku bude rušit, ⭐ ať napřed vyřeší, jak se widget
    //! z přechodného 401 dostane sám.
    const RECHECK_AFTER_S = 6 * 60 * 60;

    //! Smí se teď JEDNOU ověřit, jestli token náhodou zase neplatí?
    //! ⛔ `false`, když se nečeká na spárování (pak není co ověřovat).
    function shouldRecheckToken(now as Lang.Number) as Lang.Boolean {
        if (!needsPairing()) { return false; }
        var at = _num(K_REJECT_AT);
        // ⛔ Bez razítka se ⛔ NEOVĚŘUJE. Zbytek po starší verzi widgetu
        // ⛔ nesmí znamenat „zkus to hned" — razítko doplní nejbližší 401.
        if (at == null) {
            try { Application.Storage.setValue(K_REJECT_AT, now); } catch (e) {}
            return false;
        }
        var atN = at as Lang.Number;
        if (now < atN) { return false; }              // přehozené hodiny
        return (now - atN) >= RECHECK_AFTER_S;
    }

    //! Ověření právě odešlo. ⚠️ Razítko se posouvá PŘI ODESLÁNÍ, ⛔ ne až
    //! v callbacku — jinak by se neúspěšný pokus opakoval každý cyklus.
    function noteTokenRecheck(now as Lang.Number) as Void {
        try { Application.Storage.setValue(K_REJECT_AT, now); } catch (e) {}
    }

    // ═══ ⭐⭐ GENERACE SPÁROVÁNÍ (bod 8 rozboru, 1.17.0) ═════════════════════
    //
    // 🔴 Síťové callbacky zapisovaly do sdílené cache `cg_*` ⛔ bez kontroly,
    // jestli pořád patří témuž spárování. Odpárování nebo změna účtu uprostřed
    // rozpracovaného požadavku ⇒ ⛔ stará odpověď naplní právě smazanou cache
    // a na displeji jsou data PŘEDCHOZÍHO účtu.
    //
    // ⭐ Číslo se zvedne při KAŽDÉ změně identity: nové spárování (`_activate`)
    // i odpárování (`GlucoBiteDiag.unpair`). Požadavek si ho zachytí, odpověď
    // smí zapsat ⛔ jen při shodě (`GlucoBiteCurrent.genOk`).
    //
    // ⛔⛔ KLÍČ SE ⛔ NIKDY NEMAŽE — ani při odpárování, ani při resetu měřidel.
    // Kdyby se smazal, vrátil by se na 0 a rozpracovaná odpověď z generace 0
    // by po přeinstalaci ⛔ zase prošla. Je to čítač života ZAŘÍZENÍ, ⛔ ne účtu.
    // ⚠️ Přetečení `Number` (2^31 spárování) ⛔ neřeším — to je 68 milionů let
    // při jednom spárování za sekundu.
    const K_GEN = "pair_gen";
    // ⭐ `bumpGeneration()` (zvednutí čítače) je od 2026-09-08 v
    // `GlucoBitePairingFg` — volá ho jen `_activate` a `GlucoBiteDiag.unpair`.
    // ⛔ Klíč a jeho pravidla (nikdy nemazat) zůstávají tady.


    //! ⭐ Kód, který PRÁVĚ TEĎ platí a je na displeji — jinak `null`.
    //! ⚠️ ČISTÁ funkce: propadlý kód tu ZÁMĚRNĚ nemaže, aby ji šlo volat
    //! i z dotazů typu `isPairing()`. Úklid dělá `tryPair`, které jediné ví,
    //! že se má rovnou vyžádat nový.
    function liveCode(now as Lang.Number) as Lang.String or Null {
        // ⚠️ Platnost se testuje vzorem `x != null && …` V JEDNOM VÝRAZU —
        // stejně jako `isBusy()`. Rozepsané na dvě podmínky si typový kontroler
        // SDK `Number or Null` nemusí zúžit a spadne to na porovnání s `Null`.
        var exp = _num(K_CODE_EXP);
        var valid = (exp != null) && (exp > now);
        if (!valid) { return null; }
        return _str(K_CODE);
    }

    //! Zahoď kód z displeje. Volá se, když propadl, když ho server odmítl
    //! a po úspěšném spárování.
    function dropCode() as Void {
        try {
            Application.Storage.deleteValue(K_CODE);
            Application.Storage.deleteValue(K_CODE_EXP);
        } catch (e) {}
    }

    // ═══ ⭐⭐ ODLOŽENÝ TOKEN — ČEKÁ NA POTVRZENÍ NA HODINKÁCH ═════════════════

    //! Token, který dorazil ze serveru, ale uživatel ho na hodinkách JEŠTĚ
    //! NEPOTVRDIL — jinak `null`.
    //!
    //! ⚠️ ČISTÁ funkce (stejně jako `liveCode`): propadlý záznam tu ZÁMĚRNĚ
    //! nemaže, aby se dala volat i z dotazů typu `isPairing()` nebo z kreslení.
    //! Úklid dělá `tryPair`, které jediné ví, že se má rovnou párovat znovu.
    function pendingToken() as Lang.String or Null {
        var at = _num(K_PEND_AT);
        // ⛔ Záznam BEZ razítka se považuje za PROŠLÝ, ne za věčný. Stejná
        // úvaha jako u `pair_msgat` v `status()` (od 1.28.1 `GlucoBiteInfo.pairStatus()`): chybějící razítko je zbytek
        // po starší verzi widgetu a nesmí znamenat „platí navždy".
        if (at == null) { return null; }
        // ⚠️ Tvar je ZÁMĚRNĚ opsaný z `isBusy()`: brzký návrat na `null`
        // a TEPRVE PAK aritmetika. Napsané v jednom výrazu si typový kontroler
        // SDK `Number or Null` nemusí zúžit a shodí build.
        if ((Time.now().value() - at) >= PENDING_TTL_S) { return null; }
        return _str(K_PEND);
    }

    //! Čeká na hodinkách nepotvrzený token?
    //! ⛔ Dokud je to `true`, je widget NESPÁROVANÝ — `jwt_token` je prázdný.
    function hasPendingToken() as Lang.Boolean {
        return pendingToken() != null;
    }

    // ⭐ 1.28.1: `pendingHint()` → `GlucoBiteInfo.pendingHint()` (jen UI).

    //! Zahoď odložený token. Volá se po potvrzení, po odmítnutí i při úklidu
    //! prošlého záznamu.
    function dropPending() as Void {
        try {
            Application.Storage.deleteValue(K_PEND);
            Application.Storage.deleteValue(K_PEND_HINT);
            Application.Storage.deleteValue(K_PEND_AT);
        } catch (e) {}
    }

    // ⭐ `confirmPending()` („Ano" na hodinkách → `_activate`) a
    // `rejectPending()` („Ne") jsou od 2026-09-08 v `GlucoBitePairingFg`.
    // ⛔ Pozadí token jen ODKLÁDÁ (`_stashToken` níž); použít ho smí jen
    // stisk v otevřeném widgetu — proto ty dvě funkce v pozadí nemají co dělat.

    //! ⭐ BĚŽÍ PRÁVĚ PÁROVÁNÍ? Pozitivní detekce STAVU, ne příznaku selhání.
    //!
    //! Používá to `GlucoBiteWidgetApp._ensureTimerRegistered` jako polovinu
    //! podmínky „je co dělat?" a `GlucoBitePairPoll` k tomu, aby se tikání
    //! samo zastavilo, jakmile je hotovo.
    function isPairing() as Lang.Boolean {
        // ⭐ Čekání na potvrzení JE součást párování — jinak by se přestal
        // registrovat background timer a UI by tvrdilo, že se nic neděje.
        if (hasPendingToken()) { return true; }
        if (isBusy()) { return true; }
        // ⭐ 1.28.1: `hasPendingCode()` (kód v App Settings) smazáno — jeden
        // z pěti stavů, které 8. 9. 2026 uměly uvíznout (`onTemporalEvent`).
        if (needsPairing()) { return true; }
        var now = Time.now().value();
        return liveCode(now) != null;
    }

    //! Běží právě teď request na server?
    //!
    //! ⚠️ Zámek je ve `Storage`, takže platí NAPŘÍČ PROCESY — widget a
    //! background service jsou dva samostatné procesy se sdíleným úložištěm.
    //! Přesně proto tu je: bez něj by mohl widget párovat a background service
    //! ve stejnou chvíli posílat dávku, a Venu Sq 2 při dvou souběžných
    //! requestech umí odpojit BLE.
    function isBusy() as Lang.Boolean {
        var busy = _num(K_BUSY);
        if (busy == null) { return false; }
        return (Time.now().value() - busy) < BUSY_TIMEOUT_S;
    }

    //! Má se v tomhle cyklu vůbec sahat na párování? Ptá se `GlucoBiteBackground`.
    //!
    //! ⚠️ Odpověď „ano" NEZNAMENÁ, že request odejde — `tryPair` si ještě
    //! ohlídá zámek, cooldown a to, že z backgroundu se nový kód nevyžaduje.
    function shouldPair() as Lang.Boolean {
        // ⛔⛔ ČEKÁME NA POTVRZENÍ → NEPÁROVAT (P0 oprava 2026-08-27).
        //
        // 🪤 Bez téhle podmínky by to bylo takhle: `_stashToken` zahodí kód
        // z displeje (server ho spotřeboval), `hasToken()` je pořád `false`
        // → propadneme do větve 3 → `/pair-init` → nový kód na displeji →
        // a tak dokola každých pár sekund, dokud se nespálí rate limit
        // vydávání (6 / 10 min na IP). Uživatel by přitom nikdy nedostal
        // šanci potvrdit ten token, který už máme.
        //
        // ⚠️ Nespárovaný stav je tu ZÁMĚRNÝ a bezpečný: bez potvrzení se
        // žádná data neukazují ani neodesílají. `GlucoBiteBackground` v tomhle
        // cyklu neudělá nic (token je prázdný) a jen skončí.
        if (hasPendingToken()) { return false; }
        if (!hasToken()) { return true; }        // bez tokenu nic jiného nemá smysl
        return needsPairing();                   // token máme, ale server ho odmítl
    }

    // ⭐ 1.28.1: `rawCode`, `normalize`, `hasPendingCode`, `clearCodeField`
    // (čtení a úklid kódu z App Settings, `Application.Properties`) smazány
    // se starou cestou — viz hlavička modulu.

    // ═══ Hlavní rozhodování ══════════════════════════════════════════════════

    //! Udělej další krok párování, pokud je co dělat.
    //!
    //! `fromBackground` — `true` z `GlucoBiteBackground.onTemporalEvent`.
    //! Callback pak sám zavolá `Background.exit()`; volající to NESMÍ udělat
    //! za něj, jinak se služba ukončí dřív, než odpověď dorazí.
    //!
    //! Vrací `true`, jen když request OPRAVDU odešel.
    //!
    //! ═══ POŘADÍ VĚTVÍ — proč zrovna takhle ═══
    //!  1. **Platný kód na displeji → `/pair-poll`.** Nová cesta, když už běží,
    //!     má přednost: uživatel se právě dívá na kód a opisuje ho.
    //!  2. ~~**Kód v App Settings → staré `/pair`.**~~ Smazáno v 1.28.1.
    //!  3. **Jinak `/pair-init`** — rozjeď (nebo obnov) novou cestu.
    //!
    //! ⚠️ Krok 3 běží JEN V POPŘEDÍ. Kód, na který se nikdo nedívá, je
    //! k ničemu a jen by ujídal rate limit vydávání (6 / 10 min na IP).
    function tryPair(fromBackground as Lang.Boolean) as Lang.Boolean {
        // ⛔ Z GLANCE SE NEPÁRUJE. Viz `_fgAllowed` — glance nesmí na síť.
        if (!fromBackground && !_fgAllowed) { return false; }

        // ── Úklid po propadlém odloženém tokenu ──────────────────────────────
        // `pendingToken()` je ZÁMĚRNĚ čistá (viz její komentář), takže prošlý
        // záznam nikdo nemaže. Tohle je to jediné místo, které z toho umí
        // vyvodit důsledek: potvrzení nepřišlo včas → zahodit a párovat znovu.
        if (!hasPendingToken() && _str(K_PEND) != null) { dropPending(); }

        // ⛔ MÁME PŘÍSTUP → NENÍ CO DĚLAT (doplněno 2026-08-27).
        //
        // 🪤 Bez téhle podmínky propadly SPÁROVANÉ hodinky až do větve 3 a
        // **při každém otevření widgetu poslaly `/pair-init`**: uložil se
        // `pair_code`, `isPairing()` začalo vracet `true`, rozjel se sekundový
        // ticker a každých 10 s odešel `/pair-poll` na kód, který nikdo
        // nepotvrdí. Tedy: spálený rate limit vydávání (6 / 10 min na IP),
        // zbytečné BLE requesty a v diagnostice hláška „Ziskavam parovaci
        // kod...", i když je všechno v pořádku.
        //
        // ⚠️ `GlucoBiteBackground` se `shouldPair()` ptá SÁM (a bude se ptát
        // dál — je to jeho rozhodnutí, jestli má cyklus párovat MÍSTO dávky).
        // Tohle je druhá, vnitřní pojistka pro cestu z POPŘEDÍ
        // (`GlucoBiteWidgetView.onShow` a `GlucoBitePairPoll`), která se
        // neptala nikoho.
        if (!shouldPair()) { return false; }

        var now = Time.now().value();

        // ── Jednoprůchodový zámek ────────────────────────────────────────────
        // Glance, otevřený widget i background service můžou startovat téměř
        // současně. Dva paralelní requesty = riziko odpojení BLE na Venu Sq 2.
        var busy = _num(K_BUSY);
        if (busy != null && (now - busy) < BUSY_TIMEOUT_S) { return false; }

        // ── Cooldown ─────────────────────────────────────────────────────────
        // Drží ZÁROVEŇ kadenci dotazování (10 s) i pauzy po chybách. Jeden
        // klíč pro obojí schválně: obojí odpovídá na tutéž otázku „smím teď
        // na server?" a dva klíče by se dřív nebo později rozešly.
        var cool = _num(K_COOL);
        if (cool != null && now < cool) { return false; }

        // ⭐ 1.28.1: ⛔ žádné `_v1Only` (24 h „server novou cestu neumí")
        // ani větev 2 (App Settings → `/pair`) — smazány se starou cestou.

        // ── 1) Nová cesta už běží → doptej se ────────────────────────────────
        var live = liveCode(now);
        // ⚠️ Lokální NE-NULL kopie, ne jen `if (live != null)`. Typový
        // kontroler SDK si `String or Null` po porovnání nezúží a shodí
        // build na „Invalid 'Null' passed as parameter" — v tomhle projektu
        // už ověřená past.
        if (live instanceof Lang.String) {
            var pollCode = live as Lang.String;
            return _send(REQ_POLL, pollCode, fromBackground, now, "");
        }

        // ── 3) Vyžádej (nebo obnov) kód ──────────────────────────────────────
        // ⚠️ Sem se dostaneme i tehdy, když kód PROPADL — uživatel se nemá
        // starat o to, že mu vypršel kód, na který se právě dívá.
        if (_str(K_CODE) != null) { dropCode(); }

        if (fromBackground) {
            // ⛔ Nový kód z backgroundu NE: nikdo se na displej nedívá, kód
            // by propadl dřív, než ho někdo uvidí, a spálil by rate limit.
            return false;
        }
        return _send(REQ_INIT, "", fromBackground, now, "Ziskavam parovaci kod...");
    }

    // ⭐ 1.28.1: `tryLegacyNow` (po `onSettingsChanged`), `_v1Only` a
    // `_tryLegacy` SMAZÁNY. Podmínka z jejich komentáře „⛔ KDY SE SMÍ SMAZAT"
    // — (b) žádné hodinky v provozu s buildem starším než 2026-08-27 A server
    // s `/pair-init` + `/pair-poll` — je splněná (obě hodinky 1.27.0 z 27. 9.,
    // endpointy od backendu 1.5.0 z 27. 8. 2026). Rozbor: hlavička modulu
    // a `docs/tester1/zaznamy/W1281.md`.

    //! Společný start requestu — zámek, hláška, reference na instanci.
    function _send(kind as Lang.Number, code as Lang.String,
                   fromBackground as Lang.Boolean, now as Lang.Number,
                   msg as Lang.String) as Lang.Boolean {
        Application.Storage.setValue(K_BUSY, now);
        Application.Storage.setValue(K_BUSY_KIND, kind);
        if (!msg.equals("")) { _setMsg(msg, now); }

        var req = new GlucoBitePairRequest(kind, code, fromBackground);
        _req = req;
        return req.send();
    }


    // ═══ ⭐⭐ ODVOLÁNÍ TOKENU NA SERVERU (`/unpair`) ═════════════════════════
    // ⭐ `revokeToken()`, `_sendBusy()` a třída `GlucoBiteUnpairRequest` jsou
    // od 2026-09-08 v `GlucoBitePairingFg` (volá je jen `GlucoBiteDiag.unpair`).
    // Tady zůstává zápis výsledku (`_noteUnpair`) a jeho čtení v `_onUnpair`,
    // protože `handleResponse` je společný a běží i v pozadí.

    //! Zapiš, jak odvolání dopadlo. ⛔ Nikdy se z toho nedělá `pair_msg`.
    function _noteUnpair(rc as Lang.Number, now as Lang.Number) as Void {
        try {
            Application.Storage.setValue(K_UNPAIR_RC, rc);
            Application.Storage.setValue(K_UNPAIR_AT, now);
        } catch (e) {}
    }

    //! Odpověď na `/unpair`. ⛔ ZÁMĚRNĚ NEDĚLÁ NIC KROMĚ ZÁPISU.
    //!
    //! ⚠️ **401 JE ÚSPĚCH, NE CHYBA.** Endpoint je idempotentní tím, že druhé
    //! volání týmž tokenem už neprojde ověřením (token je odvolaný). Ať vrátí
    //! 200 nebo 401, na serveru po něm nezůstane nic platného.
    //!
    //! ⛔ ŽÁDNÝ COOLDOWN (`K_COOL`) a ŽÁDNÁ HLÁŠKA (`K_MSG`) — proto se sem
    //! ⛔ nesmí zavolat `_fail()`. Hned po odpárování se rozjíždí NOVÉ párování
    //! (`GlucoBiteWidgetView.unpairNow` → `GlucoBitePairPoll.start`) a cooldown
    //! po neúspěšném odvolání by mu na dvě minuty zavřel cestu k novému kódu —
    //! tedy trest za něco, co s párováním vůbec nesouvisí.
    function _onUnpair(responseCode as Lang.Number, now as Lang.Number) as Void {
        _noteUnpair(responseCode, now);
    }

    //! Request se vůbec nepodařilo odeslat (výjimka z `makeWebRequest`).
    //!
    //! ⚠️ `Storage` je v `try` (sjednoceno 2026-08-27). Tohle je jediné místo
    //! v souboru, které se volá Z CATCH BLOKU (`GlucoBitePairRequest.send`,
    //! `GlucoBiteUnpairRequest.send`) — když by tady vyletěla druhá výjimka,
    //! ⛔ neuvolnil by se zámek `pair_busy` a párování by stálo až do vypršení
    //! `BUSY_TIMEOUT_S`.
    //!
    //! ⚠️ ODPÁROVÁNÍ MÁ VLASTNÍ VĚTEV (2026-08-27). Cooldown ani hláška
    //! „Nepodarilo se spojit" k němu nepatří — důvody jsou u `_onUnpair`.
    //! Druh se čte ze `Storage` (⛔ PŘED smazáním), protože `abort()` volají
    //! oba typy requestů a parametr by musely dodat obě cesty.
    function abort() as Void {
        var now = Time.now().value();
        var kind = _num(K_BUSY_KIND);
        // ⚠️ Lokální BOOLEAN, ne `kind == REQ_UNPAIR` roztroušené po funkci:
        // porovnání `Number or Null` s `Number` si typový kontroler SDK nemusí
        // zúžit. Tvar `(x != null) && (x == KONSTANTA)` je v tomhle souboru
        // ověřený (`status()`, od 1.28.1 `GlucoBiteInfo.pairStatus()`).
        var unpairing = (kind != null) && (kind == REQ_UNPAIR);
        try {
            Application.Storage.deleteValue(K_BUSY);
            Application.Storage.deleteValue(K_BUSY_KIND);
            if (unpairing) {
                _noteUnpair(RC_THROWN, now);
            } else {
                Application.Storage.setValue(K_COOL, now + COOL_NET_S);
            }
        } catch (e) {}
        if (!unpairing) {
            _setMsg("Nepodarilo se spojit. Zkusim to znovu.", now);
        }
        _req = null;
    }

    // ═══ Zpracování odpovědí ═════════════════════════════════════════════════

    //! ⛔ Do `pair_msg` jde vždy DŮVOD, nikdy kód a nikdy holý HTTP kód —
    //! 25. 8. 2026 widget hlásil jen „Chyba: 401" a nikdo nepoznal, co s tím.
    function handleResponse(kind as Lang.Number, responseCode as Lang.Number,
                            data) as Void {
        var now = Time.now().value();
        Application.Storage.deleteValue(K_BUSY);
        Application.Storage.deleteValue(K_BUSY_KIND);
        _req = null;

        if (kind == REQ_INIT) {
            _onInit(responseCode, data, now);
            return;
        }
        if (kind == REQ_POLL) {
            _onPoll(responseCode, data, now);
            return;
        }
        if (kind == REQ_UNPAIR) {
            // ⛔ Nepředává se `data` — odpověď `/unpair` (`{"status":
            // "unpaired", "revoked": …}`) hodinky k ničemu nepotřebují.
            // Zajímá je jedině, jestli se to povedlo, a to je v kódu.
            _onUnpair(responseCode, now);
        }
        // ⭐ 1.28.1: `_onLegacy` (odpověď starého `/pair`) smazáno. Jiný druh
        // requestu nevzniká; kdyby přišel, ⛔ nic se nezapíše (zámek je pryč výš).
    }

    //! `/pair-init` — dostali jsme kód na displej?
    function _onInit(responseCode as Lang.Number, data, now as Lang.Number) as Void {
        if (responseCode == 200 && data instanceof Lang.Dictionary) {
            var code = data["code"];
            if (code instanceof Lang.String && !code.equals("")) {
                Application.Storage.setValue(K_CODE, code);
                Application.Storage.setValue(K_CODE_EXP, now + _ttl(data));
                // Kód je na displeji → stará hláška už jen mate.
                Application.Storage.deleteValue(K_MSG);
                Application.Storage.deleteValue(K_MSG_AT);
                // První dotaz až za interval — uživatel potřebuje čas kód opsat
                // a hned po vydání stejně nemůže být potvrzený.
                Application.Storage.setValue(K_COOL, now + POLL_INTERVAL_S);
                return;
            }
            // 200 bez kódu = pokažená odpověď.
            _fail("Server poslal necekanou odpoved.", now, COOL_NET_S);
            return;
        }

        // ⭐ 1.28.1: 404 už ⛔ nepřepíná na starou cestu (`K_V1`) — hlášku
        // dá `_netText` níž, cooldown jako u síťové chyby.

        if (responseCode == 429) {
            _fail("Prilis mnoho pokusu, zkusim to za chvili.",
                now, COOL_RATE_INIT_S);
            return;
        }

        _fail(_netText(responseCode), now, COOL_NET_S);
    }

    //! `/pair-poll` — potvrdil už uživatel kód v appce?
    function _onPoll(responseCode as Lang.Number, data, now as Lang.Number) as Void {
        if (responseCode == 200 && data instanceof Lang.Dictionary) {
            var token = data["device_token"];
            if (token instanceof Lang.String && !token.equals("")) {
                // ⛔⛔ NE `jwt_token`. Token se jen ODLOŽÍ a čeká na „Ano"
                // zmáčknuté na hodinkách — viz železná pravidla nahoře.
                _stashToken(token, data, now);
                return;
            }
            _fail("Server poslal necekanou odpoved.", now, COOL_NET_S);
            return;
        }

        if (responseCode == 202) {
            // ⭐ NORMÁLNÍ STAV, ⛔ NE CHYBA: uživatel kód ještě neopsal.
            // Žádná hláška — na displeji svítí kód a odpočet, což je přesně
            // ta správná informace. Jen se posune kadence.
            Application.Storage.setValue(K_COOL, now + POLL_INTERVAL_S);
            return;
        }

        if (responseCode == 400) {
            // ⚠️ Server VĚDOMĚ nerozlišuje „neexistuje / prošlý / už vyzvednutý /
            // patří jinému zařízení" (kontrakt 2b-3) — ať se nedá zjišťovat,
            // který kód existuje. Ať je důvod kterýkoli, tenhle kód už neprojde.
            dropCode();
            _fail("Kod uz neplati. Za chvili ukazu novy.",
                now, COOL_POLL_BAD_S);
            return;
        }

        // ⭐ 1.28.1: 404 → `_netText` níž (⛔ žádné `K_V1`). Kód se ⛔ nezahazuje:
        // propadne sám (`pair_code_exp`) a pak si popředí vyžádá nový.

        if (responseCode == 429) {
            // ⚠️ Kód nechat! Pořád může platit — jen jsme se ptali moc často.
            _fail("Prilis mnoho dotazu, zkusim to za chvili.",
                now, COOL_RATE_POLL_S);
            return;
        }

        _fail(_netText(responseCode), now, COOL_NET_S);
    }

    // ⭐ 1.28.1: `_onLegacy` (staré `/pair`) smazáno — viz hlavička modulu.

    //! Platnost kódu z odpovědi, uvedená do rozumných mezí.
    function _ttl(d as Lang.Dictionary) as Lang.Number {
        var v = d["expires_in_seconds"];
        var ttl = TTL_DEFAULT_S;
        if (v instanceof Lang.Number) {
            ttl = v;
        } else if (v instanceof Lang.Float) {
            ttl = v.toNumber();
        }
        if (ttl < TTL_MIN_S) { ttl = TTL_MIN_S; }
        if (ttl > TTL_MAX_S) { ttl = TTL_MAX_S; }
        return ttl;
    }

    //! ⭐⭐ SERVER TOKEN VYDAL — ODLOŽ HO A ČEKEJ NA POTVRZENÍ NA HODINKÁCH.
    //!
    //! ⛔ TAHLE FUNKCE SE `jwt_token` ANI NEDOTKNE. Widget zůstává nespárovaný
    //! (žádná data se neukazují ani neodesílají), dokud uživatel nezmáčkne
    //! „Ano" na displeji — viz `confirmPending`.
    //!
    //! ⛔ VOLÁ SE I Z BACKGROUND SERVICE, kde `WatchUi.Confirmation` neexistuje
    //! (a `GlucoBitePairing` proto nesmí `WatchUi` ani importovat). Proto se
    //! token ukládá do `Storage` a dialog si vyžádá až `GlucoBiteWidgetView
    //! .onShow()` při nejbližším otevření widgetu.
    //!
    //! ⚠️ Pořadí je záměrné: nejdřív token (aby se neztratil), pak hint,
    //! razítko a teprve nakonec úklid kódu.
    function _stashToken(token as Lang.String, d as Lang.Dictionary,
                         now as Lang.Number) as Void {
        Application.Storage.setValue(K_PEND, token);

        // `user_hint` je maskovaný e-mail („l***@…"). ⭐ TADY UŽ TO NENÍ JEN
        // OZDOBA: je to jediná informace, podle které uživatel pozná, že se
        // hodinky chystají spárovat s CIZÍM účtem. Když nedorazí, UI musí
        // ukázat varování — proto se klíč mimo `try` maže, ne nechává viset
        // po předchozím pokusu.
        var hint = d["user_hint"];
        if (hint instanceof Lang.String && !hint.equals("")) {
            Application.Storage.setValue(K_PEND_HINT, hint);
        } else {
            Application.Storage.deleteValue(K_PEND_HINT);
        }
        Application.Storage.setValue(K_PEND_AT, now);

        // Kód už server JEDNORÁZOVĚ spotřeboval — na displeji nemá co dělat.
        // (1.28.1: `clearCodeField()` pro App Settings smazáno se starou cestou.)
        dropCode();

        // ⚠️ Cooldown pryč: až uživatel odpoví, má se `tryPair` rozjet hned
        // (buď párovat znovu po „Ne", nebo nedělat nic po „Ano").
        try { Application.Storage.deleteValue(K_COOL); } catch (e) {}

        // ⭐ POJISTKA HLÁSÍ STAV, NE PŘÍZNAK SELHÁNÍ: bez tohohle by widget
        // po background cyklu mlčel a vypadal jako rozbitý.
        _setMsg("Cekam na potvrzeni - otevrete widget.", now);
    }


    // ⭐ `_activate()` (úspěch: zápis `jwt_token`, úklid po starém účtu) je od
    // 2026-09-08 v `GlucoBitePairingFg` — ⛔ volá ho VÝHRADNĚ `confirmPending`,
    // tedy stisk „Ano" v otevřeném widgetu. ⛔ Z pozadí se ⛔ NIKDY nevolá:
    // pozadí končí u `_stashToken` (odložený token čeká na potvrzení).

    //! Neúspěch: cooldown + DŮVOD pro UI.
    //! ⭐ 1.28.1: bez parametru `dropLegacy` (App Settings) a bez větve
    //! `coolSeconds == 0` → `deleteValue(K_COOL)` — tu volala jen stará cesta
    //! (400 na `/pair`); všichni zbylí volající předávají kladný cooldown.
    function _fail(msg as Lang.String, now as Lang.Number,
                   coolSeconds as Lang.Number) as Void {
        Application.Storage.setValue(K_COOL, now + coolSeconds);
        _setMsg(msg, now);
    }

    //! Lidský popis síťové/serverové chyby. Záporné kódy jsou z Connect IQ,
    //! ne z HTTP.
    function _netText(code as Lang.Number) as Lang.String {
        if (code == -104) { return "Neni spojeni s telefonem."; }
        if (code == -300) { return "Telefon nema internet."; }
        // ⭐ 1.28.1: dřív vlastní větve v `_onInit`/`_onPoll` (+ přepnutí na
        // starou cestu); text zůstává, ať je chybné nasazení serveru poznat.
        // H-K10 (17. 11. 2026, VM): 404 vraci i spatna adresa serveru (preklep,
        // jiny server), nejen stary backend bez parovani => text ukaze obe moznosti.
        if (code == 404) { return "Zkontroluj adresu serveru, nebo server neumi parovani."; }
        if (code >= 500) { return "Server ma problem, zkusim to znovu."; }
        if (code < 0) { return "Spojeni selhalo, zkusim to znovu."; }
        return "Parovani se nepovedlo, zkusim to znovu.";
    }

    // ═══ Identita hodinek ════════════════════════════════════════════════════

    //! Prefix identifikátoru. ⚠️ Zůstává „ciq-" i po přechodu na náhodu —
    //! server podle něj nic nerozhoduje, ale v logu a v dashboardu se podle
    //! něj pozná, že jde o hodinky, a starší ID mají týž tvar.
    const ID_PREFIX = "ciq-";

    //! Abeceda pro zápis náhodných kusů (base36, malá písmena).
    //! ⛔ Nemíchat s `A_LOWER`/`A_UPPER` — ty jsou na NORMALIZACI KÓDU a mají
    //! jiný účel; sloučením by se jedna změna rozbila druhá.
    const ID_ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyz";

    //! Kolik náhodných kusů a kolik znaků na kus.
    //!
    //! POČÍTÁNO, NE ODHADNUTO:
    //!   * `Math.rand()` vrací NEZÁPORNÝ `Number` → bereme 31 bitů na kus,
    //!   * 36^6 = 2 176 782 336 > 2^31 → **6 znaků pojme celý jeden kus**,
    //!   * 5 kusů = **155 bitů** (kontrakt slibuje 64+; s rezervou).
    //!
    //! ⛔ DÉLKA: `4 + 5*6 = 34` znaků. Server má `device_id VARCHAR(64)`
    //! (`backend/models/garmin_pair_code.py`, `garmin_activity.py`,
    //! `garmin_ciq_sample.py`, `device_token.py`) — ⚠️ kdo tyhle konstanty
    //! zvedne, musí přepočítat, že se do 64 pořád vejdeme (delší ID by se
    //! v DB useklo nebo insert spadl a hodinky by se nespárovaly).
    const ID_CHUNKS = 5;
    const ID_CHUNK_LEN = 6;

    //! Identifikátor INSTALACE. ⛔ ZÁMĚRNĚ NE sériové číslo hodinek — to je
    //! identifikátor zařízení, na server nepatří (kontrakt, sekce 2) a hlavně
    //! by šel spárovat napříč aplikacemi. Tohle je **náhodné ID jen pro nás**.
    //!
    //! ⚠️ JEDNO MÍSTO PRAVDY: `GlucoBiteBackground._deviceId()` volá tuhle
    //! funkci. Kdyby si každá cesta generovala vlastní, server by po spárování
    //! viděl dvoje „hodinky" a kurzory by se rozešly.
    //!
    //! ⛔⛔ EXISTUJÍCÍ ID SE NIKDY NEPŘEGENEROVÁVÁ — a to ani „při upgradu",
    //! ani „když nemá nový tvar". Nové ID se vyrábí **výhradně tehdy, když ve
    //! `Storage` žádné není.** Kdyby se hodinkám ID pod rukama změnilo:
    //!   * server by je považoval za JINÉ zařízení,
    //!   * `/pair-poll` by na kód vydaný pod starým ID vrátil `400` (kontrakt
    //!     2b: „patří jinému `device_id`") → **odpárování**,
    //!   * kurzory a fronta v `GlucoBiteQueue` by se rozešly s tím, co už
    //!     server pod starým ID přijal → **ztráta dat ve frontě**.
    //! Starý tvar („ciq-" + čas) je tedy PLATNÝ NAVĚKY. Migrace neexistuje
    //! a nemá existovat; odpárování (`GlucoBiteDiag.unpair`) je jediné místo,
    //! kde ID legálně mizí, a tam si to uživatel výslovně odklikl.
    //!
    //! ═══ ZMĚNA 2026-08-27: skutečná náhoda ═══
    //! Do 27. 8. byla hodnota „ciq-" + **čas prvního spuštění**, tedy
    //! uhodnutelná (kdo zná přibližný den instalace, projde pár tisíc hodnot).
    //! Obrana `/pair-poll` na serveru přitom stojí na tom, že `device_id`
    //! nepředvídatelné JE (kontrakt 2b, komentář u `garmin_pair_poll_rate_limit`)
    //! — útočník musí trefit kód **i** zařízení. Skutečnost tedy neodpovídala
    //! předpokladu, na kterém stálo zabezpečení. Nově: `ID_CHUNKS` × 31 bitů
    //! z `Math.rand()`, seedované z několika zdrojů (viz `_seedRandom`).
    //! ⚠️ Týká se to jen NOVÝCH instalací — hodinky se starým ID si ho nechají
    //! (viz odstavec výš). To je vědomý kompromis: rozvázat párování kvůli
    //! entropii by bylo horší než ta entropie sama.
    function deviceId() as Lang.String {
        var id = null;
        try { id = Application.Storage.getValue("device_id"); } catch (e) {}
        // ⛔ TADY se rozhoduje o zpětné kompatibilitě. Cokoli neprázdného ve
        // `Storage` má přednost před generováním, bez ohledu na tvar.
        if (id instanceof Lang.String && !id.equals("")) { return id; }
        var generated = _newDeviceId();
        try { Application.Storage.setValue("device_id", generated); } catch (e) {}
        return generated;
    }

    //! Vyrobí NOVÉ náhodné ID instalace. ⛔ Volat jen z `deviceId()`, a jen
    //! když ve `Storage` nic není.
    function _newDeviceId() as Lang.String {
        _seedRandom();
        var out = ID_PREFIX;
        for (var i = 0; i < ID_CHUNKS; i += 1) {
            // ⚠️ XOR s čerstvou entropií je POJISTKA, ne hlavní zdroj: kdyby se
            // `Math.rand()` na nějakém firmwaru chovalo degenerovaně (vracelo
            // pořád totéž), je výsledek pořád aspoň tak dobrý jako starý tvar
            // „ciq-" + čas — a `System.getTimer()` se mezi kusy typicky posune.
            var chunk = (_rand31() ^ _entropy()) & 0x7FFFFFFF;
            out = out + _base36(chunk, ID_CHUNK_LEN);
        }
        return out;
    }

    //! ⭐ SEED. `Math.rand()` je podle dokumentace **pseudonáhodné a seeduje se
    //! výhradně přes `Math.srand()`** — bez seedu se sekvence po restartu
    //! opakuje. Kdyby se ale seedovalo JEN časem, vrátili bychom se přesně
    //! k původnímu problému jinou cestou (čas instalace → celé ID).
    //! Proto se míchá:
    //!   * `Time.now().value()` — unix čas (hrubý, uhodnutelný),
    //!   * `System.getTimer()` — **milisekundy od zapnutí hodinek**; útočník
    //!     musí uhodnout, jak dlouho byly hodinky vzhůru, s přesností na ms,
    //!   * `freeMemory` / `usedMemory` — stav haldy v ten okamžik.
    //! ⚠️ Ani jedno není kryptografický zdroj a netváříme se tak: jistota stojí
    //! na tom, že `Math.rand()` po zaseedování dá `ID_CHUNKS` nezávislých kusů.
    //! Seed jen zaručuje, že dvoje hodinky nedostanou tutéž sekvenci.
    function _seedRandom() as Void {
        try { Math.srand(_entropy()); } catch (e) {}
    }

    //! Nasbíraná entropie prostředí jako jedno nezáporné číslo.
    //!
    //! ⚠️ Každý zdroj má VLASTNÍ `try` — kdyby jeden na nějakém firmwaru
    //! vyhodil výjimku, nesmí sebrat i ty ostatní. Bez toho by jediná chyba
    //! srazila seed zpátky na holý čas.
    //!
    //! ⚠️ Typy jsou podle API docs nenullové (`System.getTimer() as Number`,
    //! `Stats.freeMemory` / `usedMemory as Number`), takže se tu ZÁMĚRNĚ
    //! netestuje `instanceof` — na rozdíl od hodnot ze `Storage`, které
    //! opravdu můžou chybět nebo mít jiný typ.
    function _entropy() as Lang.Number {
        var e = 0;
        try { e = Time.now().value(); } catch (ex) {}
        try {
            var t = System.getTimer();
            e = e ^ (t << 7) ^ (t >> 5);
        } catch (ex) {}
        try {
            var st = System.getSystemStats();
            e = e ^ (st.freeMemory << 3) ^ st.usedMemory;
        } catch (ex) {}
        return e & 0x7FFFFFFF;
    }

    //! Jeden náhodný kus, 31 bitů, vždy NEZÁPORNÝ.
    //! ⚠️ Maskuje se `& 0x7FFFFFFF`, ne `-v`: `-(-2147483648)` ve 32bitovém
    //! `Number` přeteče. (Dokumentace sice slibuje nezáporný výsledek, ale
    //! maska nic nestojí a zaručuje ho i kdyby ne.)
    function _rand31() as Lang.Number {
        var v = 0;
        try { v = Math.rand(); } catch (e) { return 0; }
        return v & 0x7FFFFFFF;
    }

    //! Zapiš nezáporné číslo jako `len` znaků z `ID_ALPHABET`.
    //!
    //! ⚠️ Znaky jdou od NEJNIŽŠÍ číslice — je to ZÁMĚR, ne chyba: výsledek je
    //! identifikátor, ne číslo, takže na pořadí nezáleží a tenhle směr se dá
    //! psát vzorem `out = out + ch`, který je v tomhle souboru už ověřený
    //! (`normalize()`). Obrácené pořadí by znamenalo `ch + out`, kde `ch` je
    //! `String or Null` na LEVÉ straně — přesně ta past, na kterou typový
    //! kontroler SDK padá.
    function _base36(value as Lang.Number, len as Lang.Number) as Lang.String {
        var n = value & 0x7FFFFFFF;
        var out = "";
        for (var i = 0; i < len; i += 1) {
            var d = n % 36;
            var ch = ID_ALPHABET.substring(d, d + 1);
            if (ch != null) { out = out + ch; }
            n = n / 36;   // ⚠️ celočíselné dělení (`Number` / `Number`)
        }
        return out;
    }

    //! Model hodinek pro server. ⚠️ Connect IQ NEVYSTAVUJE marketingové jméno
    //! („venusq2"); nejblíž je `partNumber` (např. „006-B4115-00"), což je
    //! identifikátor MODELU, ne kusu — na server smí.
    //!
    //! ⚠️ NOVÁ CESTA HO POTŘEBUJE VÍC NEŽ STARÁ: appka ho uživateli UKÁŽE
    //! („Spárovat s 006-B4115-00?") a je to hlavní obrana proti kódu, který
    //! oběti podstrčí útočník ze svých hodinek. Server ho bere jako volný text.
    //!
    //! ⚠️ UPŘESNĚNO 2026-08-27: chrání to **jen jeden ze dvou směrů**. Opačný
    //! směr (útočník opíše kód z CIZÍHO displeje ve SVÉ appce) tímhle ošetřený
    //! NENÍ — dialog v appce odklikne útočník. Ten řeší potvrzení účtu
    //! na hodinkách (`confirmPending`).
    function deviceModel() as Lang.String {
        try {
            var s = System.getDeviceSettings();
            if (s != null) {
                var pn = s.partNumber;
                if (pn instanceof Lang.String && !pn.equals("")) { return pn; }
            }
        } catch (e) {}
        return "unknown";
    }

    // ═══ Callback do popředí ═════════════════════════════════════════════════

    //! Popředí si tímhle řekne o překreslení, až párování doběhne.
    //! ⛔ Background ho NENASTAVUJE — tam žádné UI není.
    function setDoneCallback(cb) as Void {
        _done = cb;
    }

    function notifyDone() as Void {
        var cb = _done;
        if (cb == null) { return; }
        try { cb.invoke(); } catch (e) {}
    }

    // ═══ Stav pro UI ═════════════════════════════════════════════════════════
    // ⭐ 1.28.1: `status()` a `pendingHint()` se přestěhovaly DOSLOVA do
    // `GlucoBiteInfo.pairStatus()` / `.pendingHint()` (`(:glance)`): volá je
    // jen glance karta, otevřený widget a diagnostika — ⛔ nikdy pozadí.
    // V 32 kB pozadí stály ~330 B kódu (vzor 1.24.0). Klíč `"hasCode"` (App
    // Settings) při tom zmizel se starou cestou.

    // ── Vnitřní pomůcky ──────────────────────────────────────────────────────
    // Všechno ze Storage může chybět i mít jiný typ (čerstvá instalace,
    // starší verze widgetu). Proto všude typová kontrola.

    //! ⚠️ Zápis se přeskočí, když tam TÁŽ hláška už je a ještě neprošla.
    //! Bez toho by se u trvalé chyby zapisovalo do Storage při každém tiknutí
    //! odpočtu a každých 5 minut z backgroundu — zbytečné opotřebení paměti
    //! za nulový přínos.
    function _setMsg(msg as Lang.String, now as Lang.Number) as Void {
        try {
            var old = _str(K_MSG);
            var oldAt = _num(K_MSG_AT);
            if (old != null && old.equals(msg)
                    && oldAt != null && (now - oldAt) < MSG_TTL_S) {
                return;
            }
            Application.Storage.setValue(K_MSG, msg);
            Application.Storage.setValue(K_MSG_AT, now);
        } catch (e) {}
    }

    function _num(key as Lang.String) as Lang.Number or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.Number) { return v; }
        return null;
    }

    function _str(key as Lang.String) as Lang.String or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.String && !v.equals("")) { return v; }
        return null;
    }
}

//! Jeden request párování — `/pair-init` nebo `/pair-poll` (staré `/pair` do 1.28.0).
//!
//! ⚠️ Proč třída a ne funkce v modulu: `makeWebRequest` chce `Lang.Method`
//! jako callback. Vzor `method(:onResponse)` uvnitř TŘÍDY je v tomhle projektu
//! ověřený (`GlucoBiteBackground.onBatchReceive`), u modulů jistý není.
//!
//! ⚠️ Druh requestu si neseme s sebou (`_kind`): `Communications` v callbacku
//! neřekne, na co odpovídá, a 202 znamená u `/pair-poll` „čekej dál", zatímco
//! u ostatních cest by to byla nesmyslná odpověď.
//!
//! ⛔ Instance se drží v `GlucoBitePairing._req`, dokud odpověď nedorazí.
(:background)
class GlucoBitePairRequest {

    private var _kind as Lang.Number;
    private var _code as Lang.String;
    private var _fromBackground as Lang.Boolean;

    function initialize(kind as Lang.Number, code as Lang.String,
                        fromBackground as Lang.Boolean) {
        _kind = kind;
        _code = code;
        _fromBackground = fromBackground;
    }

    //! ⚠️ Bez `Authorization` — oba endpointy párování běží BEZ
    //! autentizace. Autentizací je sám kód (a u `/pair-poll` navíc `device_id`).
    function send() as Lang.Boolean {
        // ⭐ 1.28.1: jen dva druhy (INIT, POLL) — výchozí tělo pro starou cestu
        // `/pair` (`code` + `device_id` + `device_model`) smazáno. Tělo se
        // skládá z jednoho základu; ⚠️ vzor `body["x"] = …` je ověřený
        // v `GlucoBiteBackground._sendBatch` (`body["activities"]`).
        var body = { "device_id" => GlucoBitePairing.deviceId() };
        var url = GlucoBitePairing.URL_POLL;
        if (_kind == GlucoBitePairing.REQ_INIT) {
            url = GlucoBitePairing.URL_INIT;
            // ⛔ Bez `code` — o kód právě žádáme. Server ho v těle nečeká.
            body["device_model"] = GlucoBitePairing.deviceModel();
        } else {
            // `/pair-poll`: ⛔ bez `device_model` — server ho tu nečeká a přes
            // BLE se platí za každý bajt. Model si pamatuje z `/pair-init`.
            body["code"] = _code;
        }

        try {
            Communications.makeWebRequest(
                url,
                body,
                {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    :headers => {
                        "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON
                    },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onResponse)
            );
            return true;
        } catch (ex) {
            // ⛔⛔ TADY SE `Background.exit()` NEVOLÁ (oprava 2026-08-27).
            //
            // 🪤 Do téhle chvíle tu bylo `if (_fromBackground) { Background
            // .exit(null); }`. Jenže `send()` vrací `false` a
            // `GlucoBiteBackground.onTemporalEvent` z toho čte „párování
            // neběží" → **pokračuje v cyklu a ukončí ho podruhé**. Dvojí
            // `Background.exit()` za jedno probuzení Garmin trestá ukončením
            // služby, takže by přestal chodit i sběr dat.
            //
            // ⚠️ Žádný request neodešel → nic se nečeká. Cyklus doběhne
            // normálně (dávka, `/current`) a skončí právě jednou.
            GlucoBitePairing.abort();
            return false;
        }
    }

    //! ⚠️ Typ `data` je vypsaný STEJNĚ jako u `GlucoBiteBackground.onBatchReceive`
    //! — tenhle tvar SDK v projektu ověřeně přijímá. Není to metoda přepisovaná
    //! ze základní třídy, takže anotace tady nevadí.
    function onResponse(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        try {
            GlucoBitePairing.handleResponse(_kind, responseCode, data);
        } catch (e) {
            // Ani pokažená odpověď nesmí shodit background service.
        }
        if (_fromBackground) {
            // ⚠️ TEPRVE TEĎ. Kdyby `Background.exit()` zavolal volající hned
            // po `send()`, služba by skončila dřív, než odpověď dorazí, a
            // párování by se nikdy nedokončilo.
            try { Background.exit(null); } catch (e) {}
        } else {
            GlucoBitePairing.notifyDone();
        }
    }
}

