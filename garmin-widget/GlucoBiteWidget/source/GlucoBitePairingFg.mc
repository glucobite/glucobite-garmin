import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;

//! Párování — část, kterou používá JEN OTEVŘENÝ WIDGET: potvrzení / odmítnutí
//! účtu na hodinkách, aktivace tokenu, odvolání tokenu na serveru a čítač
//! generace spárování. ⛔ Pozadí ani glance karta tohle nevolají.
//!
//! ═══ ⭐⭐ PROČ TENHLE SOUBOR EXISTUJE — PAMĚŤOVÁ DIETA POZADÍ (2026-09-08) ═══
//!
//! 🔴 CO SE OPRAVUJE. Pozadí má 32 kB a nahrává se do něj `AppBase` + všechno
//! `(:background)`. `GlucoBitePairing` je `(:background)` CELÝ (~7 kB kódu,
//! největší modul pozadí), ⭐ ale pozadí z něj potřebuje jen polling
//! (`tryPair(true)` → `_send` → `_onInit/_onPoll/_onLegacy` → `_stashToken`).
//! Potvrzení účtu, aktivace tokenu i odpárování jdou VÝHRADNĚ ze stisku
//! tlačítka v otevřeném widgetu (`GlucoBitePairConfirmDelegate`,
//! `GlucoBiteDiag.unpair`) — a přesto ležely v rozpočtu pozadí
//! (~1,2 kB kódu + hlášky). Glance to nese taky: glance rozsah = pozadí + glance.
//!
//! ⭐ ŘEŠENÍ: stejné pravidlo jako `GlucoBiteCurrent` → `GlucoBiteInfo`
//! v 1.23.0 — dělit podle toho, KDO volá. Kód přenesen DOSLOVA; jen odkazy
//! na to, co zůstalo v `GlucoBitePairing` (klíče, konstanty, `_setMsg`,
//! `dropCode`, `pendingToken`…), dostaly plné jméno modulu.
//!
//! ⛔⛔ ANOTACE: ŽÁDNÁ — ZÁMĚRNĚ. `(:background)` by všechno vrátilo do
//! 32 kB pozadí, `(:glance)` do glance rozpočtu.
//!
//! ⛔⛔ HRANICE, KTERÁ SE NESMÍ POSUNOUT:
//!   * ⛔ `(:background)` ani `(:glance)` kód ⛔ NIKDY nevolá
//!     `GlucoBitePairingFg.*` ani `new GlucoBiteUnpairRequest`. V těch
//!     procesech symbol ⛔ neexistuje → runtime pád „Symbol Not Found",
//!     ⛔ NE chyba překladu. Zvlášť ⛔ `_activate` se z pozadí volat NESMÍ —
//!     token se v pozadí jen ODLOŽÍ (`_stashToken`), použije ho až stisk
//!     „Ano" na hodinkách (`confirmPending`).
//!   * ⭐ Opačný směr je v pořádku: tenhle modul volá `GlucoBitePairing`
//!     kdykoli — `(:background)` kód je v plné aplikaci vždycky.
//!
//! ⚠️ VÝJIMKA Z KONVENCE PODTRŽÍTEK. Odsud se volá `GlucoBitePairing._str`,
//! `._num`, `._setMsg`, `._noteUnpair` a zapisuje `._req`. Je to TENTÝŽ modul
//! rozdělený do dvou souborů podle scope, ⛔ ne cizí modul sahající dovnitř.
//! Kopírovat `_setMsg` (má pravidlo proti opakovanému zápisu téže hlášky)
//! by znamenalo dvě verze jednoho pravidla. ⛔ Nepřidávat další taková místa
//! bez důvodu.
module GlucoBitePairingFg {

    // ⭐ Generace spárování: registr, důvod a klíč `K_GEN` zůstávají
    // v `GlucoBitePairing` (čte ho i `GlucoBiteCurrent.genOk` v pozadí).
    // Tady je jen ZVEDNUTÍ — volá ho `_activate` a `GlucoBiteDiag.unpair`.
    //! Zvedni generaci. ⛔ Volat jako PRVNÍ krok každé změny identity, ⛔ ne
    //! poslední — mezi úklidem a bumpem by mohla dosednout stará odpověď.
    function bumpGeneration() as Void {
        try {
            var v = Application.Storage.getValue(GlucoBitePairing.K_GEN);
            var n = (v instanceof Lang.Number) ? (v as Lang.Number) : 0;
            Application.Storage.setValue(GlucoBitePairing.K_GEN, n + 1);
        } catch (e) {}
    }

