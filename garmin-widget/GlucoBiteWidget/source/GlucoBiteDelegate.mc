import Toybox.Lang;
import Toybox.WatchUi;

//! OVLÁDÁNÍ WIDGETU (v2, přepis 2026-08-27; ⭐ fakta opravena W40 2026-09-03).
//!
//! ═══ ⭐ MUSÍ FUNGOVAT I BEZ DOTYKU ═══
//! Cílíme i na **fēnix 8**, který se běžně ovládá TLAČÍTKY. Proto tu není
//! ani jeden `onTap`, `onSwipe` ani `onHold` — všechno jede přes
//! `WatchUi.BehaviorDelegate`, který si Garmin sám namapuje na obojí.
//!
//! ⚠️⚠️ 🪤 OPRAVA FAKTU (W40). Do 1.15.0 se tu — a v příručce, a v changelogu —
//! tvrdilo, že **„fēnix 8 dotyk nemá"**. ⛔ NENÍ TO PRAVDA. Connect IQ Device
//! Reference (staženo 3. 9. 2026) uvádí u **všech** cílových fēnixů 8
//! (`fenix843mm`, `fenix847mm`, `fenix8solar47mm`, `fenix8solar51mm`,
//! `fenix8pro47mm`) **`Touch Screen: Yes`** — včetně Solar variant.
//!   https://developer.garmin.com/connect-iq/device-reference/
//!
//! ⭐⭐ ZÁVĚR SE TÍM ⛔ NEMĚNÍ ANI O PÍSMENO, a to je na tom to podstatné.
//! Ovládání tlačítky je povinné dál, ze **tří** důvodů, z nichž ⛔ ani jeden
//! není „zařízení nemá dotyk":
//!   1. `DeviceSettings.isTouchScreen` je doslova *„true if the device has
//!      a touch screen **and it is enabled in settings**"* — ⭐ uživatel si
//!      dotyk může VYPNOUT, a na sportovních hodinkách to lidé dělají
//!      (plavání, rukavice, déšť). Zařízení s dotykem ≠ dotyk k dispozici.
//!   2. fēnix 8 má **5 tlačítek** a listování glancí je na nich primární
//!      cesta (uživatelský manuál fēnix 8, „Button Functions").
//!   3. ⛔ Bez dotyku se to musí dát ovládat i tak — což je přesně to, co
//!      `BehaviorDelegate` zadarmo řeší.
//!
//! Mapování (⭐ doslovně z API dokumentace `WatchUi.BehaviorDelegate`,
//! https://developer.garmin.com/connect-iq/api-docs/Toybox/WatchUi/BehaviorDelegate.html):
//!
//!   chování          | tlačítko (fēnix 8)  | dotyk (Venu Sq 2 i fēnix 8)
//!   -----------------|---------------------|----------------------------
//!   `onNextPage`     | DOWN  (`KEY_DOWN`)  | přejetí nahoru (SWIPE_UP)
//!   `onPreviousPage` | UP    (`KEY_UP`)    | přejetí dolů  (SWIPE_DOWN)
//!   `onSelect`       | START (`KEY_ENTER`) | ťuknutí (CLICK_TYPE_TAP)
//!   `onBack`         | BACK  (`KEY_ESC`)   | přejetí doprava
//!   `onMenu`         | MENU  (`KEY_MENU`)  | —
//!
//! ⛔ Do UI se proto nepíšou texty jako „stisk" nebo „táhni prstem" — na části
//! zařízení (a při vypnutém dotyku) by lhaly. Popisky jsou neutrální
//! („vyber: obnovit", „dalsi >") a ⭐ platí pro obě cesty ovládání zároveň.
//!
//! ═══ CO SE ZMĚNILO PROTI v1 ═══
//! v1: stisk = ručně odeslat data senzorů. To dnes dělá background service sám
//! každých 5 minut; ruční odesílání z popředí by mu jen šlapalo po BLE spojení
//! (Venu Sq 2 umí při příliš častých requestech Bluetooth odpojit).
//!
//! v2 (od 27. 8.): pět stránek v JEDNÉ obrazovce. Dřív se diagnostika
//! `pushView`ovala jako druhá view s vlastním ovládáním a vlastním „1/2"
//! uvnitř „1/2" zvenčí. Teď je stránkování jedna smyčka a číslo stránky sedí.
class GlucoBiteDelegate extends WatchUi.BehaviorDelegate {

    private var _view as GlucoBiteWidgetView;

