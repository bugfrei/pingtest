function Parse-PingResult {
    param (
        [string]$PingText
    )

    $zeit       = if ($PingText -match 'Zeit=(\d+)ms') { [int]$matches[1] } else { $null }
    $ttl        = if ($PingText -match 'TTL=(\d+)')     { [int]$matches[1] } else { $null }
    $gesendet   = if ($PingText -match 'Gesendet = (\d+)')   { [int]$matches[1] } else { $null }
    $empfangen  = if ($PingText -match 'Empfangen = (\d+)')  { [int]$matches[1] } else { $null }
    $verloren   = if ($PingText -match 'Verloren = (\d+)')   { [int]$matches[1] } else { $null }

    [PSCustomObject]@{
        Zeit      = $zeit
        TTL       = $ttl
        Gesendet  = $gesendet
        Empfangen = $empfangen
        Verloren  = $verloren
    }
}

function Start-PingTest {
    param (
        [int]$Minuten
    )

    $results = @()
    $endTime = (Get-Date).AddMinutes($Minuten)

    Write-Host "Starte Ping-Test für $Minuten Minute(n)..."

    while ((Get-Date) -lt $endTime) {

        $pingText = ping -n 1 8.8.8.8 | Out-String
        $obj = Parse-PingResult -PingText $pingText

        if ($obj) {
            $results += $obj
        }

        Start-Sleep -Milliseconds 250
    }

    Write-Host "Test beendet."
    Write-Host ""

    # ---- Auswertung ----
    $count = $results.Count

    $zeitStats = $results | Where-Object { $_.Zeit -ne $null } | Measure-Object Zeit -Minimum -Maximum -Average
    $ttlStats  = $results | Where-Object { $_.TTL -ne $null }  | Measure-Object TTL  -Minimum -Maximum -Average

    $sumGesendet  = ($results | Measure-Object Gesendet  -Sum).Sum
    $sumEmpfangen = ($results | Measure-Object Empfangen -Sum).Sum
    $sumVerloren  = ($results | Measure-Object Verloren  -Sum).Sum

    $empfangenPct = if ($sumGesendet -gt 0) { [math]::Round(($sumEmpfangen / $sumGesendet) * 100, 2) } else { 0 }
    $verlorenPct  = if ($sumGesendet -gt 0) { [math]::Round(($sumVerloren  / $sumGesendet) * 100, 2) } else { 0 }

    Write-Host "----- Auswertung -----"
    Write-Host ""
    Write-Host "Zeit (ms)"
    Write-Host "  Min: $($zeitStats.Minimum)"
    Write-Host "  Max: $($zeitStats.Maximum)"
    Write-Host "  Avg: $([math]::Round($zeitStats.Average,2))"
    Write-Host ""
    Write-Host "TTL"
    Write-Host "  Min: $($ttlStats.Minimum)"
    Write-Host "  Max: $($ttlStats.Maximum)"
    Write-Host "  Avg: $([math]::Round($ttlStats.Average,2))"
    Write-Host ""
    Write-Host "Pakete"
    Write-Host "  Gesendet:  $sumGesendet / $count"
    Write-Host "  Empfangen: $sumEmpfangen / $count / $empfangenPct %"
    Write-Host "  Verloren:  $sumVerloren / $count / $verlorenPct %"

    # Optional: Rückgabe aller Einzelwerte
    return $results
}