    //! ⭐ UŽIVATEL ŘEKL „ANO" NA HODINKÁCH → teprve teď se token použije.
    //!
    //! ⛔ Volat VÝHRADNĚ z `GlucoBitePairConfirmDelegate.onResponse` po
    //! `WatchUi.CONFIRM_YES`. Žádná jiná cesta do `jwt_token` neexistuje.
    //!
    //! Vrací `true`, když se opravdu spárovalo.
    function confirmPending() as Lang.Boolean {
        var token = GlucoBitePairing.pendingToken();
        // ⚠️ Lokální NE-NULL kopie, ne jen `if (token != null)` — typový
        // kontroler SDK si `String or Null` po porovnání nezúží a shodí build
        // na „Invalid 'Null' passed as parameter" (v projektu ověřená past).
        if (!(token instanceof Lang.String)) {
            // Mezitím propadl. Úklid a zpátky na začátek — ⛔ nic se nepoužije.
            GlucoBitePairing.dropPending();
            return false;
        }
        var hint = GlucoBitePairing._str(GlucoBitePairing.K_PEND_HINT);
        var now = Time.now().value();
        // ⛔ Pořadí: NEJDŘÍV aktivace, pak úklid. Kdyby se `dropPending`
        // provedl dřív a aktivace spadla, uživatel by přišel o token i o kód.
        _activate(token as Lang.String, hint, now);
        GlucoBitePairing.dropPending();
        return true;
    }

    //! ⭐ UŽIVATEL ŘEKL „NE" (nebo dialog skončil jinak než výslovným ANO).
    //!
    //! Zahodí token I KÓD a vrátí widget do NESPÁROVANÉHO stavu.
    //! ⛔ Nezkouší se to dokola s týmž tokenem — ten je nadobro pryč. Nový kód
    //! si `tryPair` vyžádá sám (větev 3), takže legitimní párování jde znovu.
    //! ⚠️ Token zůstává platný na SERVERU (365 dní) — `/garmin-ciq/unpair`
    //! se tu ZÁMĚRNĚ nevolá, na rozdíl od `GlucoBiteDiag.unpair()`.
    //! ⭐ PROČ TEN ROZDÍL: odložený token **nikdy nikde nebyl** než v tomhle
    //! `Storage` (server ho vydal přímo těmhle hodinkám a ony ho nepoužily),
    //! takže po `dropPending()` ho nedrží ani útočník — je to mrtvý zápis
    //! v databázi, ne živý přístup. U `unpair()` je to jinak: tam se ruší
    //! token, se kterým se prokazatelně pracovalo.
    //! 🟡 OTEVŘENÉ: odvolat i tenhle by bylo čistší (uklidilo by to DB).
    function rejectPending() as Void {
        var now = Time.now().value();
        GlucoBitePairing.dropPending();
        GlucoBitePairing.dropCode();
        // ⭐ 1.28.1: `clearCodeField()` (App Settings) smazáno se starou cestou.
        try { Application.Storage.deleteValue(GlucoBitePairing.K_COOL); } catch (e) {}
        GlucoBitePairing._setMsg("Parovani zamitnuto. Ukazu novy kod.", now);
    }

    // ═══ ⭐⭐ ODVOLÁNÍ TOKENU NA SERVERU (`/unpair`) ═════════════════════════

