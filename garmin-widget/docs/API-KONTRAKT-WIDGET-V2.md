# 📡 API kontrakt — GlucoBite widget v2 ↔ server

> **Tohle je smlouva mezi hodinkami a serverem.** Musí sedět dřív, než se napíše
> řádek na kterékoli straně. Když se změní, mění se na obou.
>
> **Verze:** 2.4 · **Založeno:** 2026-08-26 · **Změna 1.1:** blok `activities`
> · **Změna 1.2 (2026-08-27):** ⭐ **otočený směr párování** (sekce 2b),
> sekce 1 a 2 označeny jako **ZASTARALÉ**
> · **Změna 1.3 (2026-08-27):** ⛔ **bezpečnostní oprava** — `/pair-claim`
> **ZRUŠEN** a rozdělen na `/pair-lookup` (jen čte) + `/pair-confirm`
> (teprve váže). Důvod je v sekci 2b, blok **„Proč jsou to dva kroky"** —
> ⛔ **přečti si ho, než to někdo zase sloučí do jednoho volání.**
> · **Změna 1.4 (2026-08-27):** ⛔ nová sekce **2b-0 `device_id`** — kontrakt
> tvrdil, že je náhodné, ale widget ho skládal z času prvního spuštění.
> Widget nově generuje `Math.rand()`; **stará ID zůstávají v platnosti**.
> · **Změna 1.5 (2026-08-27):** ⛔⛔ **P0 — opravena chybná věta, že jedinou
> obranou proti podstrčenému kódu je dialog v mobilní appce.** Ta věta platí
> jen pro JEDEN ze DVOU směrů útoku. Ve druhém (útočníkova appka, oběťiny
> hodinky) je dialog v appce k ničemu — potvrzuje ho útočník. **Hlavní obranou
> je nově potvrzení NA HODINKÁCH** (`user_hint` → `WatchUi.Confirmation`).
> ⚠️ **Server se tím nemění**, mění se widget — viz blok
> **„ÚTOK PODSTRČENÝM KÓDEM"** a `CHANGELOG-GARMIN.md`, **W17**.
> · **Změna 1.6 (2026-08-27):** ⛔ **serverová bezpečnostní oprava — obě cesty
> se přestaly křížit** (`legacy-app` je nově REZERVOVANÉ `device_id`), stará
> `/pair` už nesahá na rozdělané párování z `/pair-init` (dřív **500** a řádek
> byl pryč), `/pair-poll` přestal být orákulum na kódy staré cesty,
> `/pair-init` už nesmaže cizí kódy. Nový endpoint **2b-5 `/unpair`** a
> **přepárování odvolává předchozí token** téhož zařízení.
> · **Změna 1.7 (2026-08-27):** ⭐ **`/current` posílá statistiky za 24 h**
> (`stats`) a **cílové rozmezí uživatele** (`low_threshold` / `high_threshold`)
> — obrazovka „Statistiky" na hodinkách přestává psát „nedostupne".
> ⛔ **Definice TIR i filtr kvality se SDÍLÍ s reportem pro lékaře**; přečti si
> sekci 4 („Konzistence s reportem"), než to někdo začne počítat na hodinkách
> nebo v SQL. Změna je **čistě aditivní** — starý widget nová pole ignoruje.
> · **Změna 1.8 (2026-08-27):** ✅ **widget už `/unpair` VOLÁ** — „Odparovat"
> na hodinkách token na serveru opravdu odvolá (sekce 2b-5,
> `CHANGELOG-GARMIN.md` **W21**). ⚠️ **Server se tím nemění**, endpoint je
> beze změny od v1.6; mění se jen věta „widget zatím nevolá".
> · **Změna 1.9 (2026-08-27):** ⛔⛔ **`stats` dostal pole `below`** a sekce 4
> se tím OTÁČÍ: dosavadní věta „`tir + tbr + tar` nemusí dát 100 % a je to
> správně" platila pro **výpočet**, ale svedla **displej** — hodinky ukázaly
> „17 nizko / 88 v cili / 0 vysoko" = **105 %**. Trojice pod popisky se čte
> jako rozdělení celku. Nově se do sloupců kreslí `below + tir + tar`
> (= 100 % vždy) a klinické `tbr` (< 3,9) stojí vedle jako samostatný řádek.
> **Report se změnil identicky** (`CHANGELOG-GARMIN.md` **W23**).
> · **Změna 2.0 (2026-08-27):** ⛔⛔ **`resting_heart_rate` SE POSÍLÁ** — dosud
> tu stálo pravé opak a **kontrakt se rozešel s oběma stranami**: widget ho
> od 26. 8. posílá (`GlucoBiteCursors.METRICS`), server ho neměl v povoleném
> seznamu → zahazoval ho jako `unknown_metric` a **nikdy to nikde neproblesklo**.
> Server ho nově přijímá a **denní rollup z něj bere `resting_heart_rate`
> místo `MIN(HR)`** (nález **B2**). Zároveň opraveno `/latest`, které po
> přechodu na v2 vracelo **jen kroky**. ⚠️ **Server-only, widget se nemění.**
> Viz `CHANGELOG-GARMIN.md` **W24**.
> · **Změna 2.1 (2026-08-27):** ✅ **jednotka `distance` je OVĚŘENÁ — metry.**
> Dosud tu stálo „není ověřená, mohly by to být centimetry"; dokumentace
> Garminu u `UserProfile.UserActivity.distance` říká doslova *„Distance covered
> by the activity in meters"*. Centimetry má `ActivityMonitor.Info.distance`
> (**jiná třída** — právě ta záměna tu nejistotu způsobila).
> ⚠️ **Pojistka na rychlost > 30 m/s ZŮSTÁVÁ** — chrání i proti poškozené
> hodnotě, nesmyslnému `duration_s` a budoucímu zdroji aktivit s jinou
> jednotkou. Zároveň doplněno, že `UserActivity` má **přesně čtyři pole**
> (`startTime`, `duration`, `distance`, `type`) — `subSport` ani `endTime` tam
> nejsou. ⚠️ **Server ani widget se tím nemění, mění se jen dokumentace.**
> Viz `CHANGELOG-GARMIN.md` **W25**.
> · **Změna 2.2 (2026-08-27):** server přijímá totéž, ale nově to i **ukládá**
> — `respiration`, `spo2`, `calories` a `floors` do té doby neměly
> v `garmin_daily_data` sloupec (migrace **0078**), takže se zapisovaly do
> `garmin_ciq_samples` a nikdo je nečetl. ⚠️ **Server-only.**
> Viz `CHANGELOG-GARMIN.md` **W26**.
> · **Změna 2.3 (2026-08-27, widget 1.6.0):** ⭐ **`distance` a `active_minutes`
> se KONEČNĚ POSÍLAJÍ.** Kontrakt je uváděl od začátku (tabulka „Limity"),
> server je v `BATCH_METRICS` přijímal a od migrace 0078 pro ně má sloupce —
> ale `GlucoBiteCursors.METRICS` je neměl, takže **hodinky je nikdy neposlaly**
> a sloupce zůstávaly NULL. To je táž třída vady jako Změna 2.0, jen otočená:
> tam kontrakt lhal o widgetu, tady o serveru. ⚠️ **Server se NEMĚNÍ.**
> ⚠️⚠️ Zdroj je `ActivityMonitor.Info.distance` = **CENTIMETRY** → widget
> dělí stem, aby kontrakt (metry) platil. `activeMinutesDay` je **objekt**,
> posílá se `.total`. Viz `CHANGELOG-GARMIN.md` **W27** a
> `RESEARCH-API-3.2-vs-5.0-2026-08-27.md`.
> · **Změna 2.4 (2026-08-28):** ⭐⭐ **`POST /batch` přikládá do odpovědi klíč
> `current`** — tělo, které jinak vrací `GET /current`. Widget ≥ 1.10.0 díky
> tomu druhý požadavek v cyklu ⛔ vůbec neodešle: **576 → 288 rádiových oken
> denně**. ⛔⛔ **Tělo se SDÍLÍ** — obě cesty ho berou z jediné funkce
> (`build_current_payload`); přečti si v sekci 3c blok
> **„⛔⛔ Jedno tělo, dvě cesty"**, než to někdo rozdělí. Změna je **čistě
> aditivní**, starý widget klíč ignoruje. ⚠️ **Server-only, widget se nemění**
> (umí to od 1.10.0 / W33). Viz `CHANGELOG-GARMIN.md` **W34**.
> Navazuje na `PLAN-WIDGET-V2-2026-08-26.md`,
> `NAVRH-UI-WIDGET-V2.md`
> a `RESEARCH-aktivity-a-maximum-metrik-2026-08-26.md`.

---

## Proč to vůbec předěláváme

Dnešní widget (`GlucoBiteBackground.mc`) volá `SensorHistory` s **`:period => 1`**
— doslova „dej mi jeden vzorek". Garmin přitom vzorkuje průběžně. **Zahazujeme
většinu dat**, a při jakémkoli výpadku se ztratí i ta zbylá.

Nový kontrakt řeší tři věci: **dávky místo jednotlivých hodnot**, **kurzor per
metrika**, **idempotenci**, aby opakované odeslání nic nezdvojilo.

---

## Přehled

| # | Endpoint | Kdo volá | Kdy |
|---|---|---|---|
| 2b-1 | `POST /api/v1/garmin-ciq/pair-init` | **hodinky** (bez tokenu) | ⭐ uživatel spustí párování na hodinkách |
| 2b-2 | `POST /api/v1/garmin-ciq/pair-lookup` | **mobilní appka** (JWT uživatele) | ⭐ uživatel opíše kód z displeje — appka **jen zjistí, s čím se páruje** |
| 2b-3 | `POST /api/v1/garmin-ciq/pair-confirm` | **mobilní appka** (JWT uživatele) | ⭐ **až** uživatel potvrdí dialog s modelem hodinek |
| 2b-4 | `POST /api/v1/garmin-ciq/pair-poll` | **hodinky** (bez tokenu) | ⭐ ve smyčce po ~5 s, dokud kód platí |
| 2b-5 | `POST /api/v1/garmin-ciq/unpair` | **hodinky** (device token) | ⭐ uživatel na hodinkách potvrdil odpárování |
| 1 | `POST /api/v1/garmin-ciq/pair-code` | **mobilní appka** (JWT uživatele) | ⚠️ **ZASTARALÉ** — viz sekce 1 |
| 2 | `POST /api/v1/garmin-ciq/pair` | **hodinky** (bez tokenu) | ⚠️ **ZASTARALÉ** — viz sekce 2 |
| 3 | `POST /api/v1/garmin-ciq/batch` | **hodinky** (device token) | ~každých 5 min |
| 4 | `GET /api/v1/garmin-ciq/current` | **hodinky** (device token) | ~každých 5 min |

⚠️ Stávající `POST /api/v1/garmin-ciq/data` **zůstává** kvůli zpětné
kompatibilitě — dokud běží staré widgety, nesmí se zrušit. Totéž platí pro
`/pair-code` + `/pair`: jsou zastaralé, ale **nesmí se zrušit**, dokud běží
widgety, které je používají.

---

## 1. ⚠️ ZASTARALÉ — Párovací kód z appky (mobilní appka)

> **⛔ TAHLE CESTA SE NEDÁ POUŽÍT, DOKUD NENÍ WIDGET V CONNECT IQ STORE.**
>
> Kód se podle ní zadává v **App Settings widgetu v Garmin Connect Mobile**.
> **Sideloadovaná** Connect IQ aplikace se ale v Garmin Connect Mobile **vůbec
> neobjeví** — nepublikovaná appka tam nemá záznam, tedy ani App Settings.
> Kód proto není kam zadat a párování je pro testera nepoužitelné.
>
> A i po vydání v obchodě je opisování osmi znaků *na hodinkách* horší UX než
> opisování v telefonu.
>
> **Náhrada: sekce 2b** (níž v tomhle dokumentu).
> Sekce 1 a 2 zůstávají v provozu **beze změny funkce** kvůli už rozdaným
> widgetům.

Nahrazuje dnešní vkládání tokenu do zdrojáku. **Řeší tím i nález M146.**

```http
POST /api/v1/garmin-ciq/pair-code
Authorization: Bearer <uživatelský JWT>
```
```json
{ "code": "K7M4-P2XQ", "expires_in_seconds": 600 }
```

**Vlastnosti kódu:**
- **8 znaků** z abecedy bez matoucích (`0/O`, `1/I/L`) → ~10¹² kombinací
- platnost **10 minut**, **jednorázový**
- v DB **jen hash**, ne kód samotný (stejně jako `oauth_states`, migrace 0074)
- ⚠️ **rate limit na endpoint 2** — bez něj je krátký kód zranitelný na hrubou sílu.
  Návrh: 5 pokusů / 15 min na IP **a** exponenciální zpoždění.

---

## 2. ⚠️ ZASTARALÉ — Výměna kódu za token (hodinky)

> **⛔ Druhá půlka zastaralé cesty** — viz varování u sekce 1.
> Náhrada: **sekce 2b** (níž v tomhle dokumentu).

```http
POST /api/v1/garmin-ciq/pair
Content-Type: application/json
```
```json
{ "code": "K7M4-P2XQ", "device_id": "ciq-8f3k1qz0m7ubx2rd9av5tc6new4p0s", "device_model": "venusq2" }
```

**200:**
```json
{ "device_token": "eyJ...", "expires_in_days": 365, "user_hint": "j***@example.org" }
```

| Chyba | Kdy |
|---|---|
| `400 invalid_code` | neexistuje / už použitý / prošlý / **je to kód NOVÉ cesty** — ⚠️ **jedna hláška pro všechny**, ať se nedá zjišťovat, který kód existuje |
| `429 too_many_attempts` | rate limit |

> ⛔⛔ **v1.6 — endpoint sahá VÝHRADNĚ na kódy staré cesty.** Do 27. 8. mazal
> řádek jen podle hashe kódu, tedy **i rozdělané párování z `/pair-init`**.
> Ta mají `user_id NULL`, takže volání skončilo **`500` — a řádek už byl
> smazaný**. Tři následky naráz: (1) `500` místo `400` + zápis do
> `app_error_log` a odtud do dohledového dashboardu, (2) rozdíl `500` vs `400`
> je **orákulum** „tenhle kód existuje" (padá pravidlo „jedna hláška"),
> (3) kdo viděl kód na displeji hodinek, uměl **bez přihlášení opakovaně
> shazovat cizí rozdělané párování**. Rozlišovačem je `device_id`
> (`legacy-app`), viz **2b-0** a rezervovaná hodnota v **2b-1**.

**`user_hint`** je jen pro zobrazení na hodinkách („spárováno s l***@…"), aby
uživatel viděl, že se spároval se správným účtem. Nikdy celý e-mail.

⚠️ **`device_id` si generují hodinky** při prvním spuštění a ukládají do
`Application.Storage`. Nesmí to být sériové číslo hodinek — to je identifikátor
zařízení a nechceme ho na serveru. Přesné požadavky (náhoda, délka, zpětná
kompatibilita) jsou na jednom místě: **sekce 2b-0** níž.

---

## 2b. ⭐ Otočené párování (hodinky → appka) — v1.3

> **Tohle je cesta, kterou se páruje.** Sekce 1 a 2 jsou zastaralé.
> Server: migrace **0077**, `backend/routers/garmin_ciq.py`,
> `backend/services/garmin_pair_service.py`.
>
> ⛔ **v1.3:** `/pair-claim` **ZRUŠEN** (vrací 404), nahradily ho
> `/pair-lookup` + `/pair-confirm`. Proč, je v bloku
> **„⭐⛔ Proč jsou to DVA kroky"** níž.

### Proč se směr otočil

Původní směr počítal s **App Settings v Garmin Connect Mobile**. Sideloadovaná
Connect IQ aplikace tam ale žádné nemá (viz sekce 1). Nový směr je stejný jako
**párování televize**: zařízení bez klávesnice ukáže kód, uživatel ho opíše
v aplikaci, kterou má v ruce a ve které je přihlášený.

```
  ⌚ hodinky                    📱 appka                       🖥️ server
  ───────────                   ────────                       ─────────
  1. /pair-init  ──────────────────────────────────────────▶ řádek, user_id = NULL
     ◀────────────────────────────────────────── { code: "K7M4-P2XQ", 300 s }
  2. zobrazí "K7M4-P2XQ"
                          uživatel kód opíše ▶
  3.                          /pair-lookup ─────────────────▶ ⛔ JEN SELECT
                              ◀────── { device_model, expires_in_seconds,
                                        pairing_id }          (v DB SE NIC NEMĚNÍ)
                          "Spárovat s Venu Sq 2?"
                              ├── Zrušit  → ⛔ na serveru se nestalo NIC
                              └── Ano ▼
  4.                          /pair-confirm ────────────────▶ user_id + claimed_at
                              ◀───────────────────── { device_model: "venusq2" }
  5. /pair-poll (á 5 s) ───────────────────────────────────▶ DELETE … RETURNING
     ◀───────────────────────────── { device_token, expires_in_days, user_hint }
  6. ⛔ token se NEPOUŽIJE HNED — hodinky se ptají:
     "Sparovat s l***@gmail.com?"   [Ne] [Ano]
       ├── Ne  → token i kód ZAHOZENY, zpět na 1.
       └── Ano → teprve teď → jwt_token
```

⛔ **Krok 6 se nesmí vynechat.** Bez něj stačí kód přečíst z cizího displeje
(rozsvítí se tam sám) a útočník si **přesměruje cizí zdravotní data a zároveň
nechá oběti na zápěstí svítit CIZÍ glykémii**. Dialog v appce (kroky 3–4)
proti tomuhle směru nechrání — potvrzuje ho útočník. Viz blok **„ÚTOK
PODSTRČENÝM KÓDEM", směr B**.

### ⭐⛔ Proč jsou to DVA kroky (a ⛔ nesmí se to sloučit zpátky)

**Tohle není návrhová libůstka, je to bezpečnostní oprava. Kdo by chtěl
`/pair-lookup` a `/pair-confirm` spojit „ať je to jedno volání", ruší tím
obranu, kterou má uživatel proti podstrčenému kódu ve SMĚRU A** (útočníkovy
hodinky ↔ oběťina appka; oba směry jsou popsané níž v bloku **„ÚTOK
PODSTRČENÝM KÓDEM"**).

> ⚠️ **Oprava v1.5:** tady dřív stálo „**jedinou** obranu". To bylo nepřesné
> hned dvakrát: pro směr A je to obrana hlavní, ale ne jediná (je tu i krátká
> platnost a odvolatelnost tokenu), a pro **směr B** (útočníkova appka ↔
> oběťiny hodinky) nechrání **vůbec** — potvrzuje ji útočník na svém telefonu.
> Ten směr řeší potvrzení **na hodinkách**.

Původní `/pair-claim` dělal obojí najednou: vracel `device_model` **a zároveň**
kód rovnou svázal s účtem. Jenže appka ten model potřebuje právě k tomu, aby se
uživatele **zeptala** („Spárovat hodinky Venu Sq 2? Získají přístup k vašim
údajům o glykémii a inzulinu."). Musela ho tedy volat **dřív, než se zeptala** —
a tím pádem:

> Uživatel dal v dialogu **„Zrušit"**, ale na serveru už bylo **svázáno**.
> Útočníkovy hodinky si token přes `/pair-poll` vyzvedly tak jako tak.
> Dialog byl čistě kosmetický a útok podstrčeným kódem procházel i tehdy,
> když uživatel udělal všechno správně.

Rozdělení to napravuje:

| | `/pair-lookup` | `/pair-confirm` |
|---|---|---|
| co dělá | ⛔ **jen SELECT** | nastaví `user_id` + `claimed_at` |
| mění DB | **NE** (ani úklid prošlých řádků) | ano |
| kdy se volá | hned po opsání kódu | **až** uživatel klikne „Ano" |

⛔ **`/pair-lookup` nikdy nesmí nic zapsat.** Kdyby se do něj někdy připsal byť
„nevinný" `DELETE` prošlých řádků nebo sloupec `last_looked_up_at`, přestane
platit, že „Zrušit" znamená nulovou stopu — a zároveň by šlo cizí rozdělané
párování odstřelit voláním, které s ním nemá nic společného.

⛔ **`/pair-confirm` nejde zavolat bez předchozího lookupu.** Vyžaduje
`pairing_id`, což je HMAC pod serverovým tajemstvím nad hashem *toho konkrétního*
kódu. Klient si ho nespočítá. Má to dva důsledky:

1. **Zkratka „přeskočím dialog" není implementační možnost, ale 400.** Nejde
   omylem ani úmyslně vyrobit klienta, který sváže hodinky bez toho, aby model
   nejdřív dostal (a měl tedy co uživateli ukázat).
2. **Nejde zaměnit kód mezi kroky.** Kdyby appka ukázala model od kódu `A`
   a potvrdila kód `B`, `pairing_id` nesedne → 400. Uživatel tak nemůže schválit
   něco jiného, než co se svázalo. *(Sama o sobě je záměna na serveru nemožná —
   `code_hash` má UNIQUE index a `device_id`/`device_model` řádku se po vydání
   nemění — takže je to pojistka proti chybě v klientovi.)*

⚠️ Zbytkové riziko rozdělení **neodstraňuje**: uživatel může dialog s cizím
modelem odklikat. To se serverově vyřešit nedá (viz blok o útoku níž). Odstraňuje
jen to, že dřív bylo jedno, **co v dialogu zmáčkne**.

⚠️ **Rate limit se rozdělením NESMÍ zlevnit.** Podrobnosti u obou endpointů:
lookup má stejně přísný per-IP limit jako confirm a **per-uživatel kbelík
sdílejí**, takže rozpočet pokusů na účet zůstal 10 / 15 min — stejný jako když
byl endpoint jeden.

### 2b-0. ⭐ `device_id` — co to je a co o něm platí

> ⚠️ **Tohle není kosmetika kontraktu, je to nosný prvek obrany `/pair-poll`.**
> Ten endpoint má schválně volný rate limit (90 / 5 min) a argumentuje tím, že
> útočník musí trefit **kód i `device_id`**. Ta věta platí přesně tak dlouho,
> jak dlouho je `device_id` opravdu nepředvídatelné.

- ⭐ **Náhodné, ne odvozené.** Hodinky si ho generují při prvním spuštění
  (`GlucoBitePairing.deviceId()`) z `Math.rand()` zaseedovaného časem,
  `System.getTimer()` (ms od zapnutí) a stavem paměti. Tvar:
  `ciq-` + **5 × 6 znaků base36** = 34 znaků, tj. **~155 bitů**.
- ⛔ **NESMÍ to být sériové číslo hodinek** ani cokoli, co identifikuje zařízení
  napříč aplikacemi. Je to identifikátor **instalace u nás**, nic víc.
- ⛔ **Délkový strop 64 znaků** — server má všude `device_id VARCHAR(64)`
  (`garmin_pair_code`, `garmin_activities`, `garmin_ciq_samples`,
  `device_tokens`). Kdo tvar prodlouží, musí strop překontrolovat.
- ⛔ **Jednou vydané `device_id` se NIKDY nepřegenerovává** — ani při upgradu
  widgetu, ani „protože má starý tvar". Změna ID = server vidí jiné zařízení
  → `/pair-poll` vrátí `400` (patří jinému `device_id`) → **odpárování**
  a rozejití kurzorů a fronty. Jediné legální smazání je odpárování, které si
  uživatel odklikne.

> ⚠️ **Historie (proč to tu je napsané tak důrazně):** widgety rozdané před
> **2026-08-27** mají `device_id` ve tvaru `ciq-<unix čas prvního spuštění>`,
> tedy **uhodnutelný**. Kontrakt i komentář u `garmin_pair_poll_rate_limit`
> přitom už tehdy tvrdily, že je náhodné — **tvrzení neodpovídalo kódu**.
> Od 27. 8. se **nová** ID generují náhodně; **stará zůstávají v platnosti
> navěky** (viz předchozí odrážka). Rozdělení populace je vědomé: rozvázat
> existující párování kvůli entropii by uškodilo víc, než ta entropie pomůže.
> ⚠️ U starých instalací tedy část obrany `/pair-poll` reálně chybí — kdo bude
> ten limit někdy počítat znovu, musí s tím počítat.

### 2b-1. `POST /api/v1/garmin-ciq/pair-init` — hodinky si vyžádají kód

**Bez autentizace.**

```json
{ "device_id": "ciq-8f3k1qz0m7ubx2rd9av5tc6new4p0s", "device_model": "venusq2" }
```
**200:**
```json
{ "code": "K7M4-P2XQ", "expires_in_seconds": 300 }
```

- Kód má stejnou abecedu i formát jako u staré cesty (8 znaků bez `0/O`,
  `1/I/L`; oddělovač uprostřed je jen kosmetika pro přepis).
- ⚠️ **Platnost 300 s (5 minut), tedy kratší než u staré cesty.** Kód visí na
  **displeji hodinek**, kde ho vidí každý, kdo je poblíž.
- V DB **jen SHA-256 hash**, `user_id` je zatím `NULL`.
- ⚠️ **Předchozí NEPOTVRZENÝ kód téhož `device_id` se ruší** — na displeji
  nesmí viset kód, který server po vydání dalšího už nezná. ⛔ **Jen v rámci
  TÉHLE cesty**, viz varování níž.
- ⛔ **`device_id = "legacy-app"` je REZERVOVANÉ → `422`** (v1.6). Je to
  hodnota, kterou mají všechny řádky staré cesty, a tím pádem **jediný
  rozlišovač obou cest** v jedné tabulce. Skutečné hodinky posílají `ciq-…`,
  takže se to nikoho legitimního netýká.
- ⚠️ **Rate limit 6 / 10 min na IP.** Endpoint je bez autentizace a každé
  volání zakládá řádek v DB; bez limitu si může kdokoli nechat generovat kódy
  donekonečna a zaplnit tabulku.
- ⚠️ Kolize hashe kódu (prakticky nemožná) skončí **jedním retry**, ne `500`.

| Chyba | Kdy |
|---|---|
| `422` | `device_id` chybí, je prázdné/mezerové nebo **rezervované** (`legacy-app`) |
| `429 too_many_attempts` | rate limit |

> ⛔⛔ **v1.6 — úklid byl NEAUTENTIZOVANÝ `DELETE` do cizích řádků.** Mazalo se
> `WHERE device_id = <z těla requestu> AND claimed_at IS NULL`, přičemž
> `device_id` je libovolný text od kohokoli. Jedno volání s `legacy-app` tedy
> smazalo **nepotvrzené kódy VŠECH uživatelů** ze staré cesty a rozpočet
> 6 / 10 min stačil na trvalé znefunkčnění párování. Nově se rezervovaná
> hodnota odmítne a `DELETE` má řádky staré cesty i tak vyloučené.
>
> ⭐ **ROZHODNUTÍ: úklid ZŮSTÁVÁ** (jen zúžený). Zvažovalo se ho zrušit —
> hodinky si starý kód ve `Storage` přepíšou samy a řádek vyprší do 5 minut.
> Zůstává proto, že drží invariant **„na jedno zařízení nejvýš jeden platný
> kód"**: bez něj by po vyčerpání limitu platilo šest kódů, z nichž pět už
> není na displeji vidět — a kdo některý zahlédl dřív, uplatnil by ho i po
> tom, co si uživatel nechal zobrazit nový. Zbytkové riziko „kdo zná cizí
> `device_id`, umí shodit jeho rozdělané párování" je **přijaté**: ID instalace
> je ~155bitová náhoda (2b-0), `/pair-lookup` ho záměrně nevrací a dopad je
> „zkus to znovu", ne ztráta přístupu.

### 2b-2. `POST /api/v1/garmin-ciq/pair-lookup` — appka zjistí, S ČÍM se páruje

**Uživatelský JWT.** ⛔ **Jen čte. V DB se nemění nic.**

```json
{ "code": "K7M4-P2XQ" }
```
**200:**
```json
{ "device_model": "venusq2", "expires_in_seconds": 248, "pairing_id": "3f2a…" }
```

| Chyba | Kdy |
|---|---|
| `400 invalid_code` | neexistuje / prošlý / **už potvrzený** — ⚠️ **jedna hláška pro všechny tři**, ať se nedá zjišťovat, který kód existuje |
| `429 too_many_attempts` | rate limit |

- ⛔ **Nenastavuje `user_id` ani `claimed_at`.** Dokud nepřijde
  `/pair-confirm`, párování neexistuje a hodinky si přes `/pair-poll` nemají
  co vyzvednout — proto je „Zrušit" v dialogu skutečné zrušení.
- ⛔ **Ven jde jen `device_model` a zbývající platnost.** Žádné `device_id`
  (ID instalace cizích hodinek), žádná stopa po tom, komu rozdělané párování
  patří, žádné ID řádku. Volající zná jen osm znaků z displeje a nemusí být
  majitel těch hodinek.
- ⚠️ **`expires_in_seconds` je ZBYTEK okna, ne 300 natvrdo.** Kód může vypršet
  mezi lookupem a confirmem (viz 2b-3). Appka podle toho pozná, jestli má cenu
  dialog vůbec otevírat, a může ukázat odpočet.
- `pairing_id` je **neprůhledná spojka** pro `/pair-confirm`. Appka ji jen
  přenese beze změny — ⛔ neukládá, neloguje, neukazuje.
- ⛔ **Rate limit: 5 / 15 min na IP** (stejně přísný jako confirm) **+ SDÍLENÝ
  kbelík 10 / 15 min na `user_id`**. ⚠️ Tohle je nový endpoint, na kterém jde
  kód hádat, a na rozdíl od confirmu **nemá vedlejší efekt** — útočníka nic
  nestojí zkusit to znovu, takže je to pohodlnější orákulum, ne méně
  pohodlné. ⛔ Limit se proto NIKDY nesmí uvolnit s odůvodněním „vždyť to jen
  čte".

### 2b-3. `POST /api/v1/garmin-ciq/pair-confirm` — uživatel párování potvrdil

**Uživatelský JWT.** Volá se **až potom**, co uživatel v dialogu potvrdil model
hodinek z `/pair-lookup`.

```json
{ "code": "K7M4-P2XQ", "pairing_id": "3f2a…" }
```
**200:**
```json
{ "device_model": "venusq2" }
```

| Chyba | Kdy |
|---|---|
| `400 invalid_code` | neexistuje / **prošlý (i tehdy, když vypršel až mezi lookupem a confirmem)** / už potvrzený / **chybí nebo nesedí `pairing_id`** — ⚠️ **jedna hláška pro všechny**, ať se nedá zjišťovat, který kód existuje ani jestli lookup proběhl |
| `429 too_many_attempts` | rate limit |

- ⛔ **`pairing_id` je POVINNÉ** a musí být z lookupu **téhož kódu** — viz blok
  „Proč jsou to dva kroky" výš.
- **Vypršení mezi kroky:** okno je 5 minut a uživatel si dialog může rozmýšlet.
  Když kód mezitím vyprší, confirm skončí `400 invalid_code`, řádek se zahodí
  a hodinky nedostanou nic. **Pro uživatele to vypadá stejně jako překlep** —
  appka ukáže „Kód neplatí nebo vypršel. Nechte si na hodinkách zobrazit nový."
  a on prostě začne znovu. ⛔ Žádné „napůl svázané" párování nezůstane.
- Vrací `device_model` **znovu** (i když ho appka zná z lookupu) — ať si může
  ověřit, že schválila totéž, co potvrdila.
- Potvrzení je jednorázové — `UPDATE … WHERE claimed_at IS NULL` je atomický
  zámek i při souběhu.
- ⛔ **Rate limit: 5 / 15 min na IP + SDÍLENÝ kbelík 10 / 15 min na `user_id`**
  (per-IP limit se dá ředit rotací IP adres; kbelík na uživatele ne).

### 2b-4. `POST /api/v1/garmin-ciq/pair-poll` — hodinky si vyzvednou token

**Bez autentizace.** Doporučená kadence **5 s**, dokud kód platí.

```json
{ "device_id": "ciq-8f3k1qz0m7ubx2rd9av5tc6new4p0s", "code": "K7M4-P2XQ" }
```

**200** (potvrzeno; tvar je **shodný se sekcí 2**, ať widget nemá dvě větve):
```json
{ "device_token": "eyJ...", "expires_in_days": 365, "user_hint": "j***@example.org" }
```

> ⛔⛔ **`200` NEZNAMENÁ „spárováno" — znamená „server vydal token".**
> Hodinky ho **nesmí použít hned**: odloží ho a zeptají se uživatele
> *„Sparovat s **l\*\*\*@gmail.com**?"*. Teprve po **„Ano" na hodinkách** jde
> token do `jwt_token`. Proč, je v bloku **„ÚTOK PODSTRČENÝM KÓDEM", směr B**
> níž — bez toho stačí kód přečíst z cizího displeje a přesměrovat si cizí
> zdravotní data. ⚠️ **`user_hint` je tím pádem povinná součást odpovědi, ne
> ozdoba** — je to jediná informace, podle které uživatel pozná cizí účet.
> ⚠️ **Server se kvůli tomu nemění**, je to chování widgetu (W17).

**202** (uživatel kód ještě nepotvrdil — *ptej se dál*):
```json
{ "status": "pending" }
```

⚠️ **Po pouhém `/pair-lookup` chodí pořád `202`.** Uživatel má dialog otevřený,
nebo dal „Zrušit" — hodinky v obou případech čekají dál a token nedostanou.
Teprve `/pair-confirm` je překlopí na `200`. *(Když uživatel dá „Zrušit",
hodinky se doptávají, dokud kód nevyprší, a pak ukážou chybu. Server nemá
`/pair-reject`; kdyby ho někdo dodělával, musí být per `device_id`, aby jím
nešlo shazovat cizí párování.)*

| Chyba | Kdy |
|---|---|
| `400 invalid_code` | neexistuje / prošlý / **už vyzvednutý** / **patří jinému `device_id`** — jedna hláška |
| `429 too_many_attempts` | rate limit (90 / 5 min na IP — volnější, protože se tu polluje ve smyčce) |

- ⚠️ **Kolik ta obrana reálně unese, stojí a padá se sekcí 2b-0** (jak je
  `device_id` náhodné a že se u starých instalací náhodné **není**).
- ⛔ **`device_id` MUSÍ sedět s tím z `/pair-init`.** Kdyby se neověřovalo,
  stačilo by kód vidět přes rameno na displeji a útočník by si vyzvedl token
  k účtu, který ho právě potvrdil, na **svoje** hodinky.
- ⚠️ `202` chodí **jen tehdy, když `device_id` sedí**. Cizí zařízení dostane
  `400` — nesmí se dozvědět ani to, že takový kód existuje (jinak by byl
  `/pair-poll` orákulum s mnohem volnějším limitem než `/pair-lookup`).
- Vyzvednutí je jednorázové: `DELETE … RETURNING` v jednom příkazu.
- Neúspěšný pokus cizího zařízení kód **nespotřebuje** — jinak by šlo cizí
  párování shodit pouhým hádáním `device_id`.
- ⭐ **v1.6: vydání tokenu ODVOLÁ předchozí token téhož `(user_id, device_id)`.**
  Dřív se jen přidával další, takže trojí spárování jedněch hodinek k jednomu
  účtu nechalo **tři současně platné roční tokeny** a uživatel neměl jak
  poznat, který je „ten živý". ⚠️ Odvolání je úzce cílené: cizí účet se stejným
  `device_id` ani druhé hodinky téhož uživatele se ho netýkají.

> ⛔⛔ **v1.6 — `/pair-poll` byl orákulum na kódy STARÉ cesty.** Kontrola
> „patří ten kód tomuhle zařízení?" stojí na tom, že `device_id` je náhodné.
> U staré cesty je to ale **konstanta `legacy-app`** — a `device_id` si
> volající posílá sám. Kdo ji napsal, rozlišil `202` (kód existuje) od `400`
> (neexistuje), **bez jakékoli autentizace**. Hádání kódu se tím dalo přesunout
> z `/pair` (5 / 15 min = 480 pokusů/den/IP) sem (90 / 5 min = 25 920/den/IP),
> tedy **54× levněji**. Nově jsou řádky staré cesty z obou větví vyloučené
> a `device_id = "legacy-app"` vrací rovnou `400`.

### 2b-5. ⭐ `POST /api/v1/garmin-ciq/unpair` — hodinky odvolají SVŮJ token

**Device token** — ten, který se má odvolat. Tělo požadavku je **prázdné**.

```http
POST /api/v1/garmin-ciq/unpair
Authorization: Bearer <device token>
```
**200:**
```json
{ "status": "unpaired", "revoked": true }
```

| Chyba | Kdy |
|---|---|
| `401` | token chybí, vypršel, nebo **už byl odvolán** (typicky druhé volání) |
| `429 too_many_attempts` | rate limit (10 / 15 min na IP) |

> ⛔⛔ **PROČ TENHLE ENDPOINT PŘIBYL (v1.6).** `GlucoBiteDiag.unpair()` na
> hodinkách byl čistě **lokální**: smazal `jwt_token` ze `Storage` a tím to
> skončilo. Token přitom platí **365 dní** a na serveru zůstával platný dál.
> Uživatel, který si hodinky odpojil — typicky právě proto, že je někomu dává
> nebo prodává — byl přesvědčený, že přístup zrušil. Nezrušil nic.

- ⛔ **Odvolá výhradně SÁM SEBE.** `jti` se bere z **ověřeného tokenu**, ne
  z těla požadavku, a v podmínce je i `user_id`. Jiné zařízení (ani vlastní)
  se tudy odvolat nedá — na to je `DELETE /auth/device-tokens/{id}` z appky.
- **Idempotentní.** Druhé volání týmž tokenem neprojde ověřením (`401`) —
  pro hodinky je to **totéž jako úspěch**, svůj `Storage` mažou tak jako tak.
- `revoked: false` znamená „nebylo co odvolávat": token je starý, bez `jti`
  (vydaný před evidencí `device_tokens`, nález B1). ⚠️ **I tohle je pro
  hodinky úspěch** — takový token serverově odvolat nejde vůbec.
- ⚠️ **Selhání sítě NENÍ důvod odpárování na hodinkách zrušit.** Uživatel
  potvrdil, že chce pryč; widget má `Storage` vyčistit i tak a token se pak
  odvolá z appky.

✅ **WIDGET UŽ VOLÁ (v1.8, 2026-08-27).** `GlucoBiteDiag.unpair()` →
`GlucoBitePairing.revokeToken()` → `GlucoBiteUnpairRequest`
(`CHANGELOG-GARMIN.md`, **W21**). Chování na hodinkách:

- **Fire-and-forget** — nečeká se na odpověď, UI se neblokuje, odpověď
  (`200` i chyba) jen tiše dosedne do `pair_unp_rc` / `pair_unp_at`.
  ⛔ Žádná hláška uživateli a ⛔ **žádný cooldown**: hned po odpárování se
  rozjíždí nové párování a pauza po neúspěšném odvolání by mu zbytečně zavřela
  cestu k novému kódu.
- ⭐ **`401` se bere jako ÚSPĚCH**, přesně jak kontrakt říká.
- ⛔ **Lokální smazání proběhne VŽDY** — bez telefonu, bez internetu i při
  vypnutém serveru. Serverové odvolání je bonus, ne podmínka.
- ⚠️ **Request odchází až PO lokálním smazání**, ne před ním (jediná odchylka
  od původního zadání). Důvod: `unpair()` mezi mazanými klíči smaže i zámek
  `pair_busy`, kterým si request drží linku — jinak by mu ho úklid vzal pod
  rukama a vteřinu nato by vedle něj vyrazil `/pair-init`. Autentizace se tím
  neztrácí: token se **opíše do lokální proměnné ještě před mazáním**.
- ⛔ **Nikdy souběžně s jiným requestem** (Venu Sq 2 na to odpojuje BLE):
  před odesláním se kontroluje `pair_busy` i `is_sending` a po dobu requestu
  se `pair_busy` drží. Když linka volná není, odvolání se přeskočí — ⛔ ale
  lokální smazání proběhne i tak.

### ⚠️⚠️ ÚTOK PODSTRČENÝM KÓDEM — jsou to DVA SMĚRY a KAŽDÝ má JINOU obranu

> ⛔⛔ **OPRAVA v1.5.** Do v1.4 tu bylo napsané „obrana je v APPCE a je
> POVINNÁ" a u dialogu stálo, že je to „jediná obrana, kterou uživatel má".
> **To platilo jen pro jeden ze dvou směrů.** Druhý směr — ten závažnější —
> tu popsaný nebyl vůbec a dialog v appce proti němu nechrání ani trochu.
> Kdo se řídil starým zněním, **považoval díru za ošetřenou**.

Otočený směr párování má riziko, které původní neměl. A má ho **dvakrát**:

#### Směr A — útočníkovy HODINKY, oběťina APPKA

> Útočník si nechá vygenerovat kód **na svých hodinkách** a podstrčí ho oběti
> („zadej si tohle do appky, ať ti to začne fungovat"). Oběť kód potvrdí
> a **útočníkovy hodinky dostanou device token k jejím datům.** Ze serveru to
> vypadá jako úplně normální párování — sám to nepozná.

Obrana je **v mobilní appce** a je **povinná**:

1. **Appka MUSÍ ukázat model hodinek a vyžádat explicitní potvrzení.**
   `/pair-lookup` proto vrací `device_model`. Bez dialogu typu
   *„Spárovat s hodinkami **Venu Sq 2**? Získají přístup k vašim údajům
   o glykémii a inzulinu."* nemá uživatel jak poznat, čemu dává přístup ke
   svým zdravotním datům. ⛔ Tenhle krok se nesmí vynechat ani „zjednodušit" —
   v tomhle směru je to **hlavní** obrana uživatele.
2. ⭐ **A ten dialog musí něco znamenat.** Do v1.2 neznamenal: `/pair-claim`
   sváděl „ukaž model" a „sváž s účtem" do jednoho volání, takže „Zrušit"
   na serveru nic neodvolalo. Od v1.3 je čtení (`/pair-lookup`) oddělené od
   svázání (`/pair-confirm`) — viz blok **„Proč jsou to dva kroky"** výš.
3. **Krátká platnost (5 min)** nutí útočníka k „živému" podstrčení.
4. **Token jde kdykoli odvolat** v seznamu zařízení (`device_tokens`,
   nález B1).

#### ⛔⛔ Směr B — útočníkova APPKA, oběťiny HODINKY (P0, opraveno ve W17)

> Kód se na displeji hodinek **rozsvítí SÁM**, bez jakékoli akce uživatele
> (widget si ho vyžádá, aby bylo co opisovat). **Kdokoli ho přečte** — přes
> rameno, z fotky, na videohovoru, spolubydlící, účastník studie, personál
> ambulance — ho opíše **ve své appce** a **připojí cizí hodinky ke svému
> účtu**.

Následky jsou horší než u směru A:

1. Zdravotní data majitele hodinek (tep, stres, Body Battery, SpO₂, aktivity)
   tečou přes `/batch` **do účtu útočníka**.
2. `/current` začne majiteli **na zápěstí ukazovat cizí glykémii, cizí trend
   a cizí IOB**. ⛔ To už není soukromí, to je **klinický** problém — na tom
   čísle člověk s DM1 staví rozhodnutí.

⛔ **Dialog v mobilní appce tady nechrání vůbec** — potvrzuje ho útočník na
svém telefonu, na cizí model hodinek se dívá on a klikne „Ano". Stejně tak
nepomůže nic serverového: ze serveru je to normální párování.

⭐ **Jediné, na co útočník nedosáhne, je stisk na CIZÍM ZÁPĚSTÍ.** Proto:

1. **Hodinky token z `200` NESMÍ použít hned.** Odloží ho (widget:
   `pair_pending_token`) a ukážou potvrzení postavené na `user_hint`, který
   `/pair-poll` (a `/pair`) vrací:
   *„**Sparovat s l\*\*\*@gmail.com?** Uvidis glykemii a inzulin tohoto uctu."*
2. **Teprve po „Ano" na hodinkách** se token použije.
3. ⚠️ **Výchozí volba „Ne"** a **fail-closed** vyhodnocení: cokoli jiného než
   výslovné potvrzení = odmítnutí.
4. ⚠️ **Chybějící `user_hint` je varování**, ⛔ ne prázdné místo — a potvrzení
   se stejně vyžaduje.
5. ⛔ **Z background service to nejde** (na hodinkách tam není UI). Token proto
   čeká odložený a widget o tom **hlásí stav** („Cekam na potvrzeni — otevrete
   widget"), ⛔ nemlčí.

Detaily implementace: `CHANGELOG-GARMIN.md`, **W17**.

#### Zbytkové riziko (obou směrů)

⚠️ Uživatel může odkliknout i cizí model hodinek (směr A) nebo cizí účet
(směr B). Čistě serverově se to vyřešit **nedá** — proto je to napsané i v kódu
(`routers/garmin_ciq.py`, sekce 2b; `models/garmin_pair_code.py`;
`GlucoBitePairing.mc`, blok „ŽELEZNÁ PRAVIDLA").

⚠️ **Odmítnutý token zůstává platný na SERVERU** (365 dní): hodinky ho zahodí
(`rejectPending`), ale `/unpair` na něj ZÁMĚRNĚ nevolají — na rozdíl od
`GlucoBiteDiag.unpair()`, které ho od v1.8 volá. ⭐ **Proč ten rozdíl:**
odložený token nikdy neopustil `Storage` těchhle hodinek (server ho vydal přímo
jim a ony ho nepoužily), takže po `dropPending()` ho nedrží nikdo — je to mrtvý
zápis v databázi, ne živý přístup. Uživatel ho i tak může odvolat v seznamu
zařízení (`device_tokens`).
🟡 Odvolat i tenhle by bylo čistší (uklidilo by to DB) — otevřený bod.

---

## 3. Dávkové odesílání

```http
POST /api/v1/garmin-ciq/batch
Authorization: Bearer <device token>
```
```json
{
  "device_id": "ciq-8f3k1qz0m7ubx2rd9av5tc6new4p0s",
  "metrics": {
    "heart_rate":   [[1756200000, 72], [1756200060, 73], [1756200120, 71]],
    "stress":       [[1756200000, 25]],
    "body_battery": [[1756200000, 68]],
    "steps":        [[1756200000, 4210]]
  }
}
```

**Formát `[timestamp_unix, hodnota]`** — schválně bez opakování názvu metriky
u každého vzorku. ⚠️ **Bluetooth dává prakticky 400–800 B/s** (Garmin FAQ),
takže na velikosti dávky záleží.

**200:**
```json
{
  "accepted": 5,
  "duplicates": 3,
  "cursor": { "heart_rate": 1756200120, "stress": 1756200000,
              "body_battery": 1756200000, "steps": 1756200000 }
}
```

⭐ **Od v2.4 je v odpovědi ještě klíč `current`** = tělo `GET /current`, díky
kterému widget druhý požadavek v cyklu vůbec neodešle. Viz **sekce 3c**.

### ⭐ `cursor` v odpovědi je celý smysl

Server vrací **poslední timestamp, který u dané metriky má**. Hodinky si podle
toho posunou svůj kurzor — **až po potvrzení**, nikdy dřív.

Tím se řeší rozejití obou stran: když se dávka ztratí cestou, hodinky pošlou
totéž znovu (server to zahodí jako duplicitu) a kurzor se posune až tehdy, když
server potvrdí, že to má.

### Idempotence

Klíč = **`(user_id, device_id, metric, timestamp)`**. Opakované odeslání téhož
vzorku vrátí `200` a započítá se do `duplicates`, **nikdy nevytvoří druhý řádek**.
Řeší to zároveň nález **B2** (dnešní ingest idempotenci nemá).

### Limity

| | |
|---|---|
| max vzorků na dávku | **200** (~12 kB JSON) |
| max stáří vzorku | **48 h** — starší server odmítne jako `stale_sample` a hodinky je zahodí |
| metriky | `heart_rate`, `stress`, `body_battery`, `steps`, `calories`, `distance`, `floors`, `active_minutes`, `respiration`, `spo2`, `resting_heart_rate` |

⛔ **NEJDE:** spánek, teplota kůže, HRV — **Connect IQ je nevystavuje.** Na tyhle
tři je jediná cesta Oura. (Ověřeno, nezkoušet znovu.)

### ⭐ `resting_heart_rate` — POSÍLÁ SE (v2.0, 2026-08-27)

Zdroj je **`UserProfile.getProfile().averageRestingHeartRate`**, tedy klidový
tep spočítaný **Garminem**. ⚠️ **Je to SEDMIDENNÍ KLOUZAVÝ PRŮMĚR, ne hodnota
dne** — kdo ho zobrazuje (report pro lékařku), to musí takhle i popsat.

⛔ **Server ho NESMÍ dopočítávat jako `MIN(HR)`** (nález **B2**). Denní minimum
tepu není klidový tep, a widget v2 tu chybu ještě zhoršil: dodává ~5× hustší
tep, takže minimum přes den klesalo systematicky → v reportu vznikal **sestupný
trend, který na pacientovi neexistoval**. Rollup si od 27. 8. 2026 bere tuhle
metriku z `garmin_ciq_samples`; den, ve kterém nedorazila, dostane **NULL**
(díra v reportu je poctivá, driftující číslo není).

> 🪤 **Poučení, ne historická poznámka.** Do 27. 8. tady stálo „`resting_heart_rate`
> se NEPOSÍLÁ" — jenže widget ho posílal a server ho zahazoval jako
> `unknown_metric`. **Tři strany (hodinky / server / kontrakt) tvrdily tři různé
> věci a nic nespadlo.** Proto to teď hlídá test, který čte seznam metrik PŘÍMO
> ze zdrojáku widgetu (`test_server_accepts_every_metric_the_watch_can_send`).

---

## 3b. ⭐ Aktivity (v1.1) — součást TÉŽE dávky

**Aktivita není vzorek, je to interval.** Proto vlastní blok, vlastní tabulka
(`garmin_activities`, migrace 0076) a vlastní idempotenční klíč.

```json
{
  "device_id": "ciq-8f3k1qz0m7ubx2rd9av5tc6new4p0s",
  "metrics": { "heart_rate": [[1756200000, 72]] },
  "activities": [
    { "start_ts": 1756200000, "end_ts": 1756202700, "duration_s": 2700,
      "sport": 1, "sub_sport": 3, "distance_m": 6120, "src": "history" }
  ]
}
```

### Proč uvnitř `/batch` a ne vlastní endpoint

1. **Jeden request na cyklus.** Venu Sq 2 umí při souběžných requestech
   odpojit BLE — kvůli tomu je i `/current` v background service záměrně
   serializované až za potvrzenou dávku. Druhý endpoint = buď třetí sériový
   request (delší rádiové okno, víc baterie, víc míst, kde to spadne), nebo
   souběžný (známý problém).
2. **Kurzor je jeden.** Hodinky posouvají kurzory až podle `cursor` v odpovědi.
   Dva endpointy = dvě odpovědi a stav „vzorky potvrzené, aktivity ne".
3. Objem je zanedbatelný: ~120 B na aktivitu proti tisícům bajtů za vzorky.

| Pole | Poznámka |
|---|---|
| `start_ts` | ⭐ **klíč idempotence** — `(user_id, device_id, start_ts)`. Nikdy se nemění. |
| `end_ts` | Informativní. Server bere jako pravdu `duration_s` a konec si dopočítá — konec je na hodinkách stejně odvozený od začátku, takže dvě nesouhlasná čísla znamenají pokažený záznam, ne dvě měření. |
| `duration_s` | ⟨60, 86 400⟩. Mimo → `activity_bad_duration`. |
| `sport` / `sub_sport` | Číselný enum `Activity.Sport` / `SubSport`, 0–255. Jména a zařazení podle typu zátěže drží **výhradně server** (`backend/services/sport_taxonomy.py`) — hodinky posílají číslo. |
| `sub_sport` | ⚠️ **často chybí** — je JEN v `onActivityCompleted`, ve zpětné historii `UserActivity` **to pole vůbec neexistuje** (`UserActivity` má přesně čtyři pole: `startTime`, `duration`, `distance`, `type`). Server ho proto **nikdy nepřepíše na `null`** (`COALESCE`). |
| `distance_m` | **Metry** (ověřeno, viz níž), `null` u posilovny/jógy. ⚠️ Server ji zahodí, když z ní vyjde rychlost > 30 m/s — pojistka zůstává, viz níž. |
| `src` | `"history"` / `"event"`. Server ho přijímá, ale neukládá (zdroj je poznat podle toho, jestli dorazil `sub_sport`). |

✅ **Jednotka `distance` JE ověřená: metry.** (Opraveno 27. 8. 2026 — do té doby
tu stálo „není ověřená".) Dokumentace Garminu k `UserProfile.UserActivity`
uvádí u pole `distance` doslova *„Distance covered by the activity in meters"*.
Centimetry má `ActivityMonitor.Info.distance` — to je **jiná třída** a záměna
těch dvou byla zdrojem té původní nejistoty.

🪤 **Pojistka na rychlost > 30 m/s ale ZŮSTÁVÁ, a to schválně.** Nechrání jen
proti záměně jednotek:
* hodnota z `UserActivity` může být poškozená (jednou jsme už viděli, jak
  „tři strany tvrdí tři různé věci a nic nespadne" — viz `resting_heart_rate`);
* `duration_s` může být nesmyslně malé a rychlost pak vyletí i při správných
  metrech;
* budoucí zdroj aktivit (Garmin Connect / Health Connect) může mít jednotku
  jinou a projde tímtéž kódem.

Kontrola proto pořád jde na **průměrnou rychlost**, ne na vzdálenost, a dělá ji
**obojí strana** (hodinky i server). Výsledek při nesmyslné hodnotě je `null`,
ne tichá lež — a aktivita se **nezahazuje**, jen přijde o vzdálenost (interval
a sport jsou to podstatné).

### Odpověď

```json
{ "accepted": 5, "duplicates": 3,
  "activities_accepted": 1, "activities_duplicates": 0,
  "cursor": { "heart_rate": 1756200120, "activity": 1756200000 },
  "rejected": { "activity_stale": 1 } }
```

`cursor.activity` = poslední `start_ts`, který server u těchhle hodinek má.
**Chybějící klíč znamená „nech si svůj kurzor"** — vrátit nulu by hodinkám
řeklo „jsi na začátku epochy" a ony by poslaly celou historii znovu.

### Limity a chování

| | |
|---|---|
| max aktivit na dávku | **20** → jinak `400 too_many_activities` |
| max stáří | **30 dní** ⚠️ ZÁMĚRNĚ víc než 48 h u vzorků — chybějící vzorek tepu z minulého týdne nikoho nezajímá, chybějící trénink je v korelaci sport↔glykémie díra |
| `start_ts` v budoucnosti | tolerance 10 min (drift hodin), víc → `activity_future` |
| jedna pokažená aktivita | **nikdy neshodí dávku** — spočítá se do `rejected` (prefix `activity_`) a zbytek projde |
| chyba zápisu aktivit | **nikdy neshodí vzorky** — `rejected.activity_write_failed`, dávka vrátí 200 |

⛔ **Aktivity nesmí být poslány na legacy `/data`** — ten je nezná a vrátil by
422, čímž by přestal fungovat fallback, který má být záchranou. Při fallbacku
zůstávají ve frontě.

---

## 3c. ⭐⭐ `current` v odpovědi na dávku (v2.4) — polovina rádiových oken

Odpověď `POST /batch` nese navíc klíč **`current`**:

```json
{ "accepted": 5, "duplicates": 3,
  "cursor": { "heart_rate": 1756200120 },
  "rejected": {},
  "activities_accepted": 0, "activities_duplicates": 0,
  "current": {
    "glucose": 7.0, "unit": "mmol/L", "trend": "flat", "trend_arrow": "→",
    "measured_ago_s": 120, "iob_u": 1.5, "iob_measured_ago_s": 600,
    "server_time": 1756382400, "stale": false,
    "low_threshold": 3.9, "high_threshold": 10.0,
    "stats": { "window_h": 24, "tir": 68.4, "tbr": 6.2, "below": 4.1,
               "tar": 25.4, "avg": 7.8, "avg_window_h": 24, "count": 271 }
  } }
```

### ⭐ K čemu to je

Widget dělal na jeden pětiminutový cyklus **dva** požadavky — `/batch` a hned
za ním `/current`. To je **576 rádiových oken denně** místo 288 u v1, a rádio
je **zdaleka nejdražší** položka spotřeby hodinek. Widget ≥ **1.10.0** po
nalezení klíče `current` druhý požadavek v tom cyklu ⛔ **vůbec neodešle**
(`GlucoBiteBackground.onBatchReceive` → `GlucoBiteCurrent.store()` →
`_currentTried = true`). **→ zpátky na 288/den.**

### ⛔⛔ JEDNO TĚLO, DVĚ CESTY — a nesmí se rozejít

> **`current` je BAJT ZA BAJT to, co vrací `GET /garmin-ciq/current`.**
> Ne „podobné", ne „to podstatné z toho" — **totéž tělo, stejná pole, stejné
> jednotky, včetně `stats` a prahů.**

Na serveru ho skládá **jediná funkce** —
`backend/routers/garmin_ciq.py::build_current_payload`. Oba endpointy ji jen
volají a překládají výsledek na HTTP; ⛔ **ani jeden nemá vlastní výpočet**.

**⛔ PROČ SE TO NESMÍ ROZDĚLIT.** Kdyby si každá cesta odpověď skládala sama,
ukázaly by hodinky po dávce jiné číslo než po samostatném dotazu — jinou
glykémii, jiný TIR, jiné IOB — a **nešlo by poznat, které z nich lže**. Přesně
tenhle typ chyby v projektu **už byl**: nález **AUD8-004**, kde jeden dokument
počítal TIR dvakrát a pokaždé jinak (denní karta z fixních prahů, headline
z prahů pacienta). Rozejít se dá i „nevinně" — třeba tím, že někdo do `/batch`
doplní „jen rychlou glykémii bez statistik, ať to není drahé".

Hlídají to testy v `backend/tests/test_garmin_batch_current_w33_2026_08.py`:
* `test_batch_attaches_exactly_what_current_would_return` — porovná **celá
  těla** obou odpovědí nad týmiž daty,
* `test_both_paths_go_through_the_one_shared_builder` — zakazuje `select_current`,
  `_compute_server_iob`, `compute_window_stats`, `_trend_from_series`
  a `_resolve_glucose_unit` **uvnitř obou endpointů**,
* `test_the_shared_body_is_never_cached` — viz níž,
* `test_the_widget_really_reads_the_key_we_send` — čte `GlucoBiteBackground.mc`,
  aby se strany nerozešly mlčky (jako u `resting_heart_rate`, Změna 2.0).

### ⛔ Vzorky jsou ta práce, glykémie je bonus

| situace | odpověď |
|---|---|
| všechno OK | `200` + `current` s tělem |
| **výpočet glykémie selhal** | `200`, vzorky **uložené**, `current: null` — widget si ho dotáhne zvlášť |
| uživatel nemá použitelná CGM data | `200`, `current: null` (samostatný `/current` by vrátil `204`, ten se sem poslat nedá) |

⛔ **Nikdy `500`.** Hodinky by dávku poslaly znovu, zase by spadla a data ze
senzorů by se zasekla **natrvalo** — táž logika jako u `activity_write_failed`.
Přiložení proto běží **až po commitu** vzorků a v `try`.

### ⚠️ Přikládá se BEZ PODMÍNKY čerstvosti

Nabízí se „přikládat jen čerstvou hodnotu, ať widget kvůli zastaralé nevynechá
čerstvý dotaz". ⛔ **Tady to neplatí**, protože tělo se skládá **v tom
requestu**, ne z cache: samostatný `/current` o pár sekund později by nad
týmiž daty vrátil doslova totéž, včetně `stale: true`. Vynechat přiložení by
tedy nezískalo čerstvější číslo — jen by to stálo právě to rádiové okno, kvůli
kterému se to celé dělá. Čerstvost nese `stale` / `measured_ago_s` a widget se
jí musí řídit tak jako tak (viz sekce 4, „Bezpečnostní pravidla pro zobrazení",
bod 1).

⛔⛔ **Tím pádem platí jediná tvrdá podmínka: hotové tělo se NESMÍ KEŠOVAT.**
Kdyby se odkládalo, „zastaralá glykémie zadarmo" by přestala být teoretická —
`/batch` by přiložil starší hodnotu, než jakou by vrátil samostatný dotaz,
a widget by kvůli ní ten čerstvý dotaz vynechal. (60s cache uvnitř
`services/cgm_window_stats.py` je něco jiného: je **uvnitř** sdíleného výpočtu,
takže ji obě cesty vidí stejně.)

### ⚠️ Co to stojí `/batch`

Přibylo **~6 dotazů** — profil, řada CGM čtení, jednotka, statistiky za 24 h,
IOB, stáří poslední dávky. Jsou to **přesně ty**, které dosud běžely o dvě
sekundy později v `GET /current`, takže **práce serveru na jeden cyklus je
stejná**; ubyl jeden HTTP požadavek, jedno ověření tokenu a jeden zápis
`touch_last_seen`. Roste jen latence jednoho requestu — pro hodinky levnější
než druhé rádiové okno.

### Zpětná kompatibilita

* **Widget < 1.10.0** klíč nezná; Monkey C neznámé klíče v JSON slovníku
  ignoruje → funguje beze změny (jen si `/current` dotáhne sám). Jediná cena
  je ~300 B navíc v odpovědi, dokud se widget nepřehraje.
* `current` se posílá i jako **`null`** — ⛔ ZÁMĚRNĚ **bez** `exclude_none`.
  Kdyby `/batch` prázdná pole vynechával a `/current` je posílal jako `null`,
  byla by to **dvě různá těla**, což je přesně to, čemu tahle sekce brání.
  Widget si s `null` poradí: `null instanceof Lang.Dictionary` je `false`.

---

## 4. Aktuální glykémie a IOB (hodinky → server)

Tohle je **varianta A** z rozhodnutí 26. 8.: hodinky si data samy stáhnou,
místo aby jim je posílal telefon přes BLE.

> ⛔⛔ **TOHLE TĚLO SE SDÍLÍ S `POST /batch`** (klíč `current`, v2.4 —
> **sekce 3c**). Skládá ho **jediná** funkce
> `backend/routers/garmin_ciq.py::build_current_payload`; endpoint už jen
> překládá její výsledek na HTTP status. ⛔ **Kdokoli tady mění pole, mění
> ho zároveň v odpovědi na dávku — a musí to tak zůstat.** Dvě cesty ke
> stejnému číslu se rozejdou a nikdo pak nepozná, které z nich lže; tenhle
> typ chyby v projektu už byl (**AUD8-004**). Odůvodnění a testy → sekce 3c,
> blok „⛔⛔ Jedno tělo, dvě cesty".

```http
GET /api/v1/garmin-ciq/current
Authorization: Bearer <device token>
```

**200:**
```json
{
  "glucose": 6.4,
  "unit": "mmol/L",
  "trend": "rising",
  "trend_arrow": "↗",
  "measured_ago_s": 132,
  "iob_u": 3.2,
  "iob_measured_ago_s": 45,
  "server_time": 1756200240,
  "stale": false,

  "low_threshold": 3.9,
  "high_threshold": 10.0,
  "stats": {
    "window_h": 24,
    "tir": 68.4,
    "below": 6.2,
    "tbr": 6.2,
    "tar": 25.4,
    "avg": 7.8,
    "avg_window_h": 24,
    "count": 271
  }
}
```

| Pole | Poznámka |
|---|---|
| `unit` | **`mmol/L` nebo `mg/dL` podle profilu uživatele.** ⚠️ Hodinky jednotku **nepřepočítávají** — jen zobrazí, co přijde, včetně popisku. Tester s mg/dL nesmí vidět mmol/L. |
| `trend` | `rising_fast`, `rising`, `flat`, `falling`, `falling_fast`, `unknown` |
| `measured_ago_s` | jak stará je hodnota **v okamžiku odpovědi** |
| `stale` | `true`, když je hodnota starší než práh čerstvosti |

### ⭐ Prahy a statistiky (v1.7)

| Pole | Typ | Poznámka |
|---|---|---|
| `low_threshold` | float | Dolní mez **cílového rozmezí uživatele** (`user_profiles.target_low`, výchozí 3.9). ⛔ **Prahy se nesmí drátovat do hodinek** — widget barví podle JEHO rozmezí, ne podle ADA průměru. |
| `high_threshold` | float | Horní mez (`user_profiles.target_high`, výchozí 10.0). |
| ⚠️ **jednotka prahů** | | Prahy i `stats.avg` chodí **ve stejné jednotce jako `glucose`**. Při `unit = "mg/dL"` přijde `70` / `180`, ne `3.9` / `10.0`. Porovnat 3,9 s hodnotou v mg/dL by obarvilo úplně všechno. |
| `stats` | objekt \| **`null`** | ⛔ **`null` = MÁLO DAT**, ne „nula procent". Widget na to napíše „nedostupne". Viz níž. |
| `stats.window_h` | int | Délka okna (dnes vždy `24`). ⛔ TIR bez uvedeného okna je nesdělitelné číslo — widget ho ukázat nemusí, ale **musí ho dostat**, aby šlo popisek doplnit, až bude místo. |
| `stats.tir` | float (%) | Čas v cíli: `low_threshold ≤ v ≤ high_threshold`. |
| ⭐ `stats.below` | float (%) | **v1.9** — čas **pod cílem uživatele**: `v < low_threshold`. ⭐ **Tohle patří do trojice sloupců**, protože `below + tir + tar` je rozdělení celku (= 100 %). Při výchozím cíli (3,9) je shodné s `tbr`. |
| `stats.tbr` | float (%) | Čas **klinicky nízko**. ⚠️ **FIXNÍ klinický práh 3,9 mmol/L (70 mg/dL)**, NE `low_threshold` — „nízko" je klinická událost, ne osobní preference (ATTD 2019). Report to má stejně. ⛔ **NEPATŘÍ do rozdělení celku** — viz níž. |
| `stats.tar` | float (%) | Čas vysoko: `v > high_threshold`. |
| `stats.avg` | float | Průměrná glykémie za okno, v jednotce `unit`. |
| `stats.avg_window_h` | int | Okno **průměru**. Dnes vždy `== window_h`; widget podle něj popisuje řádek („Prumer 24 h"). ⚠️ Kdyby se někdy chtěl kratší průměr (`NAVRH-UI-WIDGET-V2.md` mluvil o 4 h), změní se **tohle** pole, ne `window_h`. |
| `stats.count` | int | Kolik měření se do výpočtu **skutečně** započítalo (po filtru kvality a po výběru zdroje). ⚠️ Bez tohohle čísla se procentům nedá věřit. ✅ **Widget ho od 1.5.0 čte** (řádek „Pocet mereni" na stránce 2/9). |

#### ⛔⛔ DVĚ TROJICE — a jen jedna je „rozdělení celku"

> **Reálný nález 2026-08-27.** Hodinky ukázaly `17 % nizko · 88 % v cili ·
> 0 % vysoko` = **105 %**. Nebyla to chyba výpočtu ani přenosu: `tbr` má
> **fixní** práh 3,9, `tir` začíná na prahu **pacienta**, a ten měl cíl
> začínající pod 3,9 → hodnoty mezi `low_threshold` a 3,9 se započítaly
> **dvakrát**. Dřívější znění téhle sekce („nemusí dát 100 % a je to
> správně") popisovalo **výpočet** správně, ale svádělo **displej** k tomu,
> aby ta čísla postavil vedle sebe jako rozdělení celku.

**Rozdělení celku (to, co jde do sloupců):**

```
below + tir + tar = 100 %          ← všechna tři z prahů PACIENTA
```

**Klinická pásma (samostatné údaje, ⛔ ne do sloupců):**

```
tbr = čas pod 3,9 mmol/L           ← FIXNÍ konsenzuální práh (ATTD 2019)
```

* `low_threshold` **pod** 3,9 → `tbr` a `tir` se **překrývají** (součet přes 100 %),
* `low_threshold` **nad** 3,9 → mezi 3,9 a `low_threshold` je **díra** (součet pod 100 %),
* `low_threshold` **rovno** 3,9 → `below == tbr` a obojí vychází stejně.

⛔ Widget proto **nesmí** jedno pásmo dopočítávat z ostatních
(`100 - tir - below`) — ani „dorovnávat" zaokrouhlení.
⚠️ Tři procenta zaokrouhlená na celá čísla můžou dát 99 nebo 101; to je
zaokrouhlení, ne chyba definice. Systematických „105 %" se to netýká.
**Report kreslí od 2026-08-27 přesně tutéž trojici** (pruh „Cas v rozmezich"),
takže se zápěstí a dokument pro lékařku nerozejdou.

#### ⛔ Kdy přijde `stats: null`

* uživatel má v okně **méně než 12 použitelných měření** (≈ hodina
  pětiminutového CGM) — nová instalace, čerstvě nasazený senzor, dlouhý výpadek,
* nebo tolik jich nemá **vítězný senzor** (viz „dva senzory" níž).

⛔ **Nikdy se místo toho neposílají nuly.** „0 % času v cíli" je tvrzení — a u
nového uživatele lež, která na displeji vypadá stejně jako katastrofa.
⚠️ `low_threshold` / `high_threshold` chodí **i tehdy**, aby widget uměl obarvit
aktuální hodnotu, i když statistiky nemá.

### ⚠️⛔ Konzistence s reportem — TOHLE SE NESMÍ ROZEJÍT

Statistiky na zápěstí počítá `backend/services/cgm_window_stats.py` a **volá
tytéž funkce jako report pro lékaře** (`routers/export_report.py`):

| Co | Sdílená funkce | Proč |
|---|---|---|
| definice pásem (TIR/TBR/TAR + `below_target`) | `services.glucose_stats.glucose_band_percentages` | jedna definice pro report, obrazovku Statistiky v appce i hodinky |
| ⭐ **rozdělení celku** | tatáž funkce, klíč `below_target` | hodinky i report kreslí `below + tir + tar`; ⛔ nikdy `tbr + tir + tar` |
| průměr | `services.glucose_stats.mean_sd_cv` | totéž |
| ⭐ filtr kvality | `services.cgm_ingest_guard.stats_exclusion_clause` | fantomové hodnoty (senzor mimo tělo, po expiraci, ve warm-upu) se **nepočítají** — přesně jako v reportu |
| prahy | `user_profiles.target_low` / `target_high` | rozmezí PACIENTA, ne konstanta v kódu |
| ostatní filtry | `source NOT IN ('manual','mock')`, bez kalibrací, bez smazaných | shodné s reportovým `CGM_SENSOR_ONLY` |

⛔ **PROČ TO JE TAK NAPSANÉ.** Kdyby hodinky ukázaly jiný TIR než dokument,
který jde doktorce, je to **horší, než kdyby neukazovaly nic**: pacient přijde
na kontrolu s číslem, které v kartě není, a nikdo nepozná, které z nich lže.
**Tenhle přesný typ chyby v projektu už byl** — nález **AUD8-004**: denní karta
reportu počítala TIR z fixních prahů 3,9–10,0, zatímco headline z prahů
pacienta. Dvě čísla, jeden dokument.

⛔ Proto **není** `/current` postavený na jednom agregačním SQL dotazu
(`COUNT(*) FILTER (WHERE value BETWEEN …)`), i když by to bylo o něco levnější:
znamenalo by to napsat definici TIR podruhé, v SQL. Ušetřené milisekundy
nestojí za druhou definici.

⛔ **Nikdy nepočítat pásma na hodinkách** — ani „z posledních N hodnot, které
mám v bufferu". Widget dostává hotová procenta a jen je zobrazuje.

#### Dva senzory naráz

Když v okně běžel Libre (~1 čtení/min) i Dexcom (~1/5 min), **statistiky se
počítají z jednoho z nich**, ne ze slitiny — hustší zdroj by TIR přetáhl k sobě.
Vybírá je tatáž arbitráž jako v reportu (`export_report._resolve_cgm_sources`,
normalizuje na kadenci zdroje). 📌 Zbytkový rozdíl: report na dlouhém období
umí období **rozřezat na segmenty** podle toho, který senzor kdy „vlastnil"
data; 24h okno bere vítěze celé. Při jediném aktivním senzoru (běžný stav) je
výsledek identický.

### Výkon

Jeden `SELECT` krytý indexem `ix_glucose_readings_user_timestamp`
(`user_id, timestamp`), 288–1440 řádků za okno; levnější položka odpovědi než
IOB, které `/current` počítá tak jako tak. Nad tím **60s cache** v procesu —
⚠️ ne kvůli kadenci 5 min (do té se netrefí), ale kvůli dvojím voláním těsně za
sebou (background service po dávce + otevřený widget, retry po timeoutu BLE,
druhé zařízení). **TTL 60 s** proto, že nejhustší zdroj (Libre) stihne za tu
dobu přidat nejvýš jedno čtení → posun TIR ≤ 0,35 p. b.; delší TTL by už
dokázalo zamlčet, že pacient půl hodiny stoupá.

### Zpětná kompatibilita

Všechna nová pole jsou **volitelná a aditivní**. Monkey C neznámé klíče v JSON
slovníku ignoruje, takže server jde nasadit dřív než hodinky. ⚠️ Widget musí
naopak počítat s tím, že **`stats` i prahy můžou chybět** (starší server,
`null` při málu dat) — a v tom případě zobrazit „nedostupne", ne nulu.

### ⛔ Bezpečnostní pravidla pro zobrazení

1. **Když `stale = true`, hodinky NESMÍ ukázat číslo jako aktuální.** Buď ho
   schovají, nebo výrazně označí. Zastaralá glykémie tvářící se jako čerstvá je
   horší než žádná.
2. **Hodinky nikdy nealarmují.** Alarmy zůstávají výhradně na telefonu — ten má
   spolehlivé doručení, dedup a per-source bránu. Widget je **displej, ne budík**.
3. **IOB je informativní.** ⛔ Nikdy z něj na hodinkách nepočítat dávku.
4. **`204 No Content`**, když uživatel nemá žádná čerstvá CGM data — hodinky
   ukážou pomlčku, ne nulu.
5. ⭐ **Statistiky jsou informativní displej, ne klinický výstup.** Klinický
   dokument je report. Proto je i práh „dost dat" (12 měření) záměrně měkčí než
   klinické kritérium (ATTD: ≥ 70 % pokrytí ze 14 dnů) — po výměně senzoru by
   tvrdý práh nechal hodinky němé půl dne. Poctivost drží `stats.count`.
6. ⛔ **Ze statistik nesmí vzniknout alarm ani dávka.** Hodinky jsou displej,
   ne budík — nízké TIR není důvod cokoli spouštět.

---

## Chování hodinek při výpadku

```
senzory měří průběžně
      ↓
SensorHistory (Garmin)
      ↓  ~každých 5 min: přečti VŠE od kurzoru
lokální buffer v Application.Storage
      ↓  jedna dávka
server (idempotentní)
      ↓  potvrzení + cursor
posun kurzoru
```

| Situace | Co se stane |
|---|---|
| server neodpoví | dávka zůstane v bufferu, kurzor **se neposune**, zkusí se příště |
| buffer přeteče | zahodí se **NEJSTARŠÍ** vzorky (čerstvá data mají přednost) |
| vzorek starší 48 h | zahodí se bez odeslání |
| token neplatný (401) | ⚠️ **hodinky ukážou „Znovu spárovat"** a přestanou zkoušet — dnes při tom jen tiše selhávaly |

⚠️ **Buffer má tvrdý strop** (návrh 500 vzorků). Connect IQ má omezenou paměť
a přeplněné `Application.Storage` shodí aplikaci.

---

## Co zůstává na serveru k dořešení

- [ ] **B1 — device token bez revokace.** Dnes `routers/auth.py:362` vydá 365denní
      JWT bez `jti` a bez záznamu v DB → **nejde odvolat ani změnou hesla**.
      Pro publikaci v obchodě je to blokátor. Párování kódem to samo neřeší —
      potřebuje evidenci vydaných device tokenů a možnost je zneplatnit.
- [x] Rate limit na `/pair` (viz výše) — hotovo, 5 / 15 min na IP
- [ ] Retence `garmin_realtime_readings` už existuje (365 dní), ověřit, že nové
      metriky spadnou pod ni taky

### ⛔ Otočené párování (v1.3) — co ZBÝVÁ mimo server

Server (sekce 2b) je hotový a otestovaný. **Nasadit se to ale samo nespáruje:**

- [ ] **Widget** (`garmin-widget/source/GlucoBitePairing.mc`) pořád jede na
      STARÉ cestě přes App Settings. Musí se přepsat na `/pair-init` →
      zobrazit kód na displeji → `/pair-poll` ve smyčce (á 5 s, dokud kód
      platí). ⚠️ Pozor na pravidlo „nikdy dva souběžné requesty" z W10.
      ⚠️ Rozdělení claimu na lookup + confirm se widgetu **netýká** — pro něj
      se nezměnilo nic, jen `202 pending` může trvat o dialog déle.
- [ ] ⛔ **Mobilní appka — ROZBITÁ, dokud se nepřepíše.**
      `mobile/lib/data/remote/garmin_pair_api_client.dart` volá **zrušený**
      `/pair-claim` → dostane **404**. Nutná změna (v1.3):
      1. `claimPairCode(code)` rozdělit na
         `lookupPairCode(code)` → `POST /garmin-ciq/pair-lookup`
         s tělem `{"code": …}`, odpověď
         `{device_model, expires_in_seconds, pairing_id}`,
      2. **teprve po** potvrzení dialogu zavolat
         `confirmPairCode(code, pairingId)` → `POST /garmin-ciq/pair-confirm`
         s tělem `{"code": …, "pairing_id": …}`, odpověď `{device_model}`,
      3. `garmin_pair_page.dart`: `_submit()` volá **lookup**, dialog zůstává
         beze změny, větev „Ano" nově volá **confirm**; větev „Zrušit" už
         **nemusí** uživatele posílat odpojovat zařízení — na serveru se
         opravdu nic nestalo (ta poznámka v kódu se dá smazat),
      4. hlášky: `400` u obou kroků = „Kód neplatí nebo vypršel. Nechte si na
         hodinkách zobrazit nový." (týká se i vypršení mezi dialogem
         a potvrzením), `429` = „Příliš mnoho pokusů, zkuste to za chvíli.".
      ⛔ **Dialog s modelem hodinek zůstává povinný** (viz varování
      o podstrčeném kódu výš); bez něj se nová cesta nesmí vypustit.
- [ ] **Migrace 0077** spustit na serveru (⚠️ maže rozdělaná párování —
      záměrně, viz docstring migrace).
- [x] ✅ **Widget volá `/unpair`** (v1.8, sekce 2b-5) — hotovo 2026-08-27,
      `CHANGELOG-GARMIN.md` **W21**. Fire-and-forget, `401` = úspěch,
      `Storage` se čistí i při chybě. ⚠️ Request odchází **po** lokálním
      smazání (token z kopie) — jinak by mu úklid vzal zámek `pair_busy`.
      ⚠️⚠️ **Nepřeloženo** (bez SDK) → ověřit na hodinkách: po „Odparovat"
      musí v serverovém logu být `garmin_ciq.unpaired` a widget se musí
      normálně spárovat znovu.

---

## Otevřené otázky k ověření NA ZAŘÍZENÍ

- [ ] Kolik vzorků reálně vrátí `SensorHistory` na Venu Sq 2 pro každou metriku?
      Research říká, že se to **liší podle modelu a metriky** a Garmin nic negarantuje.
- [ ] Projde dávka 200 vzorků přes BLE za rozumný čas při 400–800 B/s?
- [ ] Jak často background service reálně dostane slot? (`registerForTemporalEvent`
      **není záruka přesného intervalu** — research to zdůrazňuje.)
