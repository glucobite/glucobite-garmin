#Requires -Version 5.1
<#
.SYNOPSIS
    GlucoBite Open - sestavte si widget a cifernik GlucoBite na Windows (BFU).

.DESCRIPTION
    Jeden skript misto deseti prikazu (prirucka docs/prirucka/05-JAK-PSAT-NAVODY.md).
    Navod pro lidi: glucobite.app/navody/sestaveni-hodinek - kroky maji STEJNE
    kody jako tenhle vypis ([K1-NASTROJE] ... [K8-HOTOVO]), at clovek i AI vidi,
    kde presne se to zaseklo.

      K1-NASTROJE   Java 17+, Connect IQ SDK (monkeyc), stazena zarizeni, openssl
      K2-SERVER     adresa VASEHO serveru (https://..., jako brana G1b)
      K3-MODEL      model hodinek z <iq:products> v manifest.xml + stazeny v SDK
      K4-KLIC       VLASTNI podpisovy klic mimo repo (%USERPROFILE%\.glucobite-hodinky)
      K5-ID         VLASTNI ID aplikaci (widget + cifernik), nastaveni.json mimo repo
      K6-SESTAVENI  preklad widgetu i ciferniku STEJNYM klicem v kopii projektu
      K7-PAMET      velikost pozadi widgetu z hlavicky .prg (G6, limit 30 500 B)
      K8-HOTOVO     cesta k .prg, postup nahrani do hodinek a parovani

    !! TENHLE SOUBOR JE ZAMERNE CELY V ASCII (PowerShell 5.1 cte .ps1 jako ANSI). !!

    CO SKRIPT NIKDY NEDELA:
      - nesaha na git, server, hodinky ani na docs/changelog (zadna evidence)
      - nic neposila ven (zadna telemetrie, zadne stahovani)
      - nepouzije klic majitele garmin-widget\GlucoBiteWidget\developer_key
        (cesta tam = STOP) a obsah klice nikdy nevypise
      - nemeni soubory widgetu / ciferniku v repu: preklada KOPII
        v hodinky-vystup\prace-glucobite-hodinky\ (v .gitignore, se znackou
        .glucobite-hodinky-prace), po uspechu ji smaze; cizi slozku bez znacky nikdy
      - neschova chybu: "nevim" = STOP, ne OK

    Pri chybe i na konci zapise hodinky-vystup\diagnostika.txt BEZ tajemstvi
    (klic, plna adresa serveru, jmeno uzivatele) - ten se da vlozit do AI.

.PARAMETER Server
    Adresa vaseho serveru GlucoBite, napr. https://server.example.org (bez "/" na konci).
    Bez parametru se skript zepta (Enter = posledni ulozena).

.PARAMETER Model
    ID modelu hodinek pro build (napr. fenix9pro43mm) - docs/MATICE-HODINEK-GARMIN.md.

.PARAMETER Zkusebna
    Jen pro test v simulatoru: povoli adresu Zkusebny http://127.0.0.1:18765.
    Takovy .prg NIKDY nenahravat do hodinek. Adresa se neulozi.

.PARAMETER Domov
    Slozka s klicem a nastavenim (vychozi %USERPROFILE%\.glucobite-hodinky).
    Nesmi lezet v repu.

.PARAMETER Vystup
    Kam jdou .prg a diagnostika (vychozi <repo>\hodinky-vystup, v .gitignore).

.PARAMETER Simulator
    Po sestaveni spusti Connect IQ simulator a nahraje do nej widget.

.PARAMETER BezPruzkumnika
    Na konci neotevirat okno Pruzkumnika (pro testy).

.PARAMETER JenFunkce
    Jen nacte funkce (dot-source pro testy) a nic nedela.

.EXAMPLE
    .\scripts\sestav-hodinky.ps1

.EXAMPLE
    .\scripts\sestav-hodinky.ps1 -Server https://server.example.org -Model fenix9pro43mm
#>
[CmdletBinding()]
param(
    [string]$Server,
    [string]$Model,
    [switch]$Zkusebna,
    [string]$Domov = (Join-Path $env:USERPROFILE '.glucobite-hodinky'),
    [string]$Vystup,
    [switch]$Simulator,
    [switch]$BezPruzkumnika,
    [switch]$JenFunkce
)

$ErrorActionPreference = 'Stop'
$SkriptVerze = '1.0.0'
$script:StartedAt = Get-Date

$RepoRoot      = Split-Path -Parent $PSScriptRoot
$WidgetProj    = Join-Path $RepoRoot 'garmin-widget\GlucoBiteWidget'
$FaceProj      = Join-Path $RepoRoot 'garmin-cifernik\GlucoBiteFace'
# Klic MAJITELE projektu. Skript ho NIKDY necte ani nepouziva - cesta je tu
# jen kvuli brane "tam ne" (K4).
$KlicMajitele  = Join-Path $WidgetProj 'developer_key'
$VystupVychozi = Join-Path $RepoRoot 'hodinky-vystup'
if (-not $Vystup) { $Vystup = $VystupVychozi }
# Relativni cesty od slozky, ve ktere byl skript spusten (ne od procesu).
$Domov  = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Domov)
$Vystup = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Vystup)
$ZkusebnaAdresa = 'http://127.0.0.1:18765'
$PrgBgLimit    = 30500
$ApiHostMax    = 60
$JavaMin       = 17
$SdkOdkaz      = 'https://developer.garmin.com/connect-iq/sdk/'
$JavaOdkaz     = 'https://adoptium.net/  (Eclipse Temurin JDK 17 nebo novejsi)'
$GitOdkaz      = 'https://git-scm.com/install/windows  (Git for Windows - obsahuje openssl)'
$NavodCesta    = 'glucobite.app/navody/sestaveni-hodinek'

# Diagnostika jde do vychozi slozky (v .gitignore), dokud vlastni -Vystup
# neprojde kontrolou v K6.
$script:DiagSlozka = $VystupVychozi
$script:PosledniPreklad = @()
$script:Stav = [ordered]@{
    Krok = ''; Hlaska = ''; Model = ''; Server = ''; Zkusebna = [bool]$Zkusebna
    Java = ''; Sdk = ''; Openssl = ''; Klic = ''; Id = ''
    VerzeWidget = ''; VerzeCifernik = ''; Widget = ''; Cifernik = ''; Pozadi = ''
}

# ================================================================ vypis ====
function Krok ($Kod, $Text) {
    $script:Stav.Krok = $Kod
    Write-Host ''
    Write-Host "[$Kod] $Text" -ForegroundColor Cyan
}
function Ok   ($t) { Write-Host "  OK $t" -ForegroundColor Green }
function Warn ($t) { Write-Host "  !! $t" -ForegroundColor Yellow }
function Say  ($t) { Write-Host "     $t" }

