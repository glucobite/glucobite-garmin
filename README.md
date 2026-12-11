# GlucoBite pro hodinky Garmin (widget a ciferník)

> **GlucoBite je aplikace ve vývoji. Sestavujete si ji a používáte na vlastní odpovědnost.**
>
> Widget ani ciferník **nejsou alarm** — alarmy jsou v telefonu (aplikace GlucoBite) a v oficiální aplikaci vašeho senzoru.

## Co to je

Volitelný doplněk k aplikaci GlucoBite: **widget** a **ciferník** pro hodinky Garmin, které ukazují glykémii a aktivní
inzulin z **vašeho vlastního** serveru GlucoBite. Server a aplikace jsou v repozitáři **`glucobite`**
(<https://github.com/glucobite/glucobite>).

Toto vydání patří k **Sestavě 1.0.0**: widget **1.31.0**, ciferník **0.3.0**.

- ⌚ **Widget:** glykémie se šipkou trendu, aktivní inzulin (IOB), čas od posledního bolusu, graf a stáří dat;
  karta v přehledu (glance).
- 🕒 **Ciferník:** čas a datum, glykémie se šipkou a změnou, graf s cílovým pásmem, IOB s časem od bolusu, stáří dat,
  tep / kroky / baterie. Data bere z widgetu — bez widgetu na hodinkách ukáže „chybí widget“.

| Část | Složka |
|---|---|
| ⌚ widget | `garmin-widget/GlucoBiteWidget/` |
| 🕒 ciferník | `garmin-cifernik/GlucoBiteFace/` |
| 🧰 skript pro sestavení na Windows | `scripts/sestav-hodinky.ps1` |
| 📘 návod krok za krokem | [`docs/navody/hodinky-sestaveni/NAVOD.md`](docs/navody/hodinky-sestaveni/NAVOD.md) |
| 📋 podporované hodinky | [`docs/MATICE-HODINEK-GARMIN.md`](docs/MATICE-HODINEK-GARMIN.md) |

## Podporované hodinky

- Manifest widgetu i ciferníku obsahuje **69 modelů** (hodinky s Connect IQ 5.0 a novějším, od generace Venu Sq 2).
  Všechny jsou přeložené a vykreslené v simulátoru Connect IQ SDK 9.2.0 s vymyšlenými daty.
- Na fyzických hodinkách je widget 1.31.0 s ciferníkem 0.3.0 ověřený na **vívoactive 6**; starší verze běžely i na
  **Venu Sq 2**. Ostatní modely jsou ověřené jen v simulátoru, ne na fyzických hodinkách.
- Přesný seznam a výhrady pro jednotlivé modely: [`docs/MATICE-HODINEK-GARMIN.md`](docs/MATICE-HODINEK-GARMIN.md).

## Jak začít

1. Mějte běžící server GlucoBite a aplikaci v telefonu (repozitář `glucobite`).
2. Postupujte podle [návodu](docs/navody/hodinky-sestaveni/NAVOD.md) — vlastní vývojářský klíč, vlastní sestavení,
   nahrání do hodinek a spárování kódem.
3. ⛔ Hotové soubory `.prg` projekt nedistribuuje a aplikace není v obchodě Connect IQ — widget i ciferník si sestavíte
   sami ze zdrojového kódu.

## Pravidla a licence

- 📜 **Licence:** kód **GPL-3.0-or-later** ([LICENSE](LICENSE)), návod a obrázky **CC BY-SA 4.0**
  ([LICENSES/](LICENSES/)). Podrobnosti: [LICENSE-PLAN.md](LICENSE-PLAN.md).
- 🧾 [NOTICE](NOTICE) · 🏷️ název a logo: [TRADEMARK.md](TRADEMARK.md) · 🔐 zranitelnosti: [SECURITY.md](SECURITY.md)
- 🤝 Přispívání, kodex chování a podpora platí stejně jako v repozitáři `glucobite` (CONTRIBUTING, CODE_OF_CONDUCT, SUPPORT).
- 📮 Kontakt: `lukas@glucobite.app`

---

### English

> **GlucoBite is an application in development. You build it and use it at your own risk.**

Optional Garmin watch widget (1.31.0) and watch face (0.3.0) for GlucoBite, part of **Sestava 1.0.0**, showing glucose
and insulin on board from **your own** GlucoBite server (server and app: repository `glucobite`). They are **not an
alarm** — alarms are in the phone and in your sensor's official app. The manifest lists 69 watch models, all checked in
the Connect IQ simulator; on physical watches this release is verified on vívoactive 6 (older versions also on
Venu Sq 2). Build them yourself with your own developer key using `scripts/sestav-hodinky.ps1` and the guide in
`docs/navody/hodinky-sestaveni/NAVOD.md` (Czech). No pre-built `.prg` files are distributed and the app is not in the
Connect IQ Store. **Licence:** code GPL-3.0-or-later (see `LICENSE`), guide and images CC BY-SA 4.0.
Contact: `lukas@glucobite.app`.
