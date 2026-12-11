"""⌚ RUN4-NAVOD — BFU skript ``scripts/sestav-hodinky.ps1`` (30. 10. 2026).

PROČ TENHLE SOUBOR EXISTUJE
---------------------------
GlucoBite Open: člověk mimo projekt si má na Windows sestavit **widget i ciferník**
jedním skriptem (příručka 05 „Jak psát návody“, kap. 5) podle návodu
``docs/navody/hodinky-sestaveni/NAVOD.md``. Skript:

* vypisuje kódy kroků ``[K1-NASTROJE]`` … ``[K8-HOTOVO]`` (stejné jako návod),
* ⛔ nikdy nepoužije klíč majitele ``garmin-widget/GlucoBiteWidget/developer_key``,
* vyrobí **vlastní** klíč a **vlastní** ID mimo repo (``%USERPROFILE%\\.glucobite-hodinky``),
* překládá **kopii** projektu v ``hodinky-vystup\\`` (v ``.gitignore``),
* hlídá paměť pozadí widgetu (G6 ≤ 30 500 B, „nevím“ = STOP),
* při chybě i na konci zapíše ``diagnostika.txt`` **bez tajemství**.

Testy: statika nad textem ``.ps1`` + **dílčí funkce** v PowerShellu přes
``-JenFunkce`` (dot-source) nad falešnými vstupy v ``tmp_path``.
⛔ Žádný build, ⛔ SDK se nevolá (kromě K1 detekce v testu STOP), ⛔ klíč majitele se nečte.
Dnes spadne (skript neexistuje) → po RUN4-NAVOD projde.

    python -m pytest --noconftest -q backend/tests/test_sestav_hodinky_2026_10_30.py
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

_KOREN = Path(__file__).resolve().parents[2]
_SKRIPT = _KOREN / "scripts" / "sestav-hodinky.ps1"
_WIDGET = _KOREN / "garmin-widget" / "GlucoBiteWidget"
_FACE = _KOREN / "garmin-cifernik" / "GlucoBiteFace"
_GITIGNORE = _KOREN / ".gitignore"
_NAVOD = _KOREN / "docs" / "navody" / "hodinky-sestaveni" / "NAVOD.md"
_SCREENY = _KOREN / "docs" / "navody" / "hodinky-sestaveni" / "SCREENSHOTY-PRO-MAJITELE.md"
_PRIRUCKA15 = _KOREN / "docs" / "prirucka" / "15-SESTAV-SI-APK-WIDGET-CIFERNIK.md"
#: K7-14 (Den D, 5. 11. 2026): verejny klon glucobite-garmin nema interni dokumenty (SCREENSHOTY,
#: prirucka 15) ani nastroj exportu. Tam se totez overi verejnymi prostredky (ne preskocenim).
_VEREJNY_KLON = not (_KOREN / "tools" / "export" / "export.py").is_file()

_KODY = [
    "K1-NASTROJE",
    "K2-SERVER",
    "K3-MODEL",
    "K4-KLIC",
    "K5-ID",
    "K6-SESTAVENI",
    "K7-PAMET",
    "K8-HOTOVO",
]


def _text(p: Path) -> str:
    if not p.exists():
        pytest.fail(f"Chybí {p} — ⛔ test se nesmí přeskočit.")
    return p.read_text(encoding="utf-8")


def _kod() -> str:
    """Jen vykonávané řádky (⛔ komentáře ``#`` a blok nápovědy ``<# … #>``)."""
    t = re.sub(r"(?s)<#.*?#>", "", _text(_SKRIPT))
    return "\n".join(r for r in t.splitlines() if not r.lstrip().startswith("#"))


def _powershell() -> str | None:
    # K-R4N-1 (KONTROLA-RUN4-NAVOD): jako test_bu_build_apk_appid_l10n_adresa_2026_10_29.py:46
    return shutil.which("powershell") or shutil.which("pwsh")


_BEZ_PS = pytest.mark.skipif(_powershell() is None, reason="❔ PowerShell na stroji není — ověří se na PC")
_JEN_WIN = pytest.mark.skipif(sys.platform != "win32", reason="❔ Windows cesty — ověří se na PC")


def _ps(telo: str, timeout: int = 180) -> str:
    """Dot-source skriptu s ``-JenFunkce`` a spuštění ``telo``; vrátí stdout."""
    _text(_SKRIPT)
    prikaz = f"$ErrorActionPreference = 'Stop'; . '{_SKRIPT}' -JenFunkce; {telo}"
    r = subprocess.run(
        [_powershell(), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", prikaz],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )
    assert r.returncode == 0, f"PowerShell selhal ({r.returncode}):\n{r.stdout}\n{r.stderr}"
    return r.stdout.strip()


def _manifest_id(proj: Path) -> str:
    m = re.search(r'<iq:application\b[^>]*?\sid="([^"]*)"', (proj / "manifest.xml").read_text(encoding="utf-8"))
    assert m
    return m.group(1).lower()


# ─────────────────────────────────────────────────────────── statika ───
def test_skript_existuje_a_je_ciste_ascii_2026_10_30() -> None:
    _text(_SKRIPT)
    spatne = [i for i, b in enumerate(_SKRIPT.read_bytes()) if b > 127]
    assert not spatne, f"⛔ sestav-hodinky.ps1 není čistě ASCII (bajt {spatne[:5]})"


@_BEZ_PS
def test_powershell_parser_nula_chyb_2026_10_30() -> None:
    _text(_SKRIPT)
    r = subprocess.run(
        [
            _powershell(), "-NoProfile", "-NonInteractive", "-Command",
            "$e=$null;$t=$null;[void][System.Management.Automation.Language.Parser]::ParseFile("
            f"'{_SKRIPT}',[ref]$t,[ref]$e); $e.Count",
        ],
        capture_output=True, text=True, timeout=60,
    )
    assert r.stdout.strip() == "0", f"⛔ parser hlásí chyby: {r.stdout} {r.stderr}"


def test_kody_kroku_k1_az_k8_v_poradi_2026_10_30() -> None:
    kod = _kod()
    pozice = []
    for k in _KODY:
        m = re.search(rf"^Krok '{k}' ", kod, re.M)
        assert m, f"⛔ skript nevypisuje krok [{k}]"
        pozice.append(m.start())
    assert pozice == sorted(pozice), "⛔ kroky K1–K8 nejsou v pořadí"
    assert 'Write-Host "[$Kod] $Text"' in kod, "⛔ kód kroku se nevypisuje v hranatých závorkách"
    assert '"  STOP [$kod] $Text"' in kod, "⛔ STOP neobsahuje kód kroku"


def test_klic_jen_vlastni_nikdy_majitele_2026_10_30() -> None:
    kod = _kod()
    # monkeyc dostává JEN klíč z K4 (Zajisti-Klic v -Domov), nikdy cestu ke klíči majitele
    assert re.search(r"-y \$KlicSoubor\b", kod), "⛔ monkeyc nedostává klíč přes $KlicSoubor"
    assert "-KlicSoubor $klic.Cesta" in kod
    assert not re.search(r"-y\s+\S*developer_key\b", kod), "⛔ -y vede přímo na developer_key"
    assert "$KlicMajitele" in kod and "Test-KlicCesta" in kod
    # klíč majitele se nehashuje ani nečte
    assert not re.search(r"(Get-FileHash|ReadAll\w*|Get-Content)[^\n]*\$KlicMajitele", kod)


def test_zadna_sit_git_ani_evidence_2026_10_30() -> None:
    kod = _kod()
    for zakaz in ("Invoke-WebRequest", "Invoke-RestMethod", "WebClient", "Start-BitsTransfer", "EVIDENCE-BUILDU", "CHANGELOG-"):
        assert zakaz not in kod, f"⛔ skript obsahuje {zakaz}"
    assert not re.search(r"(^|[\s&;(])git(\.exe)?['\"]?\s+(add|commit|push|pull|checkout|reset|switch|status)\b", kod, re.M)
    assert "Uklid-Java" in kod and "Remove-Item Env:JAVA_TOOL_OPTIONS" in kod, "⛔ chybí úklid JAVA_TOOL_OPTIONS"


def test_gitignore_hodinky_vystup_2026_10_30() -> None:
    radky = [r.strip() for r in _text(_GITIGNORE).splitlines()]
    assert "/hodinky-vystup/" in radky, "⛔ hodinky-vystup/ (prg, kopie s adresou serveru) není v .gitignore"


# ─────────────────────────────────────────────────────── funkce (PS) ───
@_BEZ_PS
def test_tvar_adresy_serveru_2026_10_30() -> None:
    pripady = {
        "https://server.example.org": (False, True),
        "https://server.example.org:8443": (False, True),
        "https://server.example.org/": (False, False),
        "https://server.example.org/api": (False, False),
        "http://server.example.org": (False, False),
        "https://glucobite.example": (False, False),
        "https://localhost": (False, False),
        "https://127.0.0.1:18765": (False, False),
        "https://10.0.2.2": (False, False),
        "https://" + "a" * 61 + ".cz": (False, False),
        "http://127.0.0.1:18765": (False, False),
        "http://127.0.0.1:18765|z": (True, True),
        "http://127.0.0.1:9999|z": (True, False),
        "https://server.example.org\n": (False, False),
    }
    vstup = json.dumps([[k.split("|")[0], z] for k, (z, _) in pripady.items()])
    out = _ps(
        f"$v = '{vstup}' | ConvertFrom-Json; "
        "@($v | ForEach-Object { [string]::IsNullOrEmpty((Test-AdresaServeru $_[0] ([bool]$_[1]))) }) | ConvertTo-Json -Compress"
    )
    vysl = json.loads(out)
    for (k, (_, ocek)), ok in zip(pripady.items(), vysl):
        assert ok == ocek, f"⛔ adresa {k!r}: čekám {'OK' if ocek else 'STOP'}"


@_BEZ_PS
def test_maskovani_adresy_2026_10_30() -> None:
    out = _ps(
        "@((Maskuj-Adresu 'https://glucobite-tajny.example.org'), (Maskuj-Adresu 'https://api.server.example.net:8443'),"
        " (Maskuj-Adresu 'https://192.168.1.5'), (Maskuj-Adresu '')) | ConvertTo-Json -Compress"
    )
    a, b, c, d = json.loads(out)
    assert a == "https://g***.org"
    assert b == "https://a***.net"
    assert c == "https://1***"
    assert "tajny" not in a and "muj-server" not in b and "168" not in c
    assert d == "(nezadana)"


@_BEZ_PS
def test_parse_verze_javy_2026_10_30() -> None:
    out = _ps(
        "@((Parse-VerzeJavy 'openjdk version \"25.0.3\" 2026-04-21 LTS'), (Parse-VerzeJavy 'java version \"1.8.0_402\"'),"
        " (Parse-VerzeJavy 'openjdk version \"17\" 2021-09-14'), (Parse-VerzeJavy 'nic')) | ConvertTo-Json -Compress"
    )
    assert json.loads(out) == [25, 8, 17, 0]


@_BEZ_PS
def test_seznam_modelu_z_manifestu_2026_10_30() -> None:
    for proj in (_WIDGET, _FACE):
        t = re.sub(r"(?s)<!--.*?-->", "", (proj / "manifest.xml").read_text(encoding="utf-8"))
        ocek = re.findall(r'<iq:product\s+id="([A-Za-z0-9_]+)"\s*/>', t)
        out = _ps(f"Nacti-Modely '{proj / 'manifest.xml'}' | ConvertTo-Json -Compress")
        assert json.loads(out) == ocek, f"⛔ Nacti-Modely nesedí s <iq:products> v {proj.name}"
        assert "fenix9pro43mm" in ocek and "venusq2" in ocek
        assert not any(m.startswith("instinct3solar") or m.startswith("instincte") for m in ocek)


@_BEZ_PS
@_JEN_WIN
def test_cesta_klice_majitel_repo_stop_tmp_ok_2026_10_30(tmp_path: Path) -> None:
    pripady = [
        (_WIDGET / "developer_key", False),
        (_WIDGET / "developer_key.UNIKLY-2026-08-25", False),
        (_KOREN / "garmin-cifernik" / "klic.der", False),
        (_KOREN / "docs" / "developer_key.der", False),
        (_KOREN / "hodinky-vystup" / "developer_key.der", False),
        (tmp_path / ".glucobite-hodinky" / "developer_key.der", True),
    ]
    telo = "@(" + ", ".join(f"[string]::IsNullOrEmpty((Test-KlicCesta '{p}'))" for p, _ in pripady) + ") | ConvertTo-Json -Compress"
    vysl = json.loads(_ps(telo))
    for (p, ocek), ok in zip(pripady, vysl):
        assert ok == ocek, f"⛔ Test-KlicCesta {p}: čekám {'OK' if ocek else 'STOP'}"


@_BEZ_PS
def test_vlastni_id_vygeneruje_a_pak_nemeni_2026_10_30(tmp_path: Path) -> None:
    soubor = tmp_path / "nastaveni.json"
    idw, idf = _manifest_id(_WIDGET), _manifest_id(_FACE)
    telo = (
        f"$s = '{soubor}'; $n = Nacti-Nastaveni $s; $r = Zajisti-Id -Nast $n -IdWidgetuMajitele '{idw}' -IdCifernikuMajitele '{idf}'; "
        "Uloz-Nastaveni $s $n; $n2 = Nacti-Nastaveni $s; $r2 = Zajisti-Id -Nast $n2 -IdWidgetuMajitele "
        f"'{idw}' -IdCifernikuMajitele '{idf}'; "
        "@{ a = $n; r = $r; b = $n2; r2 = $r2 } | ConvertTo-Json -Compress -Depth 4"
    )
    v = json.loads(_ps(telo))
    uuid = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
    a, b = v["a"], v["b"]
    assert uuid.match(a["widget_id"]) and uuid.match(a["cifernik_id"])
    assert a["widget_id"] != a["cifernik_id"]
    assert a["widget_id"] != idw and a["cifernik_id"] != idf, "⛔ vlastní ID = ID majitele"
    assert v["r"]["Chyba"] == "" and sorted(v["r"]["Nove"]) == ["cifernik_id", "widget_id"]
    assert (b["widget_id"], b["cifernik_id"]) == (a["widget_id"], a["cifernik_id"]), "⛔ uložené ID se změnilo"
    assert v["r2"]["Nove"] in ([], None, "")
    # ID majitele v nastavení = STOP
    soubor.write_text(json.dumps({"verze": 1, "widget_id": idw, "cifernik_id": ""}), encoding="utf-8")
    out = _ps(
        f"$n = Nacti-Nastaveni '{soubor}'; (Zajisti-Id -Nast $n -IdWidgetuMajitele '{idw}' -IdCifernikuMajitele '{idf}').Chyba"
    )
    assert "majitele" in out


@_BEZ_PS
@_JEN_WIN
def test_kopie_projektu_s_vlastnim_id_a_adresou_repo_beze_zmeny_2026_10_30(tmp_path: Path) -> None:
    mf = _WIDGET / "manifest.xml"
    pred = hashlib.sha256(mf.read_bytes()).hexdigest()
    server_mc = _WIDGET / "source" / "GlucoBiteServer.mc"
    server_mc_pred = server_mc.exists()
    cil = tmp_path / "prace" / "widget"
    moje_id = "11111111-2222-4333-8444-555555555555"
    out = _ps(
        f"$script:PraceKoren = '{tmp_path / 'prace'}'; "
        f"Priprav-Projekt -Zdroj '{_WIDGET}' -Cil '{cil}' -Id '{moje_id}' -ServerUrl 'https://test-server.example.org'"
    )
    assert out == "", f"⛔ Priprav-Projekt: {out}"
    t = (cil / "manifest.xml").read_text(encoding="utf-8")
    assert f'id="{moje_id}"' in t and _manifest_id(_WIDGET) not in t
    gen = (cil / "source" / "GlucoBiteServer.mc").read_text(encoding="utf-8")
    assert '"https://test-server.example.org/api/v1/garmin-ciq"' in gen and "@@" not in gen
    assert not (cil / "source" / "GlucoBiteServer.mc.sablona").exists()
    zakazane = [p.name for p in cil.rglob("*") if p.name.startswith("developer_key") or p.suffix in (".der", ".pem", ".key", ".prg")]
    assert not zakazane, f"⛔ v kopii je klíč / binárka: {zakazane}"
    assert not (cil / "bin").exists()
    # repo se nezměnilo
    assert hashlib.sha256(mf.read_bytes()).hexdigest() == pred
    assert server_mc.exists() == server_mc_pred, "⛔ skript zapsal GlucoBiteServer.mc do repa"
    # kopie mimo pracovní složku = odmítnuto
    out2 = _ps(
        f"$script:PraceKoren = '{tmp_path / 'prace'}'; "
        f"Priprav-Projekt -Zdroj '{_WIDGET}' -Cil '{tmp_path / 'jinde'}' -Id '{moje_id}' -ServerUrl 'https://x.example.org'"
    )
    assert "neni v pracovni slozce" in out2


def _prg(sekce: list[tuple[int, bytes]]) -> bytes:
    b = b"".join(t.to_bytes(4, "big") + len(d).to_bytes(4, "big") + d for t, d in sekce)
    return b + b"\0" * 32


@_BEZ_PS
def test_g6_pamet_pozadi_z_hlavicky_2026_10_30(tmp_path: Path) -> None:
    ok = tmp_path / "ok.prg"
    ok.write_bytes(_prg([(0x12345678, b"abcd"), (0xD000D00D, (7).to_bytes(4, "big") + (5972).to_bytes(4, "big") + (23836).to_bytes(4, "big"))]))
    velke = tmp_path / "velke.prg"
    velke.write_bytes(_prg([(0xD000D00D, b"\0" * 4 + (6803).to_bytes(4, "big") + (25530).to_bytes(4, "big"))]))
    nic = tmp_path / "nic.prg"
    nic.write_bytes(_prg([(0x12345678, b"abcd")]))
    out = _ps(f"@((Zmer-Pozadi '{ok}'), (Zmer-Pozadi '{velke}'), (Zmer-Pozadi '{nic}'), (Zmer-Pozadi '{tmp_path / 'neni.prg'}')) | ConvertTo-Json -Compress")
    a, b, c, d = json.loads(out)
    assert (a["Soucet"], a["Kod"], a["Data"], a["Chyba"]) == (29808, 23836, 5972, "")
    assert b["Soucet"] == 32333  # 1.28.0 — nad limitem 30 500
    assert c["Soucet"] == -1 and "NEVIM" in c["Chyba"]
    assert d["Chyba"], "⛔ nečitelný .prg musí být chyba, ne OK"
    kod = _kod()
    assert "$PrgBgLimit    = 30500" in _text(_SKRIPT)
    assert re.search(r"if \(\$g6\.Chyba\) \{[^}]*\n\s*Die ", kod), "⛔ G6 „nevím“ nevede na STOP"
    assert re.search(r"if \(\$g6\.Soucet -gt \$PrgBgLimit\) \{[^}]*\n\s*Die ", kod), "⛔ G6 nad limitem nevede na STOP"


@_BEZ_PS
@_JEN_WIN
def test_diagnostika_bez_tajemstvi_2026_10_30(tmp_path: Path) -> None:
    profil = os.environ.get("USERPROFILE", r"C:\Users\nekdo")
    telo = (
        "$st = [ordered]@{ Krok = 'K6-SESTAVENI'; Hlaska = 'STOP chyba na https://glucobite-tajny.example.org v "
        + profil.replace("'", "''")
        + "\\.glucobite-hodinky\\developer_key.der'; Model = 'fenix9pro43mm'; Server = 'https://glucobite-tajny.example.org';"
        " Zkusebna = $false; Java = 'openjdk version \"21\"'; Sdk = 'connectiq-sdk-win-9.2.0'; Openssl = 'x'; Klic = 'novy';"
        " Id = 'nove'; VerzeWidget = '1.31.0'; VerzeCifernik = '0.3.0'; Widget = ''; Cifernik = ''; Pozadi = '' }; "
        # Smysleny klic; hlavicka PEM slozena za behu, at zdrojak sam nevypada jako klic (tripwire T17 / gitleaks).
        "$pr = @('ERROR: x', '-----BEGIN " + "PRIVATE KEY-----', 'MIIJQgIBADANBgkqhkiG9w0BAQEFAASCCSwwggkoAgEAAoICAQ" + "A" * 150 + "', '-----END " + "PRIVATE KEY-----', 'host glucobite-tajny.example.org'); "
        f"Zapis-Diagnostiku -Slozka '{tmp_path}' -Stav $st -Vysledek 'CHYBA' -Preklad $pr"
    )
    p = Path(_ps(telo))
    assert p == tmp_path / "diagnostika.txt"
    t = p.read_text(encoding="utf-8")
    assert "K6-SESTAVENI" in t and "fenix9pro43mm" in t and "PowerShell:" in t and "Windows:" in t and "Java:" in t
    assert "https://g***.org" in t
    assert "glucobite-tajny" not in t, "⛔ plná adresa serveru v diagnostice"
    assert "BEGIN PRIVATE" not in t and "MIIJQ" not in t, "⛔ klíč v diagnostice"
    assert profil.lower() not in t.lower(), "⛔ cesta se jménem uživatele v diagnostice"
    jmeno = os.environ.get("USERNAME", "")
    if len(jmeno) >= 3:
        assert jmeno.lower() not in t.lower()


@_BEZ_PS
@_JEN_WIN
def test_beh_neplatna_adresa_konci_stop_s_kodem_a_diagnostikou_2026_10_30(tmp_path: Path) -> None:
    """Celý skript (bez buildu): neplatná adresa ⇒ exit 1, STOP s kódem kroku, diagnostika bez adresy.

    Na PC bez Connect IQ SDK skončí už v K1 — i to je správně (STOP s kódem + diagnostika).
    """
    _text(_SKRIPT)
    vystup = tmp_path / "vystup"
    r = subprocess.run(
        [
            _powershell(), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(_SKRIPT),
            "-Server", "http://zly-tajny-server.example.org", "-Model", "fenix9pro43mm",
            "-Domov", str(tmp_path / "domov"), "-Vystup", str(vystup), "-BezPruzkumnika",
        ],
        capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180,
    )
    assert r.returncode == 1, r.stdout + r.stderr
    assert re.search(r"STOP \[(K1-NASTROJE|K2-SERVER)\]", r.stdout), r.stdout
    t = (vystup / "diagnostika.txt").read_text(encoding="utf-8")
    assert "Vysledek:      CHYBA" in t
    assert "zly-tajny-server" not in t
    assert not (tmp_path / "domov" / "developer_key.der").exists(), "⛔ klíč se vyrobil před kontrolou adresy"
    assert not list(vystup.glob("*.prg"))


# ───────────────────────────────────────────────────────── dokumenty ───
def test_navod_ma_vsechny_casti_kroky_a_obrazky_2026_10_30() -> None:
    t = _text(_NAVOD)
    for k in _KODY:
        assert k in t, f"⛔ návod nemá krok {k}"
    # Názvy částí ve vykání (majitel 30. 10. 2026: „vykat jako web“).
    for cast in ("Co budete mít na konci", "Co potřebujete", "Co si nainstalujete", "Když se zaseknete", "Časté chyby", "Co je na GitHubu", "Bezpečnost"):
        assert cast in t, f"⛔ návod nemá část „{cast}“ (příručka 05)"
    assert "scripts\\sestav-hodinky.ps1" in t or "scripts/sestav-hodinky.ps1" in t
    assert "developer.garmin.com/connect-iq/sdk" in t
    # Majitel 30. 10. 2026: nikde „zdravotnický prostředek“ ani „nebezpečí“ — jen „aplikace ve vývoji … na vlastní odpovědnost“.
    assert "aplikace ve vývoji" in t and "vlastní odpovědnost" in t
    for zakazane in ("zdravotnick", "prostředek", "prostredek", "nebezpe"):
        assert zakazane not in t.lower(), zakazane
        assert zakazane not in _text(_SKRIPT).lower(), zakazane
    screeny = "" if _VEREJNY_KLON else _text(_SCREENY)
    for odkaz in re.findall(r"\]\((obrazky/[^)]+\.png)\)", t):
        if not _VEREJNY_KLON and Path(odkaz).name.startswith(("WIN-", "MOB-")):
            assert Path(odkaz).name in screeny, f"⛔ zástupný screenshot {odkaz} chybí v SCREENSHOTY-PRO-MAJITELE.md"
        else:
            assert (_NAVOD.parent / odkaz).exists(), f"⛔ obrázek {odkaz} neexistuje"


def test_prirucka_15_odkazuje_na_bfu_navod_2026_10_30() -> None:
    if _VEREJNY_KLON:
        # K7-14: prirucka 15 ve verejnem repu hodinek neni - BFU navod a skript tam musi byt a navzajem sedet
        t = _text(_NAVOD)
        assert "scripts/sestav-hodinky.ps1" in t or r"scripts\sestav-hodinky.ps1" in t
        assert _SKRIPT.is_file()
        return
    t = _text(_PRIRUCKA15)
    assert "docs/navody/hodinky-sestaveni/NAVOD.md" in t and "scripts/sestav-hodinky.ps1" in t

# ───────────────────────── K-R4N-2 (KONTROLA-RUN4-NAVOD): cizí složka se nemaže ───
def _sdk_je() -> bool:
    sdks = Path(os.environ.get("APPDATA", "")) / "Garmin" / "ConnectIQ" / "Sdks"
    return sdks.is_dir() and any(sdks.glob("*/bin/monkeyc.bat"))


def _beh_zkusebna(tmp_path: Path, vystup: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        [
            _powershell(), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(_SKRIPT),
            "-Zkusebna", "-Server", "http://127.0.0.1:18765", "-Model", "fenix9pro43mm",
            "-Domov", str(tmp_path / "domov"), "-Vystup", str(vystup), "-BezPruzkumnika",
        ],
        capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900,
    )


@_BEZ_PS
@_JEN_WIN
@pytest.mark.skipif(not _sdk_je(), reason="❔ Connect IQ SDK na stroji není — ověří se na PC")
def test_cizi_pracovni_slozka_bez_znacky_zustane_2026_10_30(tmp_path: Path) -> None:
    vystup = tmp_path / "vystup"
    cizi_stara = vystup / "prace" / "moje.txt"
    cizi_nova = vystup / "prace-glucobite-hodinky" / "moje.txt"
    for f in (cizi_stara, cizi_nova):
        f.parent.mkdir(parents=True)
        f.write_text("moje data", encoding="utf-8")

    r = _beh_zkusebna(tmp_path, vystup)
    assert r.returncode != 0, r.stdout
    assert "chybi znacka" in r.stdout
    assert cizi_nova.read_text(encoding="utf-8") == "moje data"
    assert cizi_stara.read_text(encoding="utf-8") == "moje data"

    # Bez cizí složky se stejným jménem projde a starou `prace\` nechá být.
    (vystup / "prace-glucobite-hodinky" / "moje.txt").unlink()
    (vystup / "prace-glucobite-hodinky").rmdir()
    r2 = _beh_zkusebna(tmp_path, vystup)
    assert r2.returncode == 0, r2.stdout + r2.stderr
    assert cizi_stara.read_text(encoding="utf-8") == "moje data"
    assert not (vystup / "prace-glucobite-hodinky").exists()