function Uklid-Java {
    # monkeyc / -Xmx3g: promenna by v okne prezila a shodila jiny build
    # (stejne pravidlo jako build-widget.ps1).
    Remove-Item Env:JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
}

function Die {
    param([string]$Text, [string[]]$Jak)
    $kod = $script:Stav.Krok
    Write-Host ''
    Write-Host "  STOP [$kod] $Text" -ForegroundColor Red
    if ($Jak) {
        Write-Host ''
        Write-Host '  Co s tim:' -ForegroundColor Yellow
        foreach ($r in $Jak) { Write-Host "    $r" }
    }
    $script:Stav.Hlaska = "STOP $Text"
    Uklid-Java
    $p = Zapis-Diagnostiku -Slozka $script:DiagSlozka -Stav $script:Stav -Vysledek 'CHYBA' -Preklad $script:PosledniPreklad
    Write-Host ''
    if ($p) { Write-Host "  Diagnosticky vypis (bez tajemstvi): $p" -ForegroundColor Yellow }
    Write-Host "  Navod: $NavodCesta - hledejte kod kroku [$kod]." -ForegroundColor Yellow
    Write-Host '  Pomoc pres AI: vlozte navod, tenhle vypis a diagnostika.txt.' -ForegroundColor Yellow
    Write-Host ''
    exit 1
}

function Zeptej ([string]$Otazka) {
    # Bez interaktivni konzole (napr. -NonInteractive) Read-Host spadne
    # => vrati $null a volajici STOPne s radou, jaky parametr zadat.
    try { return (Read-Host $Otazka) } catch { return $null }
}

# ============================================================ maskovani ====
function Maskuj-Adresu ([string]$Url) {
    # https://glucobite.example.org:8443 -> https://g***.org  (domena se nevypisuje)
    if (-not $Url) { return '(nezadana)' }
    $m = [regex]::Match($Url, '^([A-Za-z]+)://([^/:?#]+)')
    if (-not $m.Success) { return '(neplatny tvar - nezobrazuji)' }
    $sch = $m.Groups[1].Value.ToLowerInvariant()
    $h = $m.Groups[2].Value
    if ($Url -ceq $ZkusebnaAdresa) { return ($ZkusebnaAdresa + ' (Zkusebna)') }
    $casti = $h.Split('.')
    $tld = ''
    if ($casti.Count -ge 2 -and $casti[-1] -notmatch '^[0-9]+$') { $tld = '.' + $casti[-1] }
    return ($sch + '://' + $h.Substring(0, 1) + '***' + $tld)
}

function Maskuj-Text ([string]$Text, [string]$Url) {
    # Cesty se jmenem uzivatele, adresa serveru a cokoli jako klic PRYC.
    if ($null -eq $Text) { return '' }
    $t = [string]$Text
    if ($env:USERPROFILE) { $t = [regex]::Replace($t, [regex]::Escape($env:USERPROFILE), '%USERPROFILE%', 'IgnoreCase') }
    if ($env:USERNAME -and $env:USERNAME.Length -ge 3) { $t = [regex]::Replace($t, [regex]::Escape($env:USERNAME), '<uzivatel>', 'IgnoreCase') }
    if ($Url) {
        $mask = Maskuj-Adresu $Url
        $t = $t.Replace($Url, $mask)
        $hm = [regex]::Match($Url, '^[A-Za-z]+://([^/:?#]+)')
        if ($hm.Success -and ($Url -cne $ZkusebnaAdresa)) { $t = $t.Replace($hm.Groups[1].Value, $mask) }
    }
    $t = [regex]::Replace($t, '(?s)-----BEGIN[^-]*-----.*?(-----END[^-]*-----|\z)', '<klic vynechan>')
    $t = [regex]::Replace($t, '[A-Za-z0-9+/=]{120,}', '<dlouhy blok vynechan>')
    return $t
}

# ============================================================== kontroly ====
function Test-AdresaServeru ([string]$Url, [bool]$Zkusebna) {
    # '' = OK, jinak text chyby. Pravidla = brana G1b v build-widget.ps1.
    if (-not $Url) { return 'Adresa serveru je prazdna.' }
    if ($Url -ceq $ZkusebnaAdresa) {
        if ($Zkusebna) { return '' }
        return "$ZkusebnaAdresa je adresa Zkusebny (jen test v simulatoru) - povoli ji jen prepinac -Zkusebna."
    }
    if ($Url -cnotmatch '^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?\z') {
        return 'Adresa neni ve tvaru https://server.example.org (jen https, bez cesty, bez "/" na konci).'
    }
    if ($Url -eq 'https://glucobite.example') { return 'To je vzorova adresa https://glucobite.example - zadejte adresu sveho serveru.' }
    $h = $Url.Substring(8)
    $bezPortu = ($h.ToLowerInvariant()) -replace ':[0-9]{1,5}\z', ''
    if (@('localhost', '127.0.0.1', '10.0.2.2') -contains $bezPortu) {
        return 'localhost / 127.0.0.1 / 10.0.2.2 z hodinek nikam nevedou - zadejte verejnou adresu sveho serveru.'
    }
    if ($h.Length -gt $ApiHostMax) {
        return ("Adresa ma {0} znaku za https://, limit je {1} (jde do pameti pozadi widgetu, brana G6)." -f $h.Length, $ApiHostMax)
    }
    return ''
}

function Nacti-Modely ([string]$ManifestPath) {
    # Stejne jako G1c v build-widget.ps1: XML komentare pryc, pak <iq:product id>.
    $t = [regex]::Replace([System.IO.File]::ReadAllText($ManifestPath), '(?s)<!--.*?-->', '')
    return @([regex]::Matches($t, '<iq:product\s+id="([A-Za-z0-9_]+)"\s*/>') | ForEach-Object { $_.Groups[1].Value })
}

function Nacti-IdManifestu ([string]$ManifestPath) {
    $t = [System.IO.File]::ReadAllText($ManifestPath)
    $n = [regex]::Matches($t, '<iq:application\b[^>]*?\sid="([^"]*)"')
    if ($n.Count -ne 1) { return '' }
    return $n[0].Groups[1].Value.ToLowerInvariant()
}