function Calc-Result {
    param (
        [Parameter(Mandatory)]
        [array]$Results
    )

    if (-not $Results -or $Results.Count -eq 0) {
        Write-Host "Keine Daten vorhanden."
        return
    }

    $totalCount = $Results.Count

    # ------------------------
    # ZEIT
    # ------------------------

    $validTimes = $Results |
        Where-Object { $_.Zeit -ne $null } |
        Select-Object -ExpandProperty Zeit

    if (-not $validTimes) {
        Write-Host "Keine gültigen Zeitwerte vorhanden."
        return
    }

    $timeStats = $validTimes | Measure-Object -Minimum -Maximum -Average
    $minTime = $timeStats.Minimum
    $maxTime = $timeStats.Maximum
    $avgTime = $timeStats.Average

    # Gruppieren mit Prozent
    $totalValid = $validTimes.Count# Gruppieren

    $groupedTimes = $validTimes |
        Group-Object |
        ForEach-Object {
            $pct = if ($totalValid -gt 0) {
                [math]::Round(($_.Count / $totalValid) * 100, 2)
            } else { 0 }

            [PSCustomObject]@{
                Wert  = [double]$_.Name
                Count = $_.Count
                Prozent = $pct
            }
    }

    # 5 kleinste Werte
    $smallest5 = $groupedTimes |
        Sort-Object -Property Wert |
        Select-Object -First 5

    # 5 höchste Werte
    $largest5 = $groupedTimes |
        Sort-Object -Property Wert -Descending |
        Select-Object -First 5

    # 5 meist vorkommende (kleinste priorisiert)
    $mostFrequentSmall = $groupedTimes |
        Sort-Object -Property @{Expression="Count";Descending=$true},
                             @{Expression="Wert";Descending=$false} |
        Select-Object -First 5

    # 5 meist vorkommende (höchste priorisiert)
    $mostFrequentHigh = $groupedTimes |
        Sort-Object -Property @{Expression="Count";Descending=$true},
                             @{Expression="Wert";Descending=$true} |
        Select-Object -First 5

    # Durchschnitt +/- 0,5 ms
    $avgWindowCount = ($validTimes | Where-Object {
        $_ -ge ($avgTime - 1.5) -and $_ -le ($avgTime + 1.5)
    }).Count

    $avgWindowPct = [math]::Round(($avgWindowCount / $validTimes.Count) * 100, 2)

    # Jitter (Standardabweichung)
    $sumSquares = 0
    foreach ($t in $validTimes) {
        $sumSquares += [math]::Pow(($t - $avgTime), 2)
    }

    $stdDev = [math]::Sqrt($sumSquares / $validTimes.Count)

    # ------------------------
    # TTL
    # ------------------------

    $ttlStats = $Results |
        Where-Object { $_.TTL -ne $null } |
        Measure-Object -Property TTL -Minimum -Maximum -Average

    # ------------------------
    # Pakete
    # ------------------------

    $sumGesendet  = ($Results | Measure-Object -Property Gesendet  -Sum).Sum
    $sumEmpfangen = ($Results | Measure-Object -Property Empfangen -Sum).Sum
    $sumVerloren  = ($Results | Measure-Object -Property Verloren  -Sum).Sum

    $empfangenPct = if ($sumGesendet -gt 0) {
        [math]::Round(($sumEmpfangen / $sumGesendet) * 100, 2)
    } else { 0 }

    $verlorenPct = if ($sumGesendet -gt 0) {
        [math]::Round(($sumVerloren / $sumGesendet) * 100, 2)
    } else { 0 }

    # ------------------------
    # AUSGABE
    # ------------------------

    Clear-Host
    Write-Host ""
    Write-Host "================ ZEIT (ms) ================"
    Write-Host "Min: $minTime"
    Write-Host "Max: $maxTime"
    Write-Host "Avg: $([math]::Round($avgTime,2))"
    Write-Host "StdDev (Jitter): $([math]::Round($stdDev,2))"
# ------------------------
# JITTER BEWERTUNG
# ------------------------

$jitterLevel = ""
$gamingText = ""
$rating = ""
$color = "White"

if ($stdDev -lt 0.5) {
    $rating = "EXZELLENT"
    $gamingText = "E-Sport Niveau. Praktisch keine Schwankung."
    $color = "Green"
}
elseif ($stdDev -lt 1) {
    $rating = "SEHR GUT"
    $gamingText = "Sehr stabile Verbindung. Für alle Games optimal."
    $color = "Green"
}
elseif ($stdDev -lt 3) {
    $rating = "GUT"
    $gamingText = "Für Gaming absolut geeignet. Leichte Schwankungen messbar."
    $color = "Yellow"
}
elseif ($stdDev -lt 5) {
    $rating = "MITTEL"
    $gamingText = "Bei schnellen Shootern können Mikrolags auftreten."
    $color = "Yellow"
}
elseif ($stdDev -lt 10) {
    $rating = "SCHLECHT"
    $gamingText = "Deutliche Schwankungen. In Online-Games spürbar."
    $color = "Red"
}
else {
    $rating = "KRITISCH"
    $gamingText = "Starke Instabilität. Für kompetitives Gaming ungeeignet."
    $color = "Red"
}

Write-Host ""
Write-Host "================ JITTER BEWERTUNG ================" -ForegroundColor $color
Write-Host "StdDev: $([math]::Round($stdDev,2)) ms" -ForegroundColor $color
Write-Host "Bewertung: $rating" -ForegroundColor $color
Write-Host "Gaming: $gamingText" -ForegroundColor $color
    Read-Host "...(enter)"
    Clear-Host

    Write-Host "---- 5 kleinste Werte (oben viel=gut) ----"
    $smallest5 | Format-Table -AutoSize

    Write-Host ""
    Write-Host "---- 5 höchste Werte (oben viel=schlecht) ----"
    $largest5 | Format-Table -AutoSize

    Read-Host "...(enter)"
    Clear-Host
    Write-Host "---- 5 meist vorkommende (kleinste priorisiert) ----"
    $mostFrequentSmall | Format-Table -AutoSize

    Write-Host ""
    Write-Host "---- 5 meist vorkommende (höchste priorisiert) ----"
    $mostFrequentHigh | Format-Table -AutoSize

    Write-Host ""
    Write-Host "Durchschnitt +/- 1,5 ms: (viel ist gut bei kleinem Durchschnitt <20ms)"
    Write-Host "Avg: $([math]::Round($avgTime,2))"
    Write-Host "$avgWindowCount von $($validTimes.Count) ($avgWindowPct %)"

    Read-Host "...(enter)"
    Clear-Host
    Write-Host "================ TTL ================"
    Write-Host "Min: $($ttlStats.Minimum)"
    Write-Host "Max: $($ttlStats.Maximum)"
    Write-Host "Avg: $([math]::Round($ttlStats.Average,2))"

    Write-Host ""
    Write-Host "================ PAKETE ================"
    Write-Host "Gesendet:  $sumGesendet / $totalCount"
    Write-Host "Empfangen: $sumEmpfangen / $totalCount / $empfangenPct %"
    Write-Host "Verloren:  $sumVerloren / $totalCount / $verlorenPct %"

 # =========================================================
# GESAMTBEWERTUNG
# =========================================================

    Read-Host "...(enter)"
    Clear-Host
# =========================================================
Write-Host "================ GESAMTBEWERTUNG ================"

# ---- Ping Bewertung (Avg) ----
$pingRating = ""
$pingText = ""
$pingColor = "White"

if ($avgTime -lt 15) {
    $pingRating = "SEHR NIEDRIG"
    $pingText = "Sehr schnelle Verbindung. Ideal für kompetitives Gaming."
    $pingColor = "Green"
}
elseif ($avgTime -lt 30) {
    $pingRating = "NIEDRIG"
    $pingText = "Gute Verbindung. Für alle Online-Spiele geeignet."
    $pingColor = "Green"
}
elseif ($avgTime -lt 60) {
    $pingRating = "MITTEL"
    $pingText = "Spielbar, aber in schnellen Games spürbar."
    $pingColor = "Yellow"
}
elseif ($avgTime -lt 100) {
    $pingRating = "HOCH"
    $pingText = "Verzögerungen deutlich merkbar."
    $pingColor = "Red"
}
else {
    $pingRating = "SEHR HOCH"
    $pingText = "Für Online-Gaming ungeeignet."
    $pingColor = "Red"
}

Write-Host "Ping (Avg): $([math]::Round($avgTime,2)) ms → $pingRating" -ForegroundColor $pingColor
Write-Host $pingText -ForegroundColor $pingColor
Write-Host ""

# ---- Ping Schwankung (Min/Max) ----
$range = $maxTime - $minTime

Write-Host "Ping-Spanne (Max-Min): $range ms"

if ($range -le 2) {
    Write-Host "Sehr stabile Latenz." -ForegroundColor Green
}
elseif ($range -le 5) {
    Write-Host "Leichte Schwankungen messbar." -ForegroundColor Yellow
}
else {
    Write-Host "Deutliche Schwankungen vorhanden (Spike-Risiko)." -ForegroundColor Red
}

Write-Host ""

# ---- Paketverlust Bewertung ----
if ($verlorenPct -eq 0) {
    Write-Host "Paketverlust: 0 % → Perfekt." -ForegroundColor Green
}
elseif ($verlorenPct -lt 1) {
    Write-Host "Paketverlust unter 1 % → Kaum spürbar." -ForegroundColor Yellow
}
elseif ($verlorenPct -lt 3) {
    Write-Host "Paketverlust 1–3 % → In Shootern problematisch." -ForegroundColor Red
}
else {
    Write-Host "Paketverlust > 3 % → Kritisch für Online-Gaming." -ForegroundColor Red
}

Write-Host ""

# ---- Gesamt Gaming Empfehlung ----

if ($stdDev -lt 1 -and $avgTime -lt 30 -and $verlorenPct -eq 0) {
    Write-Host "GESAMTURTEIL: Gaming-Ready (Sehr stabil)." -ForegroundColor Green
}
elseif ($stdDev -lt 3 -and $avgTime -lt 60 -and $verlorenPct -lt 1) {
    Write-Host "GESAMTURTEIL: Gut spielbar." -ForegroundColor Yellow
}
else {
    Write-Host "GESAMTURTEIL: Optimierung empfohlen (Netzwerk prüfen)." -ForegroundColor Red
}
}