    //! ⭐ Řekni serveru, že tenhle device token už nemá platit.
    //!
    //! ⛔⛔ SELHÁNÍ TADY NENÍ DŮVOD ODPÁROVÁNÍ ZRUŠIT. Uživatel dal
    //! „Odparovat" — widget se odpáruje, tečka. Serverové odvolání je BONUS.
    //! Proto tahle funkce jen vrací `true`/`false` a volající
    //! (`GlucoBiteDiag.unpair`) se tím **neřídí**: lokální smazání proběhlo
    //! už předtím a nezávisle na tom, jestli jsou hodinky u telefonu.
    //!
    //! ⛔ FIRE-AND-FORGET. Nečeká se na odpověď a UI se neblokuje. Odpověď
    //! (200 i chyba) jen tiše dosedne do `K_UNPAIR_RC` — viz `_onUnpair`.
    //!
    //! ═══ POŘADÍ: OPSAT TOKEN → SMAZAT LOKÁLNĚ → TEPRVE PAK POSLAT ═══
    //! Zdálo by se logičtější poslat request PŘED lokálním úklidem (však bez
    //! tokenu se nemáme čím autentizovat). ⛔ Nejde to: `GlucoBiteDiag.unpair()`
    //! mezi mazanými klíči smaže i **`pair_busy`**, tedy zámek, kterým si tenhle
    //! request drží linku. Rozdělaný request by o něj přišel a vteřinu po
    //! odpárování by vedle něj vyrazil `/pair-init` z tikajícího
    //! `GlucoBitePairPoll` — dva souběžné requesty, na které Venu Sq 2 umí
    //! odpojit BLE. Autentizace se tím neztratí: token se předává **parametrem**
    //! (opsaný ze `Storage` ještě před mazáním), ne čtením ze `Storage`.
    //!
    //! Vrací `true`, jen když request OPRAVDU odešel.
    function revokeToken(token as Lang.String) as Lang.Boolean {
        var now = Time.now().value();
        if (token.equals("")) { return false; }

        // ⛔ NIKDY DVA SOUBĚŽNÉ REQUESTY — stejná disciplína jako `tryPair`.
        // ⚠️ `is_sending` se hlídá NAVÍC: `pair_busy` chrání jen párovací
        // cestu, ale odpárování se mačká ve chvíli, kdy widget SPÁROVANÝ JE —
        // tedy přesně tehdy, kdy může na pozadí viset rozdělaná dávka.
        if (GlucoBitePairing.isBusy() || _sendBusy(now)) {
            GlucoBitePairing._noteUnpair(GlucoBitePairing.RC_SKIPPED, now);
            return false;
        }

        Application.Storage.setValue(GlucoBitePairing.K_BUSY, now);
        Application.Storage.setValue(GlucoBitePairing.K_BUSY_KIND, GlucoBitePairing.REQ_UNPAIR);
        // ⛔ Bez hlášky (`_setMsg`) — viz komentář u `K_UNPAIR_RC`.
        GlucoBitePairing._noteUnpair(GlucoBitePairing.RC_SENDING, now);

        var req = new GlucoBiteUnpairRequest(token);
        GlucoBitePairing._req = req;
        return req.send();
    }

    //! Visí na pozadí rozdělaná dávka (`GlucoBiteBackground`)?
    //!
    //! ⚠️ Samotný příznak nestačí: pád před callbackem ho nechá viset a
    //! `GlucoBiteBackground` ho uklidí až v některém z příštích cyklů. Kdyby
    //! se na něj koukalo bez razítka, zaseknutá hodnota by odvolání tokenu
    //! zablokovala natrvalo — a mlčky.
    function _sendBusy(now as Lang.Number) as Lang.Boolean {
        var flag = null;
        try { flag = Application.Storage.getValue("is_sending"); } catch (e) { return false; }
        var sending = (flag != null) && (flag == true);
        if (!sending) { return false; }
        // ⚠️ Tvar `x == null → brzký návrat, teprve pak aritmetika` je opsaný
        // z `isBusy()` — v jednom výrazu si typový kontroler SDK
        // `Number or Null` nemusí zúžit a shodí build.
        var at = GlucoBitePairing._num("last_send_attempt");
        if (at == null) { return false; }
        return (now - at) < GlucoBitePairing.BUSY_TIMEOUT_S;
    }