function Nacti-VerziManifestu ([string]$ManifestPath) {
    $t = [regex]::Replace([System.IO.File]::ReadAllText($ManifestPath), '(?s)<!--.*?-->', '')
    $m = [regex]::Match($t, '<iq:application\b[^>]*?\sversion="(\d+\.\d+\.\d+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return '?'
}

function Je-Pod ([string]$Cesta, [string]$Koren) {
    $c = [System.IO.Path]::GetFullPath($Cesta).TrimEnd('\')
    $k = [System.IO.Path]::GetFullPath($Koren).TrimEnd('\')
    return ($c -ieq $k) -or $c.StartsWith($k + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-KlicCesta ([string]$Cesta) {
    # '' = OK. Klic majitele, unikle zalohy a cokoli v repu = chyba (STOP).
    $plna = [System.IO.Path]::GetFullPath($Cesta)
    $jmeno = Split-Path -Leaf $plna
    if ($plna -ieq [System.IO.Path]::GetFullPath($KlicMajitele) -or (Je-Pod $plna (Join-Path $RepoRoot 'garmin-widget')) -or (Je-Pod $plna (Join-Path $RepoRoot 'garmin-cifernik'))) {
        return 'Cesta vede ke klici majitele projektu (garmin-widget\GlucoBiteWidget\developer_key) nebo do slozky widgetu / ciferniku. Ten klic NIKDY nepouzivejte - potrebujete svuj vlastni.'
    }
    if ($jmeno -like 'developer_key.UNIKLY*') { return 'Tohle je unikla zaloha klice - nepouzivat.' }
    if (Je-Pod $plna $RepoRoot) {
        return 'Klic nesmi lezet v repu (hrozi, ze se dostane do gitu nebo na GitHub). Pouzijte slozku mimo repo, napr. %USERPROFILE%\.glucobite-hodinky.'
    }
    return ''
}

function Je-VOneDrive ([string]$Cesta) {
    foreach ($k in @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)) {
        if ($k -and (Je-Pod $Cesta $k)) { return $true }
    }
    return $false
}

function Parse-VerzeJavy ([string]$Text) {
    # 'openjdk version "25.0.3" ...' -> 25 ; 'java version "1.8.0_402"' -> 8
    $m = [regex]::Match([string]$Text, 'version "(\d+)(?:\.(\d+))?')
    if (-not $m.Success) { return 0 }
    $a = [int]$m.Groups[1].Value
    if ($a -eq 1 -and $m.Groups[2].Success) { return [int]$m.Groups[2].Value }
    return $a
}

# ================================================================ nastroje ====
function Spust-Nativne {
    # Nativni program bez padu na stderr (PS 5.1 bere stderr jako chybu).
    param([string]$Exe, [string[]]$Argumenty)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = @(& $Exe @Argumenty 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
    }
    catch { $out = @($_.Exception.Message); $code = -1 }
    finally { $ErrorActionPreference = $prev }
    return [pscustomobject]@{ Kod = $code; Vystup = $out }
}

function Najdi-Java {
    $kand = New-Object System.Collections.Generic.List[string]
    $c = Get-Command java.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $kand.Add($c.Source) }
    if ($env:JAVA_HOME) { $kand.Add((Join-Path $env:JAVA_HOME 'bin\java.exe')) }
    $vzory = @(
        (Join-Path $env:ProgramFiles 'Eclipse Adoptium\*\bin\java.exe'),
        (Join-Path $env:ProgramFiles 'Java\*\bin\java.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\jdk-*\bin\java.exe'),
        (Join-Path $env:ProgramFiles 'Android\Android Studio\jbr\bin\java.exe')
    )
    foreach ($v in $vzory) {
        Get-ChildItem -Path $v -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $kand.Add($_.FullName) }
    }
    $prvni = $null
    foreach ($exe in $kand) {
        if (-not (Test-Path -LiteralPath $exe)) { continue }
        $r = Spust-Nativne -Exe $exe -Argumenty @('-version')
        $radek = @($r.Vystup | Where-Object { $_ -match 'version "' }) | Select-Object -First 1
        $maj = Parse-VerzeJavy $radek
        $o = [pscustomobject]@{ Exe = $exe; Text = [string]$radek; Major = $maj }
        if (-not $prvni) { $prvni = $o }
        if ($maj -ge $JavaMin) { return $o }
    }
    return $prvni
}

function Najdi-Sdk {
    $koren = Join-Path $env:APPDATA 'Garmin\ConnectIQ\Sdks'
    if (-not (Test-Path -LiteralPath $koren)) { return $null }
    $kand = @(foreach ($d in (Get-ChildItem -LiteralPath $koren -Directory -ErrorAction SilentlyContinue)) {
        $bat = Join-Path $d.FullName 'bin\monkeyc.bat'
        if (Test-Path -LiteralPath $bat) {
            $ver = [version]'0.0.0'
            $m = [regex]::Match($d.Name, '(\d+)\.(\d+)\.(\d+)')
            if ($m.Success) { $ver = [version]$m.Value }
            [pscustomobject]@{ Nazev = $d.Name; Bin = (Join-Path $d.FullName 'bin'); Monkeyc = $bat; Verze = $ver }
        }
    })
    return ($kand | Sort-Object Verze -Descending | Select-Object -First 1)
}

function Najdi-OpenSsl {
    $c = Get-Command openssl.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    $mista = @(
        (Join-Path $env:ProgramFiles 'Git\usr\bin\openssl.exe'),
        (Join-Path $env:ProgramFiles 'Git\mingw64\bin\openssl.exe')
    )
    if (${env:ProgramFiles(x86)}) { $mista += (Join-Path ${env:ProgramFiles(x86)} 'Git\usr\bin\openssl.exe') }
    foreach ($p in $mista) { if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}

# ===================================================== klic a nastaveni ====
function Zajisti-Klic {
    # Vrati @{ Cesta; Novy; Chyba }. Obsah klice se NIKDY necte ani nevypisuje.
    param([string]$Slozka, [string]$OpenSsl)
    $der = Join-Path $Slozka 'developer_key.der'
    $vysl = [pscustomobject]@{ Cesta = $der; Novy = $false; Chyba = '' }
    $chyba = Test-KlicCesta $der
    if ($chyba) { $vysl.Chyba = $chyba; return $vysl }
    if (Test-Path -LiteralPath $der) {
        if ((Get-Item -LiteralPath $der).Length -lt 1000) { $vysl.Chyba = "Klic $der je podezrele maly (poskozeny?). Obnovte ho ze zalohy."; return $vysl }
        return $vysl
    }
    if (-not $OpenSsl) { $vysl.Chyba = 'Chybi openssl - klic nejde vyrobit.'; return $vysl }
    $pem = 'docasny-klic.pem'
    Push-Location -LiteralPath $Slozka
    try {
        # Relativni jmena souboru: openssl z Git for Windows je msys program,
        # at se nepere s cestami s diakritikou / mezerami.
        $r1 = Spust-Nativne -Exe $OpenSsl -Argumenty @('genrsa', '-out', $pem, '4096')
        if ($r1.Kod -ne 0 -or -not (Test-Path -LiteralPath $pem)) { $vysl.Chyba = 'openssl genrsa selhal: ' + (($r1.Vystup | Select-Object -Last 3) -join ' | '); return $vysl }
        $r2 = Spust-Nativne -Exe $OpenSsl -Argumenty @('pkcs8', '-topk8', '-inform', 'PEM', '-outform', 'DER', '-in', $pem, '-out', 'developer_key.der', '-nocrypt')
        if ($r2.Kod -ne 0 -or -not (Test-Path -LiteralPath 'developer_key.der')) { $vysl.Chyba = 'openssl pkcs8 selhal: ' + (($r2.Vystup | Select-Object -Last 3) -join ' | '); return $vysl }
    }
    finally {
        Remove-Item -LiteralPath $pem -Force -ErrorAction SilentlyContinue
        Pop-Location
    }
    $vysl.Novy = $true
    return $vysl
}

function Nacti-Nastaveni ([string]$Soubor) {
    # Vrati objekt (prazdny, kdyz soubor neni). Neplatny JSON = $null.
    $prazdne = [pscustomobject]@{ verze = 1; server = ''; model = ''; widget_id = ''; cifernik_id = '' }
    if (-not (Test-Path -LiteralPath $Soubor)) { return $prazdne }
    try { $o = Get-Content -LiteralPath $Soubor -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    if (-not $o) { return $null }
    foreach ($k in @('server', 'model', 'widget_id', 'cifernik_id')) {
        $hodnota = ''
        if (@($o.PSObject.Properties | ForEach-Object { $_.Name }) -contains $k) { $hodnota = [string]$o.$k }
        $prazdne.$k = $hodnota
    }
    return $prazdne
}

function Uloz-Nastaveni ([string]$Soubor, $Nast) {
    $json = $Nast | ConvertTo-Json
    [System.IO.File]::WriteAllText($Soubor, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Zajisti-Id {
    # Vlastni ID widgetu a ciferniku: chybi => vygeneruje [guid]::NewGuid().
    # Ulozene ID se NEMENI (zmena ID = hodinky berou aplikaci jako jinou).
    param($Nast, [string]$IdWidgetuMajitele, [string]$IdCifernikuMajitele)
    $re = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
    $vysl = [pscustomobject]@{ Nove = @(); Chyba = '' }
    foreach ($par in @(@('widget_id', $IdWidgetuMajitele), @('cifernik_id', $IdCifernikuMajitele))) {
        $k = $par[0]
        $v = ([string]$Nast.$k).Trim().ToLowerInvariant()
        if (-not $v) {
            $v = [guid]::NewGuid().ToString().ToLowerInvariant()
            $vysl.Nove += $k
        }
        elseif ($v -cnotmatch $re) { $vysl.Chyba = "$k '$v' v nastaveni.json neni UUID 8-4-4-4-12."; return $vysl }
        if ($v -ceq ([string]$par[1]).ToLowerInvariant()) { $vysl.Chyba = "$k je stejne jako ID aplikace majitele - to nechcete (buildy by se na hodinkach prepisovaly)."; return $vysl }
        $Nast.$k = $v
    }
    if ($Nast.widget_id -ceq $Nast.cifernik_id) { $vysl.Chyba = 'widget_id a cifernik_id jsou stejne - kazda aplikace musi mit jine ID.' }
    return $vysl
}

# ============================================================ sestaveni ====
function Priprav-Projekt {
    <#
      Kopie projektu (manifest.xml, monkey.jungle, source\, resources\) do $Cil.
      V kopii: vlastni ID v manifestu, u widgetu GlucoBiteServer.mc ze sablony.
      Z kopie PRYC vse, co je vygenerovane u majitele nebo vypada jako klic.
      Vrati '' = OK, jinak text chyby. Soubory v repu se NEMENI.
    #>
    param([string]$Zdroj, [string]$Cil, [string]$Id, [string]$ServerUrl)
    if (-not (Je-Pod $Cil $script:PraceKoren)) { return "Interni chyba: $Cil neni v pracovni slozce." }
    if (Test-Path -LiteralPath $Cil) { Remove-Item -LiteralPath $Cil -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $Cil | Out-Null
    foreach ($f in @('manifest.xml', 'monkey.jungle')) {
        $z = Join-Path $Zdroj $f
        if (-not (Test-Path -LiteralPath $z)) { return "Chybi $z." }
        Copy-Item -LiteralPath $z -Destination $Cil
    }
    foreach ($d in @('source', 'resources')) {
        $z = Join-Path $Zdroj $d
        if (-not (Test-Path -LiteralPath $z)) { return "Chybi $z." }
        Copy-Item -LiteralPath $z -Destination (Join-Path $Cil $d) -Recurse
    }
    Get-ChildItem -LiteralPath $Cil -Recurse -File | Where-Object {
        $_.Name -like 'developer_key*' -or $_.Name -like '*.vlastni.*' -or $_.Name -eq 'GlucoBiteServer.mc' -or
        @('.der', '.pem', '.key', '.prg') -contains $_.Extension.ToLowerInvariant()
    } | Remove-Item -Force

    $mf = Join-Path $Cil 'manifest.xml'
    $t = [System.IO.File]::ReadAllText($mf)
    $n = [regex]::Matches($t, '(<iq:application\b[^>]*?\sid=")([^"]*)(")')
    if ($n.Count -ne 1) { return "manifest.xml: cekam presne jedno <iq:application id>, nalezeno $($n.Count)." }
    $g = $n[0].Groups[2]
    $t = $t.Substring(0, $g.Index) + $Id + $t.Substring($g.Index + $g.Length)
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($mf, $t, $enc)

    $sab = Join-Path $Cil 'source\GlucoBiteServer.mc.sablona'
    if (Test-Path -LiteralPath $sab) {
        if (-not $ServerUrl) { return 'Widget potrebuje adresu serveru.' }
        $s = [System.IO.File]::ReadAllText($sab)
        if ($s -notmatch '@@GB_API_BASE_URL@@') { return 'Sablona GlucoBiteServer.mc.sablona nema znacku @@GB_API_BASE_URL@@.' }
        $s = $s.Replace('@@GB_API_BASE_URL@@', $ServerUrl)
        if ($s -match '@@') { return 'Ve vygenerovanem GlucoBiteServer.mc zustala znacka @@.' }
        [System.IO.File]::WriteAllText((Join-Path $Cil 'source\GlucoBiteServer.mc'), $s, $enc)
        Remove-Item -LiteralPath $sab -Force
    }
    return ''
}

function Sestav-Prg {
    param([string]$Monkeyc, [string]$Jungle, [string]$KlicSoubor, [string]$Zarizeni, [string]$Out)
    if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }
    $t0 = Get-Date
    $env:JAVA_TOOL_OPTIONS = '-Xmx3g'
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $radky = @(& $Monkeyc -o $Out -f $Jungle -y $KlicSoubor -d $Zarizeni -w 2>&1 | ForEach-Object {
            $s = "$_"
            Write-Host "     $s"
            $s
        })
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $prev
        Uklid-Java
    }
    $ok = ($code -eq 0) -and (Test-Path -LiteralPath $Out)
    return [pscustomobject]@{ Ok = $ok; Kod = $code; Vystup = $radky; Sek = [math]::Round(((Get-Date) - $t0).TotalSeconds) }
}

function Cti-BE32 ([byte[]]$B, [long]$O) {
    return ([long]$B[$O] * 16777216) + ([long]$B[$O + 1] * 65536) + ([long]$B[$O + 2] * 256) + [long]$B[$O + 3]
}

function Zmer-Pozadi ([string]$Prg) {
    # G6 jako build-widget.ps1: sekce 0xD000D00D, data bajty 4-7, kod 8-11.
    $v = [pscustomobject]@{ Kod = -1; Data = -1; Soucet = -1; Chyba = '' }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Prg)
        $pos = [long]0
        while (($pos + 20) -le $bytes.Length) {
            $tag = Cti-BE32 $bytes $pos
            $len = Cti-BE32 $bytes ($pos + 4)
            if ($tag -eq 0) { break }
            if ($tag -eq 3489714189) {
                $v.Data = Cti-BE32 $bytes ($pos + 12)
                $v.Kod = Cti-BE32 $bytes ($pos + 16)
                $v.Soucet = $v.Kod + $v.Data
                return $v
            }
            $pos = $pos + 8 + $len
        }
        $v.Chyba = 'sekce 0xD000D00D v .prg nenalezena - velikost pozadi NEVIM'
    }
    catch { $v.Chyba = 'hlavicku .prg se nepodarilo precist - ' + $_.Exception.Message }
    return $v
}

# ============================================================ diagnostika ====
function Zapis-Diagnostiku {
    <#
      Cisty text pro cloveka i AI. BEZ tajemstvi: zadny obsah ani cesta klice,
      adresa serveru jen maskovane (https://g***.org), jmeno uzivatele pryc.
      Vrati cestu k souboru, nebo $null (zapis nesmi shodit skript).
    #>
    param([string]$Slozka, $Stav, [string]$Vysledek, [string[]]$Preklad)
    try {
        if (-not (Test-Path -LiteralPath $Slozka)) { New-Item -ItemType Directory -Force -Path $Slozka | Out-Null }
        $win = [System.Environment]::OSVersion.VersionString
        try { $cap = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption; if ($cap) { $win = "$cap ($win)" } } catch { }
        $url = [string]$Stav.Server
        $r = New-Object System.Collections.Generic.List[string]
        $r.Add('GlucoBite - diagnosticky vypis sestaveni hodinek (BEZ tajemstvi)')
        $r.Add('================================================================')
        $r.Add('Skript:        scripts\sestav-hodinky.ps1 verze ' + $SkriptVerze)
        $r.Add('Datum:         ' + (Get-Date).ToString('yyyy-MM-dd HH:mm'))
        $r.Add('Vysledek:      ' + $Vysledek)
        $r.Add('Krok:          ' + $Stav.Krok)
        $r.Add('Hlaska:        ' + (Maskuj-Text ([string]$Stav.Hlaska) $url))
        $r.Add('Windows:       ' + $win)
        $r.Add('PowerShell:    ' + $PSVersionTable.PSVersion.ToString() + ' (' + $PSVersionTable.PSEdition + ')')
        $r.Add('Java:          ' + (Maskuj-Text ([string]$Stav.Java) $url))
        $r.Add('Connect IQ SDK:' + ' ' + [string]$Stav.Sdk)
        $r.Add('openssl:       ' + (Maskuj-Text ([string]$Stav.Openssl) $url))
        $r.Add('Model hodinek: ' + [string]$Stav.Model)
        $r.Add('Server:        ' + (Maskuj-Adresu $url))
        $r.Add('Zkusebna:      ' + [string]$Stav.Zkusebna)
        $r.Add('Klic:          ' + [string]$Stav.Klic)
        $r.Add('Vlastni ID:    ' + [string]$Stav.Id)
        $r.Add('Widget:        ' + [string]$Stav.VerzeWidget + ' ' + (Maskuj-Text ([string]$Stav.Widget) $url))
        $r.Add('Cifernik:      ' + [string]$Stav.VerzeCifernik + ' ' + (Maskuj-Text ([string]$Stav.Cifernik) $url))
        $r.Add('Pamet pozadi:  ' + [string]$Stav.Pozadi)
        if ($Preklad -and $Preklad.Count -gt 0) {
            $r.Add('')
            $r.Add('Posledni radky prekladace (cesty a adresa maskovane):')
            foreach ($x in @($Preklad | Select-Object -Last 25)) { $r.Add('  ' + (Maskuj-Text $x $url)) }
        }
        $r.Add('')
        $r.Add('Neobsahuje: podpisovy klic, hesla, tokeny, plnou adresu serveru, jmeno uzivatele.')
        $r.Add('Navod: ' + $NavodCesta)
        $p = Join-Path $Slozka 'diagnostika.txt'
        [System.IO.File]::WriteAllText($p, (($r -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
        return $p
    }
    catch { return $null }
}

if ($JenFunkce) { return }

# =============================================================== BEH ========
Write-Host ''
Write-Host "GlucoBite - sestavte si widget a cifernik (skript $SkriptVerze)" -ForegroundColor White
Write-Host 'GlucoBite je aplikace ve vyvoji - sestavujete si ji na vlastni odpovednost.' -ForegroundColor Yellow
Write-Host 'Widget ani cifernik NEJSOU alarm - alarmy hypoglykemie jsou v telefonu.' -ForegroundColor Yellow

# ---------------------------------------------------------------- K1 ----
Krok 'K1-NASTROJE' 'Kontrola nastroju (Java, Connect IQ SDK, zarizeni, openssl)'
# Vystupni slozka: v repu smi byt jen hodinky-vystup\ (v .gitignore).
$VystupPlny = [System.IO.Path]::GetFullPath($Vystup).TrimEnd('\')
if ((Je-Pod $VystupPlny $RepoRoot) -and ($VystupPlny -ine [System.IO.Path]::GetFullPath($VystupVychozi).TrimEnd('\'))) {
    Die "-Vystup $Vystup lezi v repu - v repu smi byt jen hodinky-vystup\ (je v .gitignore)." @('Vynechte -Vystup, nebo zadejte slozku mimo repo.')
}
$script:DiagSlozka = $VystupPlny
foreach ($f in @((Join-Path $WidgetProj 'manifest.xml'), (Join-Path $WidgetProj 'source\GlucoBiteServer.mc.sablona'), (Join-Path $FaceProj 'manifest.xml'))) {
    if (-not (Test-Path -LiteralPath $f)) {
        Die "Chybi $f - skript neni ve stazenem repu GlucoBite." @('Spustte ho ze slozky repa:  .\scripts\sestav-hodinky.ps1')
    }
}
Ok "Repo: $RepoRoot"

$java = Najdi-Java
if (-not $java) {
    Die 'Java nenalezena.' @("Nainstalujte Java JDK $JavaMin nebo novejsi: $JavaOdkaz", 'Pak zavrete a znovu otevrete PowerShell a spustte skript znovu.')
}
$script:Stav.Java = "$($java.Text) [major $($java.Major)]"
if ($java.Major -lt $JavaMin) {
    Die "Java je moc stara: $($java.Text)" @("Potrebuji Java $JavaMin nebo novejsi: $JavaOdkaz")
}
$javaDir = Split-Path -Parent $java.Exe
if ($env:PATH -notlike "*$javaDir*") { $env:PATH = "$javaDir;" + $env:PATH }
Ok "Java: $($java.Text)"

$sdk = Najdi-Sdk
if (-not $sdk) {
    Die 'Connect IQ SDK nenalezeno (monkeyc.bat v %APPDATA%\Garmin\ConnectIQ\Sdks).' @(
        "Stahnete SDK Manager: $SdkOdkaz",
        'Prihlaste se Garmin uctem, v zalozce SDK stahnete nejnovejsi SDK (sipka dolu) a kliknete na "Use as SDK".',
        'V zalozce Devices stahnete model svych hodinek.')
}
$script:Stav.Sdk = $sdk.Nazev
Ok "Connect IQ SDK: $($sdk.Nazev)"

$DevicesDir = Join-Path $env:APPDATA 'Garmin\ConnectIQ\Devices'
$stazena = @()
if (Test-Path -LiteralPath $DevicesDir) { $stazena = @(Get-ChildItem -LiteralPath $DevicesDir -Directory | ForEach-Object { $_.Name }) }
if ($stazena.Count -eq 0) {
    Die 'V SDK Manageru neni stazene zadne zarizeni (%APPDATA%\Garmin\ConnectIQ\Devices je prazdne).' @(
        'Otevrete SDK Manager -> zalozka Devices -> stahnete model svych hodinek (Download).')
}
Ok "Stazenych zarizeni v SDK: $($stazena.Count)"

$openssl = Najdi-OpenSsl
if (-not $openssl) {
    Die 'openssl nenalezen (potrebuji ho na vyrobu podpisoveho klice).' @("Nainstalujte $GitOdkaz", 'openssl pak lezi v C:\Program Files\Git\usr\bin\openssl.exe.')
}
$script:Stav.Openssl = $openssl
Ok "openssl: $openssl"

# ---------------------------------------------------------------- K2 ----
Krok 'K2-SERVER' 'Adresa vaseho serveru GlucoBite'
$SouborNastaveni = Join-Path $Domov 'nastaveni.json'
$nastaveni = Nacti-Nastaveni $SouborNastaveni
if ($null -eq $nastaveni) {
    Die "$SouborNastaveni neni platny JSON." @('Opravte ho v Poznamkovem bloku, nebo ho prejmenujte (ID aplikaci by se pak vyrobila nova!).')
}
if (-not $Server) {
    $posledni = [string]$nastaveni.server
    if ($posledni) { $Server = Zeptej ("Adresa serveru (Enter = ponechat " + (Maskuj-Adresu $posledni) + ")") ; if (-not $Server) { $Server = $posledni } }
    else { $Server = Zeptej 'Adresa vaseho serveru (napr. https://server.example.org)' }
}
if (-not $Server) { Die 'Adresa serveru nezadana.' @('Spustte skript znovu a adresu zadejte, nebo:  .\scripts\sestav-hodinky.ps1 -Server https://server.example.org') }
$Server = $Server.Trim()
$script:Stav.Server = $Server
$chyba = Test-AdresaServeru $Server ([bool]$Zkusebna)
if ($chyba) { Die $chyba @('Spravne: https://server.example.org  (widget sam pripoji /api/v1/garmin-ciq/...)') }
if ($Zkusebna) {
    Warn "ZKUSEBNA: adresa $ZkusebnaAdresa funguje jen v simulatoru na tomhle PC."
    Warn 'Takovy .prg NIKDY nenahravejte do hodinek. Adresa se do nastaveni neulozi.'
}
if ($Server -ceq $ZkusebnaAdresa) {
    Ok ("Server: " + (Maskuj-Adresu $Server) + ' (mistni zkusebni adresa, neni tajna)')
} else {
    Ok ("Server: " + (Maskuj-Adresu $Server) + ' (plna adresa se nikam nevypisuje)')
}

# ---------------------------------------------------------------- K3 ----
Krok 'K3-MODEL' 'Model hodinek'
$modelyW = Nacti-Modely (Join-Path $WidgetProj 'manifest.xml')
$modelyF = Nacti-Modely (Join-Path $FaceProj 'manifest.xml')
if ($modelyW.Count -eq 0) { Die 'V manifest.xml widgetu neni zadny <iq:product id>.' @() }
if (-not $Model) {
    $nabidka = @($modelyW | Where-Object { $stazena -contains $_ })
    Say 'ID modelu najdete v docs\MATICE-HODINEK-GARMIN.md (sloupec "ID pro build").'
    if ($nabidka.Count -gt 0) { Say ('Stazene v SDK a podporovane: ' + ($nabidka -join ', ')) }
    $posledni = [string]$nastaveni.model
    if ($posledni) { $Model = Zeptej "Model hodinek (Enter = ponechat $posledni)"; if (-not $Model) { $Model = $posledni } }
    else { $Model = Zeptej 'Model hodinek (napr. fenix9pro43mm)' }
}
if (-not $Model) { Die 'Model hodinek nezadan.' @('Spustte znovu s:  -Model <ID z docs\MATICE-HODINEK-GARMIN.md>') }
$Model = $Model.Trim().ToLowerInvariant()
$script:Stav.Model = $Model
if ($modelyW -notcontains $Model) {
    Die "Model '$Model' widget nepodporuje (neni v <iq:products> manifest.xml)." @(
        "Podporovane ($($modelyW.Count)): $($modelyW -join ', ')",
        'Matice: docs\MATICE-HODINEK-GARMIN.md. ID nehadejte.')
}
if ($modelyF -notcontains $Model) { Die "Model '$Model' je u widgetu, ale ne u ciferniku (manifest.xml ciferniku)." @('Nahlaste to prosim - manifesty se rozesly.') }
if ($stazena -notcontains $Model) {
    Die "Zarizeni '$Model' neni stazene v SDK Manageru." @(
        'SDK Manager -> zalozka Devices -> najdete svoje hodinky -> Download.',
        "Pak musi existovat slozka %APPDATA%\Garmin\ConnectIQ\Devices\$Model")
}
Ok "Model: $Model (v manifestu widgetu i ciferniku, stazeny v SDK)"

# ---------------------------------------------------------------- K4 ----
Krok 'K4-KLIC' 'Vas vlastni podpisovy klic'
$chyba = Test-KlicCesta (Join-Path $Domov 'developer_key.der')
if ($chyba) { Die $chyba @('Pouzijte -Domov se slozkou mimo repo (vychozi %USERPROFILE%\.glucobite-hodinky).') }
if (-not (Test-Path -LiteralPath $Domov)) { New-Item -ItemType Directory -Force -Path $Domov | Out-Null }
if (Je-VOneDrive $Domov) { Warn 'Slozka s klicem je v OneDrive - klic se synchronizuje do cloudu. Bezpecnejsi je slozka mimo OneDrive.' }
$klic = Zajisti-Klic -Slozka $Domov -OpenSsl $openssl
if ($klic.Chyba) { Die $klic.Chyba @('Zkontrolujte, ze openssl funguje:  & "C:\Program Files\Git\usr\bin\openssl.exe" version') }
if ($klic.Novy) {
    $script:Stav.Klic = 'novy (vytvoren v tomto behu)'
    Ok "Vyroben NOVY klic: $($klic.Cesta)"
    Warn 'ZALOHUJTE ho hned (USB disk / spravce hesel). NIKOMU ho neposilejte, nedavejte do gitu ani do chatu.'
    Warn 'Bez nej nepujde widget na hodinkach aktualizovat a cifernik neuvidi data widgetu.'
}
else {
    $script:Stav.Klic = 'existujici (pouzit beze zmeny)'
    Ok "Pouzivam vas existujici klic: $($klic.Cesta) (obsah se necte)"
}

# ---------------------------------------------------------------- K5 ----
Krok 'K5-ID' 'Vlastni ID aplikaci (widget + cifernik)'
$idW = Nacti-IdManifestu (Join-Path $WidgetProj 'manifest.xml')
$idF = Nacti-IdManifestu (Join-Path $FaceProj 'manifest.xml')
if (-not $idW -or -not $idF) { Die 'manifest.xml: nenasel jsem presne jedno <iq:application id>.' @() }
$ids = Zajisti-Id -Nast $nastaveni -IdWidgetuMajitele $idW -IdCifernikuMajitele $idF
if ($ids.Chyba) { Die $ids.Chyba @("Opravte $SouborNastaveni (nebo smazte radek, vyrobi se novy - ale na hodinkach pak jde o jinou aplikaci).") }
if (-not $Zkusebna) { $nastaveni.server = $Server }
$nastaveni.model = $Model
try { Uloz-Nastaveni $SouborNastaveni $nastaveni }
catch { Die "Nastaveni nejde ulozit do $SouborNastaveni." @($_.Exception.Message) }
if ($ids.Nove.Count -gt 0) {
    $script:Stav.Id = 'nove vygenerovane (' + ($ids.Nove -join ', ') + ')'
    Ok "Vygenerovano vlastni ID: $($ids.Nove -join ', ') -> $SouborNastaveni"
    Say 'ID uz NEMENTE - hodinky by aplikaci braly jako jinou (parovani znovu).'
}
else {
    $script:Stav.Id = 'existujici'
    Ok "Vlastni ID z $SouborNastaveni (widget $($nastaveni.widget_id), cifernik $($nastaveni.cifernik_id))"
}

# ---------------------------------------------------------------- K6 ----
Krok 'K6-SESTAVENI' 'Preklad widgetu a ciferniku (stejnym klicem)'
if (-not (Test-Path -LiteralPath $VystupPlny)) { New-Item -ItemType Directory -Force -Path $VystupPlny | Out-Null }
# K-R4N-2 (KONTROLA-RUN4-NAVOD): pracovni slozka jen se znackou tohoto skriptu.
# Existuje-li stejne pojmenovana slozka BEZ znacky (cizi), skript ji NEMAZE a konci.
$script:PraceKoren = Join-Path $VystupPlny 'prace-glucobite-hodinky'
$script:PraceZnacka = Join-Path $script:PraceKoren '.glucobite-hodinky-prace'
if ((Test-Path -LiteralPath $script:PraceKoren) -and -not (Test-Path -LiteralPath $script:PraceZnacka)) {
    Die "Slozka $script:PraceKoren uz existuje a neni od tohoto skriptu (chybi znacka .glucobite-hodinky-prace). Nic nemazu - zvolte jiny -Vystup, nebo slozku prejmenujte." @()
}
New-Item -ItemType Directory -Force -Path $script:PraceKoren | Out-Null
Set-Content -LiteralPath $script:PraceZnacka -Value 'Pracovni slozka scripts\sestav-hodinky.ps1 - smi ji smazat jen tento skript.' -Encoding ASCII
$PraceW = Join-Path $script:PraceKoren 'widget'
$PraceF = Join-Path $script:PraceKoren 'cifernik'
$script:Stav.VerzeWidget = Nacti-VerziManifestu (Join-Path $WidgetProj 'manifest.xml')
$script:Stav.VerzeCifernik = Nacti-VerziManifestu (Join-Path $FaceProj 'manifest.xml')

$chyba = Priprav-Projekt -Zdroj $WidgetProj -Cil $PraceW -Id $nastaveni.widget_id -ServerUrl $Server
if ($chyba) { Die "Kopie widgetu: $chyba" @() }
$chyba = Priprav-Projekt -Zdroj $FaceProj -Cil $PraceF -Id $nastaveni.cifernik_id -ServerUrl ''
if ($chyba) { Die "Kopie ciferniku: $chyba" @() }
Ok "Kopie projektu: $script:PraceKoren (repo se nemeni)"

$PrgW = Join-Path $VystupPlny ("GlucoBiteWidget-{0}.prg" -f $Model)
$PrgF = Join-Path $VystupPlny ("GlucoBiteFace-{0}.prg" -f $Model)
# Stare .prg pryc PRED prekladem - po selhani nesmi zustat binarka, ktera vypada jako cerstva.
foreach ($stary in @($PrgW, $PrgF)) { if (Test-Path -LiteralPath $stary) { Remove-Item -LiteralPath $stary -Force } }
New-Item -ItemType Directory -Force -Path (Join-Path $PraceW 'bin'), (Join-Path $PraceF 'bin') | Out-Null
$RadyPrekladu = @(
    'Vypis prekladace je vys - hledejte radek s ERROR (soubor:radek).',
    '"unknown product" = model neni stazeny v SDK Manageru (zalozka Devices).',
    '"OutOfMemoryError" = malo pameti pro Javu: zavrete ostatni programy a zkuste znovu.',
    'Varovani "The launcher icon (40x40) isn''t compatible ..." je NESKODNE.'
)

Write-Host ''
Write-Host "--- widget $($script:Stav.VerzeWidget) pro $Model" -ForegroundColor White
$rw = Sestav-Prg -Monkeyc $sdk.Monkeyc -Jungle (Join-Path $PraceW 'monkey.jungle') -KlicSoubor $klic.Cesta -Zarizeni $Model -Out (Join-Path $PraceW ('bin' + (Split-Path -Leaf $PrgW)))
$script:PosledniPreklad = $rw.Vystup
if (-not $rw.Ok) { Die "Widget se neprelozil (exit $($rw.Kod), po $($rw.Sek) s)." $RadyPrekladu }
Copy-Item -LiteralPath (Join-Path $PraceW ('bin' + (Split-Path -Leaf $PrgW))) -Destination $PrgW -Force
$script:Stav.Widget = ("{0} ({1} kB)" -f (Split-Path -Leaf $PrgW), [math]::Round((Get-Item -LiteralPath $PrgW).Length / 1KB))
Ok "Widget: $($script:Stav.Widget) za $($rw.Sek) s"

Write-Host ''
Write-Host "--- cifernik $($script:Stav.VerzeCifernik) pro $Model" -ForegroundColor White
$rf = Sestav-Prg -Monkeyc $sdk.Monkeyc -Jungle (Join-Path $PraceF 'monkey.jungle') -KlicSoubor $klic.Cesta -Zarizeni $Model -Out (Join-Path $PraceF ('bin' + (Split-Path -Leaf $PrgF)))
$script:PosledniPreklad = $rf.Vystup
if (-not $rf.Ok) { Die "Cifernik se neprelozil (exit $($rf.Kod), po $($rf.Sek) s)." $RadyPrekladu }
Copy-Item -LiteralPath (Join-Path $PraceF ('bin' + (Split-Path -Leaf $PrgF))) -Destination $PrgF -Force
$script:Stav.Cifernik = ("{0} ({1} kB)" -f (Split-Path -Leaf $PrgF), [math]::Round((Get-Item -LiteralPath $PrgF).Length / 1KB))
Ok "Cifernik: $($script:Stav.Cifernik) za $($rf.Sek) s"
$script:PosledniPreklad = @()

# ---------------------------------------------------------------- K7 ----
Krok 'K7-PAMET' "Pamet pozadi widgetu (G6, limit $PrgBgLimit B)"
$g6 = Zmer-Pozadi $PrgW
if ($g6.Chyba) {
    $script:Stav.Pozadi = "NEVIM - $($g6.Chyba)"
    Die "Velikost pozadi NEVIM: $($g6.Chyba). NENAHRAVAT (nevim = nevim, ne OK)." @(
        'Bez cisla nelze vyloucit pad widgetu na Out Of Memory.',
        'Zkontrolujte, ze .prg neni zamceny (antivir, synchronizace) a spustte skript znovu.')
}
$script:Stav.Pozadi = ("{0} B (kod {1} + data {2}), limit {3} B" -f $g6.Soucet, $g6.Kod, $g6.Data, $PrgBgLimit)
if ($g6.Soucet -gt $PrgBgLimit) {
    $script:Stav.Pozadi = 'PRILIS VELKE - ' + $script:Stav.Pozadi
    Die "Pozadi widgetu $($g6.Soucet) B je nad limitem $PrgBgLimit B - NENAHRAVAT." @(
        'Widget by na hodinkach padal na nedostatek pameti (1.23.0 mela 32 344 B a padala).',
        'Zkuste kratsi adresu serveru; kdyz nepomuze, poslete diagnostika.txt.')
}
Ok "Pozadi: $($script:Stav.Pozadi)"

# ---------------------------------------------------------------- K8 ----
Krok 'K8-HOTOVO' 'Hotovo'
if (Test-Path -LiteralPath $script:PraceZnacka) { Remove-Item -LiteralPath $script:PraceKoren -Recurse -Force -ErrorAction SilentlyContinue }
$script:Stav.Hlaska = 'HOTOVO'
$diag = Zapis-Diagnostiku -Slozka $VystupPlny -Stav $script:Stav -Vysledek 'OK' -Preklad @()
Ok "Widget:   $PrgW"
Ok "Cifernik: $PrgF"
if ($diag) { Ok "Diagnostika (bez tajemstvi): $diag" }
Write-Host ''
if ($Zkusebna) {
    Write-Host '  !!!! ZKUSEBNI BUILD (http://127.0.0.1:18765) - NENAHRAVAT DO HODINEK, jen simulator. !!!!' -ForegroundColor Red
}
else {
    Write-Host '  Nahrani do hodinek:' -ForegroundColor White
    Say '1. Pripojte hodinky USB kabelem k PC (v Pruzkumniku se objevi jako disk / zarizeni).'
    Say '2. Zkopirujte OBA soubory .prg do slozky GARMIN\APPS na hodinkach.'
    Say '3. Hodinky bezpecne odpojte.'
    Write-Host '  Parovani:' -ForegroundColor White
    Say '4. Na hodinkach otevrete widget GlucoBite - ukaze osmiznakovy kod (plati 5 minut).'
    Say '5. V telefonu: aplikace GlucoBite -> Menu -> Zdravi & wearables -> Pripojit hodinky Garmin.'
    Say '6. Opiste kod, klepnete na Sparovat a potvrdte ucet.'
    Say '7. Cifernik: na hodinkach vyberte cifernik GlucoBite Face (data bere z widgetu).'
}
Say "Navod s obrazky: $NavodCesta"
Write-Host ''
Write-Host "  HOTOVO: widget $($script:Stav.VerzeWidget) + cifernik $($script:Stav.VerzeCifernik) pro $Model, pozadi $($g6.Soucet) B." -ForegroundColor Green

if ($Simulator) {
    $sim = Join-Path $sdk.Bin 'simulator.exe'
    if (-not (Test-Path -LiteralPath $sim)) { $sim = Join-Path $sdk.Bin 'connectiq.bat' }
    Say 'Spoustim simulator a nahravam widget (monkeydo)...'
    Start-Process -FilePath $sim | Out-Null
    Start-Sleep -Seconds 6
    Start-Process -FilePath (Join-Path $sdk.Bin 'monkeydo.bat') -ArgumentList @("`"$PrgW`"", $Model) -NoNewWindow | Out-Null
}
if (-not $BezPruzkumnika) {
    try { Invoke-Item -LiteralPath $VystupPlny } catch { }
}
exit 0