    function initialize(view as GlucoBiteWidgetView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onNextPage() as Lang.Boolean {
        _view.nextPage();
        return true;
    }

    function onPreviousPage() as Lang.Boolean {
        _view.prevPage();
        return true;
    }

    //! Akce aktuální stránky. ⛔ Nikdy nic neodesílá ani nepočítá dávku —
    //! tohle je displej.
    function onSelect() as Lang.Boolean {
        return _view.activate();
    }

    //! ⚠️ Menu = totéž co výběr. Na zařízeních s dlouhým stiskem MENU je to
    //! druhá cesta ke stejné akci; víc cest ke stejnému cíli je záměr, protože
    //! není předem jisté, které gesto systém widgetu propustí.
    function onMenu() as Lang.Boolean {
        return _view.activate();
    }

    //! Zpět: napřed na první stránku, teprve z ní ven z widgetu.
    function onBack() as Lang.Boolean {
        if (_view.goBack()) { return true; }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}

//! POTVRZENÍ ODPÁROVÁNÍ.
//!
//! ⚠️ Odpárování zahodí token, kurzory i NEODESLANOU FRONTU vzorků. Omylem
//! spuštěné by znamenalo skutečnou ztrátu dat, proto nikdy nejde spustit
//! jedním stiskem.
//!
//! ⚠️ BEZ TYPOVÝCH ANOTACÍ. `onResponse` se přepisuje ze základní třídy
//! `ConfirmationDelegate` a přesné vypsání signatury je napříč verzemi SDK
//! křehké — `getGlanceView` a `onActivityCompleted` kvůli tomu 26. 8. 2026
//! shodily build dvakrát („Cannot override … with a different return type",
//! „Cannot override parameter 1").
class GlucoBiteUnpairDelegate extends WatchUi.ConfirmationDelegate {

    private var _view as GlucoBiteWidgetView;

    function initialize(view as GlucoBiteWidgetView) {
        ConfirmationDelegate.initialize();
        _view = view;
    }

    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) {
            _view.unpairNow();
        }
        return true;
    }
}

//! ⭐⭐⭐ 1.20.0 — POTVRZENÍ „ROZJET SBER ZNOVU?"
//!
//! ⚠️ ⛔ ZÁMĚRNĚ VLASTNÍ TŘÍDA, ⛔ ne sdílená s odpárováním. Ty dvě akce si
//! nesmí být blízko ani v kódu: jedna jen posune čtecí kurzor, druhá
//! ⛔ **nevratně smaže párování a všechna počítadla**. Kdyby to byl jeden
//! delegát s příznakem, stačila by jedna překlepnutá podmínka k tomu, aby
//! „rozjet sber" odpárovalo hodinky.
//!
//! ⭐ Proč vůbec dialog, když se nic nemaže: vzorky starší než tenhle
//! okamžik, které ještě neodešly, se ⛔ už nepřečtou. ⇒ ⛔ Není to zadarmo.
class GlucoBiteResetCursorsDelegate extends WatchUi.ConfirmationDelegate {

    private var _view as GlucoBiteWidgetView;

    function initialize(view as GlucoBiteWidgetView) {
        ConfirmationDelegate.initialize();
        _view = view;
    }

    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) {
            _view.resetCursorsNow();
        }
        return true;
    }
}

//! ⭐⭐ POTVRZENÍ PÁROVÁNÍ — „Sparovat s l***@…?" (P0 oprava 2026-08-27).
//!
//! ═══ PROČ TENHLE DIALOG EXISTUJE ═══
//! Párovací kód se na displeji rozsvítí SÁM, bez jakékoli akce uživatele.
//! Kdokoli ho přečte (přes rameno, z fotky, na videohovoru, spolubydlící,
//! personál ambulance) ho může opsat ve SVÉ mobilní appce a **připojit cizí
//! hodinky ke svému účtu**. Pak:
//!   * zdravotní data majitele hodinek (tep, stres, Body Battery, SpO2,
//!     aktivity) tečou přes `/batch` do účtu útočníka,
//!   * `/current` začne majiteli na zápěstí ukazovat **cizí glykémii, cizí
//!     trend a cizí IOB** — a to je klinický problém, ne jen soukromí.
//! ⛔ Potvrzovací dialog v MOBILNÍ APPCE proti tomuhle směru nechrání vůbec:
//! potvrzuje ho útočník na svém telefonu. Jediné, na co útočník nedosáhne,
//! je **stisk na cizím zápěstí**. Tenhle dialog je ta obrana.
//!
//! ═══ ⚠️ VÝCHOZÍ VOLBA JE „NE" ═══
//! `WatchUi.Confirmation` nemá API na nastavení výchozí volby (ověřeno
//! v API docs 27. 8. 2026: konstruktor bere JEN text, `ConfirmationDelegate`
//! má JEN `onResponse`). Spoléhá se tedy na to, že systémový dialog Garminu
//! startuje na „No" — a hlavně na to, že tenhle kód je **fail-closed**:
//! ⛔ cokoli jiného než výslovné `CONFIRM_YES` se bere jako ODMÍTNUTÍ.
//! Kdo mačká naslepo nebo dialog zavře, se nespáruje.
//!
//! ⚠️ BEZ TYPOVÝCH ANOTACÍ — stejný důvod jako u `GlucoBiteUnpairDelegate`.
class GlucoBitePairConfirmDelegate extends WatchUi.ConfirmationDelegate {

    private var _view as GlucoBiteWidgetView;

    function initialize(view as GlucoBiteWidgetView) {
        ConfirmationDelegate.initialize();
        _view = view;
    }

    function onResponse(response) {
        // ⛔ FAIL-CLOSED. Napsané ZÁMĚRNĚ jako „jen ANO potvrzuje", ne jako
        // „NE odmítá": kdyby na některém modelu dorazila třetí hodnota nebo
        // `null`, musí to skončit ODMÍTNUTÍM, ne spárováním.
        if (response == WatchUi.CONFIRM_YES) {
            _view.pairConfirmed();
        } else {
            _view.pairRejected();
        }
        return true;
    }
}