    //! ⭐ Úspěch. Pořadí je záměrné: nejdřív token (ať se hned dá pracovat),
    //! pak úklid po předchozím účtu, nakonec kód a pole s kódem.
    //!
    //! ⛔ VOLAT VÝHRADNĚ z `confirmPending()`. Je to JEDINÉ místo v celém
    //! widgetu, které zapisuje `jwt_token` — a stojí za ním stisk „Ano"
    //! na hodinkách.
    //!
    //! ⚠️ `hint` je `String or Null` (server ho poslat nemusí) a předává se
    //! ZVLÁŠŤ, ne ve slovníku odpovědi: v okamžiku potvrzení už žádná odpověď
    //! serveru po ruce není, je jen to, co leží ve `Storage`.
    function _activate(token as Lang.String, hint as Lang.String or Null,
                       now as Lang.Number) as Void {
        // ⭐⭐ GENERACE JAKO ÚPLNĚ PRVNÍ KROK (1.17.0). Od téhle chvíle je
        // každá rozpracovaná odpověď z PŘEDCHOZÍHO spárování neplatná —
        // ⛔ i kdyby dorazila uprostřed úklidu o pár řádků níž.
        // ⛔ Kdyby se bump dal na konec, existovalo by okno, ve kterém je
        // cache už smazaná, ale stará odpověď by ji ještě směla naplnit.
        bumpGeneration();

        Application.Storage.setValue("jwt_token", token);

        // Pojistka hlídá STAV: token právě prošel, takže „znovu spárovat"
        // i poslední chyba jsou neaktuální.
        Application.Storage.deleteValue("needs_pairing");
        // ⭐ 1.17.0: s příznakem i razítko odmítnutí — ⛔ mažou se společně,
        // jinak by nový účet zdědil „ověřovat za 6 h" po tom starém.
        Application.Storage.deleteValue(GlucoBitePairing.K_REJECT_AT);
        // ⭐ VŠECHNY TŘI KLÍČE STAVU ODESÍLÁNÍ (W29, 2026-08-27). Chyba starého
        // účtu nesmí přejít na nový — a `last_send_ok` bez ní taky ne: tvrdilo
        // by o čerstvě spárovaných hodinkách, že odesílání prokazatelně jede,
        // ještě než odešel první vzorek. ⛔ Mažou se společně, nebo vůbec.
        Application.Storage.deleteValue("last_error");
        Application.Storage.deleteValue("last_error_at");
        Application.Storage.deleteValue("last_send_ok");
        Application.Storage.deleteValue(GlucoBitePairing.K_COOL);

        // ⛔⛔ DATA PŘEDCHOZÍHO ÚČTU MUSÍ PRYČ — VŠECHNA ČTYŘI ÚLOŽIŠTĚ.
        //
        // Do 27. 8. 2026 se tu resetoval JEN `GlucoBiteCurrent`. Fronta vzorků,
        // kurzory a fronta aktivit předchozího uživatele zůstávaly — a protože
        // se odesílají v nejbližším background cyklu, odešly by **pod NOVÝM
        // tokenem**. Tedy: tep, stres a tréninky jednoho člověka by se zapsaly
        // do zdravotního záznamu druhého. To není kosmetika, to je záměna dat
        // pacientů.
        //
        // ⚠️ Maže se přes VEŘEJNÉ funkce vlastníků klíčů (ne ručně po jménech),
        // aby se sem nemusel sahat, když si tam někdo přidá další klíč —
        // stejné pravidlo jako v `GlucoBiteDiag.unpair`.
        //
        // ⚠️ Resetuje se i při ÚPLNĚ PRVNÍM spárování, kdy je stejně všechno
        // prázdné: hodinky nemají jak poznat, že jde o týž účet jako minule,
        // a „radši zbytečně uklidit" je tu jediná bezpečná strana.
        try { GlucoBiteInfoFg.resetCurrent(); } catch (e) {}
        try { GlucoBiteInfoFg.clearQueue(); } catch (e) {}
        try { GlucoBiteInfoFg.resetCursors(); } catch (e) {}
        try { GlucoBiteInfoFg.resetActivities(); } catch (e) {}

        // `user_hint` je pro zobrazení („spárováno s l***@…"), aby bylo
        // vidět, s jakým účtem to jede. Nikdy celý e-mail.
        // ⚠️ `instanceof` zvládne i `null` — proto se tu netestuje zvlášť.
        if (hint instanceof Lang.String && !hint.equals("")) {
            Application.Storage.setValue(GlucoBitePairing.K_HINT, hint as Lang.String);
        } else {
            Application.Storage.deleteValue(GlucoBitePairing.K_HINT);
        }

        Application.Storage.setValue(GlucoBitePairing.K_AT, now);

        // ⛔ AŽ TEĎ. Kdyby se kód mazal dřív a zápis tokenu selhal, uživatel by
        // přišel o kód i o token zároveň.
        GlucoBitePairing.dropCode();
        // ⭐ 1.28.1: `clearCodeField()` (App Settings) smazáno se starou cestou.

        Application.Storage.deleteValue(GlucoBitePairing.K_MSG);
        Application.Storage.deleteValue(GlucoBitePairing.K_MSG_AT);
    }
}

//! ⭐⭐ ODVOLÁNÍ DEVICE TOKENU — `POST /garmin-ciq/unpair` (2026-08-27).
//!
//! ⚠️ PROČ VLASTNÍ TŘÍDA A NE ČTVRTÁ VĚTEV V `GlucoBitePairRequest`:
//! tenhle request je oproti třem párovacím **obrácený naruby** — posílá
//! hlavičku `Authorization` a ⛔ NEPOSÍLÁ ŽÁDNÉ TĚLO, zatímco ony posílají tělo
//! a žádnou hlavičku. Vecpat to do `send()` znamená sáhnout do kódu, který
//! na reálných hodinkách prokazatelně funguje, kvůli cestě, která s ním nemá
//! nic společného. Navíc by se do pole `_code` (kam se ukládá PÁROVACÍ KÓD)
//! dostal DEVICE TOKEN — dvě různá tajemství v jedné proměnné je přesně ten
//! druh záměny, po které se za půl roku nikdo nevyzná.
//!
//! ⛔ **`Background.exit()` SE TU NEVOLÁ A VOLAT NESMÍ.** Jediná cesta k téhle
//! třídě vede z `GlucoBiteDiag.unpair()`, a to je modul BEZ anotace
//! `(:background)` (kreslí přes `WatchUi`/`Graphics`), takže se do background
//! buildu vůbec nedostane — spouští ho výhradně stisk „Odparovat" v otevřeném
//! widgetu. Kdyby tu `Background.exit()` bylo, opakovala by se past, kterou
//! `GlucoBitePairRequest.send()` právě řešil: druhé volání za jedno probuzení
//! Garmin trestá ukončením služby.
//!
//! ⭐ ANOTACE `(:background)` ⛔ ZÁMĚRNĚ CHYBÍ (2026-09-08). Do 1.23.0 ji
//! třída měla, protože na ni odkazoval `GlucoBitePairing.revokeToken` —
//! a ten byl `(:background)`. Dnes `revokeToken` bydlí v tomhle souboru
//! (neanotovaný `GlucoBitePairingFg`), takže z `(:background)` kódu sem
//! ⛔ nevede žádný odkaz a třída v 32 kB pozadí nemá co dělat. ⛔ Kdo ji
//! bude znovu volat z `(:background)` modulu, musí anotaci vrátit — jinak
//! runtime „Symbol Not Found" v pozadí.
class GlucoBiteUnpairRequest {

    //! ⛔ Device token, který se právě ruší. Do `Storage` už nepatří (mazání
    //! proběhlo před vytvořením instance) a ⛔ NIKDY se nikam nevypisuje.
    private var _token as Lang.String;

    function initialize(token as Lang.String) {
        _token = token;
    }

    //! Vrací `true`, když request opravdu odešel.
    function send() as Lang.Boolean {
        try {
            Communications.makeWebRequest(
                GlucoBitePairing.URL_UNPAIR,
                // ⛔ Bez těla. Server si `jti` bere z ověřeného tokenu; cokoli
                // v těle by stejně ignoroval a přes BLE se platí za každý bajt.
                null,
                {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    // ⚠️ Tvar hlavičky je opsaný z `GlucoBiteFetcher.refresh`
                    // a `GlucoBiteBackground._sendBatch` — tedy z cest, které
                    // na hodinkách běží. ⛔ `Content-Type` tu není: nic se
                    // neposílá.
                    :headers => {
                        "Authorization" => "Bearer " + _token
                    },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onResponse)
            );
            return true;
        } catch (ex) {
            // Zámek `pair_busy` uvolní `abort()` — a u odpárování ⛔ NEnastaví
            // cooldown ani hlášku (má pro tenhle druh vlastní větev).
            GlucoBitePairing.abort();
            return false;
        }
    }

    //! ⚠️ Typ `data` je vypsaný stejně jako u `GlucoBitePairRequest.onResponse`
    //! — tenhle tvar SDK v projektu ověřeně přijímá.
    function onResponse(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        try {
            GlucoBitePairing.handleResponse(
                GlucoBitePairing.REQ_UNPAIR, responseCode, data);
        } catch (e) {
            // Ani pokažená odpověď nesmí shodit widget. Odpárování je v tuhle
            // chvíli dávno hotové — tohle byl jen dodatek pro server.
        }
        // ⛔ Nikdy `Background.exit()` — viz hlavička třídy.
        GlucoBitePairing.notifyDone();
    }
}
