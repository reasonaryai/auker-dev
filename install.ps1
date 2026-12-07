# Auker Dev installer — Windows PowerShell
# Usage: irm https://raw.githubusercontent.com/reasonaryai/auker-dev/main/install.ps1 | iex

param(
    [string]$Version = "",
    [switch]$WithRuntimes,
    [switch]$WithoutRuntimes,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
if ($WithRuntimes -and $WithoutRuntimes) { throw "Choose WithRuntimes or WithoutRuntimes, not both." }

# Windows PowerShell 5.1 parses pages with the IE engine and prompts unless
# -UseBasicParsing is given (PowerShell 7 no longer needs it). One helper keeps
# every download on the same path.
function Invoke-AukerWebRequest($uri, $outFile) {
    $params = @{ Uri = $uri; ErrorAction = 'Stop' }
    if ($outFile) { $params.OutFile = $outFile }
    if ($PSVersionTable.PSEdition -eq 'Desktop') { $params.UseBasicParsing = $true }
    Invoke-WebRequest @params
}

# Windows PowerShell 5.1 has no RSA.ImportFromPem, so decode the
# SubjectPublicKeyInfo PEM into RSAParameters here. The signature primitive is
# still .NET's RSA (PKCS#1 v1.5 over SHA-256); only the container is walked.
# Returns $null when the PEM is not a usable SPKI structure.
function ConvertFrom-SpkiPem([string]$pem) {
    $base64 = ($pem -replace '-----BEGIN PUBLIC KEY-----', '' -replace '-----END PUBLIC KEY-----', '' -replace '\s', '')
    try { $der = [Convert]::FromBase64String($base64) } catch { return $null }

    function Read-Tlv([byte[]]$buf, [ref]$off) {
        if ($off.Value + 2 -gt $buf.Length) { throw 'truncated DER' }
        $tag = [int]$buf[$off.Value]; $off.Value++
        $len = [int]$buf[$off.Value]; $off.Value++
        if (($len -band 0x80) -ne 0) {
            $count = $len -band 0x7F
            if ($count -lt 1 -or $count -gt 4) { throw 'unsupported DER length' }
            $len = 0
            for ($i = 0; $i -lt $count; $i++) {
                $len = ($len * 256) + [int]$buf[$off.Value]; $off.Value++
            }
        }
        if ($off.Value + $len -gt $buf.Length) { throw 'truncated DER value' }
        $start = $off.Value
        $off.Value += $len
        [pscustomobject]@{ Tag = $tag; Start = $start; Length = $len }
    }

    try {
        $pos = 0
        $spki = Read-Tlv $der ([ref]$pos)                 # SEQUENCE SubjectPublicKeyInfo
        if ($spki.Tag -ne 0x30) { return $null }
        # Descending into a constructed value means continuing at its contents.
        $seq = $spki.Start
        $alg = Read-Tlv $der ([ref]$seq)                  # SEQUENCE AlgorithmIdentifier
        if ($alg.Tag -ne 0x30) { return $null }
        $bits = Read-Tlv $der ([ref]$seq)                 # BIT STRING
        if ($bits.Tag -ne 0x03) { return $null }
        $inner = $bits.Start + 1                          # skip the unused-bits octet
        $rsaKey = Read-Tlv $der ([ref]$inner)             # SEQUENCE RSAPublicKey
        if ($rsaKey.Tag -ne 0x30) { return $null }
        $keyPos = $rsaKey.Start
        $modulus = Read-Tlv $der ([ref]$keyPos)           # INTEGER n
        $exponent = Read-Tlv $der ([ref]$keyPos)          # INTEGER e
        if ($modulus.Tag -ne 0x02 -or $exponent.Tag -ne 0x02) { return $null }

        $mod = [byte[]]::new($modulus.Length)
        [Array]::Copy($der, $modulus.Start, $mod, 0, $modulus.Length)
        if ($mod.Length -gt 1 -and $mod[0] -eq 0) {
            $trimmed = [byte[]]::new($mod.Length - 1)
            [Array]::Copy($mod, 1, $trimmed, 0, $trimmed.Length)
            $mod = $trimmed
        }
        $exp = [byte[]]::new($exponent.Length)
        [Array]::Copy($der, $exponent.Start, $exp, 0, $exponent.Length)

        $parameters = New-Object System.Security.Cryptography.RSAParameters
        $parameters.Modulus = $mod
        $parameters.Exponent = $exp
        return $parameters
    } catch {
        return $null
    }
}

# Each phase records its name so a failure reports what it was doing. A bare
# "Access is denied." carries no context otherwise.
$Step = "start"
$TEMP_ROOT = "(unresolved)"
function Write-StepFailure($errorRecord) {
    $message = if ($errorRecord -is [System.Management.Automation.ErrorRecord]) {
        $errorRecord.Exception.Message
    } else {
        [string]$errorRecord
    }
    Write-Host ""
    Write-Host "ERROR: $Step failed: $message" -ForegroundColor Red
    # Match the exception type and HRESULT, not the localized message text.
    $denied = $false
    if ($errorRecord -is [System.Management.Automation.ErrorRecord]) {
        $ex = $errorRecord.Exception
        $denied = ($ex -is [System.UnauthorizedAccessException]) -or ($ex.HResult -eq -2147024891)
    }
    if ($denied -or $message -match 'denied|UnauthorizedAccess') {
        Write-Host '  This is a permissions failure. The installer writes to:' -ForegroundColor Yellow
        Write-Host "    temp:    $TEMP_ROOT" -ForegroundColor Yellow
        Write-Host "    install: $INSTALL_DIR" -ForegroundColor Yellow
        Write-Host "    cache:   $env:LOCALAPPDATA\auker (ripgrep) and $env:LOCALAPPDATA\auker-browser" -ForegroundColor Yellow
        Write-Host '  Point them elsewhere before retrying:' -ForegroundColor Yellow
        Write-Host '    $env:TMP  = "$env:USERPROFILE\tmp"' -ForegroundColor Yellow
        Write-Host '    $env:TEMP = "$env:USERPROFILE\tmp"' -ForegroundColor Yellow
        Write-Host '    $env:AUKER_INSTALL_DIR = "$env:USERPROFILE\auker\bin"' -ForegroundColor Yellow
        Write-Host '    $env:AUKER_CACHE_DIR   = "$env:USERPROFILE\auker-cache"' -ForegroundColor Yellow
        Write-Host '    $env:AUKER_BROWSER_RUNTIME_DIR = "$env:USERPROFILE\auker-browser"' -ForegroundColor Yellow
    }
}

$REPO = "reasonaryai/auker-dev"
$INSTALL_DIR = if ($env:AUKER_INSTALL_DIR) { $env:AUKER_INSTALL_DIR } else { "$env:LOCALAPPDATA\auker\bin" }

# Release public key. It authenticates checksums.txt, so a tampered archive (or
# an attacker-controlled checksum file) cannot pass verification.
# Owner: run 'task release:keygen' and paste auker-release.pub here.
$AUKER_RELEASE_PUBKEY = '-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAqisonAhetRCMmT1n/ulr
5AP1FqCa398fNTYtGt/7KeIcTE9/PyHoV5RpwZhbWx2hLKBRLBY6puFXxAWAXOTF
USjSP+MNcjRdSiDkAvjL8N6jwdQoSfaRjKstBy6VgvhQWiwjcH21VgcH98BqC0Nz
ZibXGBM41SPxdDuQZc7FtBnA3z5AmFMydBIOSp+eAloqK9leVAEHIu1QknumndGW
LwIZDvR20nJYQDVlPiRaKqhOqu5ptfvcrFr+HZNjvlXytKiDmbFaEEr1NI0znnx+
9fMCgsGVYzuNeIoSJL+kYLwHSxUHHyjHIodBcqvXYupl3leN/XjVvqxdbHOkAyga
q6mhGSNu6LIi9+aHsw5le656P1xonF9ctiyAw/uV9lmPL7Jk6fbJjHddUxcZwzkS
pwZtKZaCdmeE3fuHWXZOR+iRmYVksUGDiuErr7w13hY8f8lHKqCWyUBrWGT1RwSj
Zt4pTkdEJAM19dh2Mn0cv11wEF7u0tddNMIUZGdrtjBmc5saRKyxZOmV2FUIh4uK
C0zvcf58IKI6DJuBWy8RBgYYJWmUKs6xO1RBpV2LGvygo59dXwhyRxzuPcfWrpae
MTFWbBYntasa/cNVH9O4WY5FO2cvs+kWR2JEbiTUBnckDzIz0AOhgXR+VhQS0NzF
heVGOkn1eh9oHph1j3l0zSECAwEAAQ==
-----END PUBLIC KEY-----'

# Where release assets are downloaded from. Override only for local testing
# (the trust anchor above still decides what is accepted).
$AUKER_RELEASE_BASE_URL = if ($env:AUKER_RELEASE_BASE_URL) {
    $env:AUKER_RELEASE_BASE_URL
} else {
    "https://github.com/$REPO/releases/download"
}

# TEST-ONLY (used by .github/workflows/install-smoke.yml): trust a throwaway
# key instead of the release key so a locally built fake release can be
# installed. It is honoured only when AUKER_INSTALL_TEST=1 AND the release is
# served from this machine (http://127.0.0.1 or http://localhost); against any
# real release URL the embedded key above is the only trust anchor.
if ($env:AUKER_INSTALL_TEST -eq '1' -and $env:AUKER_TEST_PUBKEY_FILE) {
    if ($AUKER_RELEASE_BASE_URL -match '^http://(127\.0\.0\.1|localhost):') {
        $AUKER_RELEASE_PUBKEY = (Get-Content -Raw -LiteralPath $env:AUKER_TEST_PUBKEY_FILE).Trim()
    } else {
        throw "AUKER_TEST_PUBKEY_FILE is only allowed with a local release URL"
    }
}

if ($Help) {
    Write-Host "Usage: .\install.ps1 [-Version vX.Y.Z] [-WithRuntimes|-WithoutRuntimes]"
    exit 0
}

Write-Host ""
Write-Host "  Auker Dev — AI-powered coding assistant"
Write-Host ""

$arch = $env:PROCESSOR_ARCHITECTURE
if ($arch -eq "ARM64") {
    # Windows 11 on Arm runs x64 programs through its built-in emulation;
    # Windows 10 on Arm cannot, so there is no build for it.
    if ([System.Environment]::OSVersion.Version.Build -lt 22000) {
        Write-Host "ERROR: Windows on Arm needs Windows 11 to run the x64 build of auker" -ForegroundColor Red
        exit 1
    }
    Write-Host "-> Windows on Arm: installing the x64 build (runs under Windows emulation)"
} elseif ($arch -ne "AMD64") {
    Write-Host "ERROR: Unsupported architecture: $arch (only x64 and Windows 11 on Arm supported)" -ForegroundColor Red
    exit 1
}
$TARGET = "windows-amd64"

# Resolve version
if (-not $Version) {
    $Step = "resolving the latest release"
    Write-Host "-> Resolving latest release..."
    # Same source as `auker update`: the GitHub latest release first (no CDN
    # cache), the VERSION file only when the API is rate limited or unreachable.
    try {
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$REPO/releases/latest" -ErrorAction Stop `
            -Headers @{ 'Accept' = 'application/vnd.github+json'; 'Cache-Control' = 'no-cache'; 'User-Agent' = 'auker-installer' }
        if ($rel.tag_name -match '^v\d+\.\d+\.\d+') { $Version = $rel.tag_name }
    } catch { }
    if (-not $Version) {
        try {
            $Version = (Invoke-AukerWebRequest "https://raw.githubusercontent.com/$REPO/main/VERSION?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())").Content.Trim()
        } catch {
            Write-StepFailure $_
            throw
        }
    }
}
Write-Host "-> Installing auker $Version ($TARGET)..."

$DOWNLOAD_URL = "$AUKER_RELEASE_BASE_URL/$Version/auker-$Version-$TARGET.zip"
$CHECKSUM_URL = "$AUKER_RELEASE_BASE_URL/$Version/checksums.txt"
$SIGN_URL = "$AUKER_RELEASE_BASE_URL/$Version/checksums.txt.sig"

# Resolve a writable temp root: GetTempPath honours TMP before TEMP and does
# not check writability, so prove the directory works and fall back once to
# %LOCALAPPDATA%\Temp (the standard per-user writable location).
function New-AukerTempDir($root) {
    $dir = Join-Path $root "auker-install-$([System.Guid]::NewGuid())"
    try {
        New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null
        Set-Content -LiteralPath (Join-Path $dir ".write-test") -Value "ok" -ErrorAction Stop
        Remove-Item -LiteralPath (Join-Path $dir ".write-test") -Force -ErrorAction SilentlyContinue
    } catch {
        # Never leave a half-created probe directory behind.
        Remove-Item -Recurse -Force -LiteralPath $dir -ErrorAction SilentlyContinue
        throw
    }
    return $dir
}

$Step = "resolving a writable temporary directory"
$TEMP_ROOT = [System.IO.Path]::GetTempPath()
$TEMP_FALLBACK = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA "Temp" } else { $null }
$TMPDIR = $null
try {
    $TMPDIR = New-AukerTempDir $TEMP_ROOT
} catch {
    $first = $_.Exception.Message
    # GetTempPath() always ends with a separator; compare normalized roots so the
    # retry never repeats the same directory.
    $sameRoot = $TEMP_FALLBACK -and (($TEMP_ROOT.TrimEnd('\')) -eq ($TEMP_FALLBACK.TrimEnd('\')))
    if ($TEMP_FALLBACK -and -not $sameRoot) {
        Write-Host "-> $TEMP_ROOT is not writable ($first); trying $TEMP_FALLBACK"
        $TEMP_ROOT = $TEMP_FALLBACK
        try {
            $TMPDIR = New-AukerTempDir $TEMP_FALLBACK
        } catch {
            Write-StepFailure $_
            throw
        }
    } else {
        Write-StepFailure $_
        throw
    }
}

try {
    # Already installed? The receipt written by a previous install/update
    # records the version and SHA-256 of the file it installed; both must match.
    $existing = "$INSTALL_DIR\auker.exe"
    $receiptFile = "$existing.updated-version"
    if ((Test-Path -LiteralPath $existing) -and (Test-Path -LiteralPath $receiptFile)) {
        try {
            $receipt = Get-Content -Raw -LiteralPath $receiptFile | ConvertFrom-Json
            $curHash = (Get-FileHash -LiteralPath $existing -Algorithm SHA256).Hash.ToLower()
            if ($receipt.Version -eq $Version.TrimStart('v') -and $receipt.Hash -eq $curHash) {
                Write-Host "-> auker $Version is already installed in $INSTALL_DIR (nothing to do)."
                Write-Host "   If Auker Dev is open, restart it to use $Version."
                return
            }
        } catch { }
    }

    # Download
    $Step = "downloading $DOWNLOAD_URL"
    Write-Host "-> Downloading..."
    Invoke-AukerWebRequest $DOWNLOAD_URL "$TMPDIR\auker.zip"
    Invoke-AukerWebRequest $CHECKSUM_URL "$TMPDIR\checksums.txt"
    try {
        Invoke-AukerWebRequest $SIGN_URL "$TMPDIR\checksums.txt.sig"
    } catch {
        Write-Host "ERROR: missing checksums.txt.sig for $Version - refusing to install an unsigned release" -ForegroundColor Red
        throw "unsigned release refused"
    }

    # Verify the release signature before trusting checksums.txt
    if ($AUKER_RELEASE_PUBKEY -eq 'PASTE_PUBLIC_KEY_HERE') {
        Write-Host "ERROR: this installer has no release public key embedded (AUKER_RELEASE_PUBKEY)." -ForegroundColor Red
        Write-Host "       Owner: run 'task release:keygen' and paste auker-release.pub into install.ps1." -ForegroundColor Red
        throw "installer has no release public key"
    }
    $Step = "verifying the release signature"
    Write-Host "-> Verifying release signature..."
    $pubPath = "$TMPDIR\auker-release.pub"
    Set-Content -Path $pubPath -Value $AUKER_RELEASE_PUBKEY
    $verified = $false
    $data = [System.IO.File]::ReadAllBytes("$TMPDIR\checksums.txt")
    $sig = [System.IO.File]::ReadAllBytes("$TMPDIR\checksums.txt.sig")
    if (Get-Command openssl -ErrorAction SilentlyContinue) {
        & openssl dgst -sha256 -verify $pubPath -signature "$TMPDIR\checksums.txt.sig" "$TMPDIR\checksums.txt" | Out-Null
        $verified = ($LASTEXITCODE -eq 0)
    } elseif ($PSVersionTable.PSEdition -eq 'Core') {
        $rsa = [System.Security.Cryptography.RSA]::Create()
        $rsa.ImportFromPem($AUKER_RELEASE_PUBKEY)
        $verified = $rsa.VerifyData($data, $sig,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256,
            [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } else {
        # Windows PowerShell 5.1 without openssl: verify in-process with .NET.
        $parameters = ConvertFrom-SpkiPem $AUKER_RELEASE_PUBKEY
        if (-not $parameters) {
            Write-Host "ERROR: could not parse the embedded release public key." -ForegroundColor Red
            throw "unparseable release public key"
        }
        $rsa = $null
        try {
            $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
            $rsa.ImportParameters($parameters)
            $verified = $rsa.VerifyData($data, 'SHA256', $sig)
        } catch {
            $verified = $false
        } finally {
            if ($rsa) { $rsa.Dispose() }
        }
    }
    if (-not $verified) {
        Write-Host "ERROR: release signature verification FAILED - refusing to install." -ForegroundColor Red
        throw "release signature verification failed"
    }

    # Verify checksum
    $Step = "verifying the archive checksum"
    Write-Host "-> Verifying checksum..."
    $expected = (Select-String -Path "$TMPDIR\checksums.txt" -Pattern "auker-$Version-$TARGET.zip" | ForEach-Object { $_.Line.Split()[0] })
    $actual = (Get-FileHash -Path "$TMPDIR\auker.zip" -Algorithm SHA256).Hash.ToLower()
    if ($expected -ne $actual) {
        Write-Host "ERROR: Checksum mismatch!" -ForegroundColor Red
        Write-Host "  Expected: $expected" -ForegroundColor Red
        Write-Host "  Actual:   $actual" -ForegroundColor Red
        throw "checksum mismatch"
    }
    Write-Host "  Checksum OK"

    # Extract
    $Step = "extracting the archive"
    Expand-Archive -Path "$TMPDIR\auker.zip" -DestinationPath "$TMPDIR\extracted"

    # Install
    $Step = "installing auker.exe into $INSTALL_DIR"
    New-Item -ItemType Directory -Force -Path $INSTALL_DIR | Out-Null
    $target = "$INSTALL_DIR\auker.exe"
    $staged = "$INSTALL_DIR\auker.exe.new"
    # Auker Dev may be open, in any number of windows. Windows will not let a running
    # exe be overwritten or deleted, but it does let it be renamed. So: move the
    # running file aside under a name nothing can occupy, rename the new file
    # into place, and leave the open windows running their renamed image. Nobody
    # has to close anything; the next start is the new version.
    Get-ChildItem -Path "$INSTALL_DIR\auker.exe.old*" -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue   # leftovers still in use stay until their window closes
    $aside = "$INSTALL_DIR\auker.exe.old-$PID-$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())"
    $swapped = $false
    $lastError = $null
    for ($attempt = 1; $attempt -le 6 -and -not $swapped; $attempt++) {
        $movedAside = $false
        try {
            # Antivirus can hold the freshly written file for a moment: retry.
            if (-not (Test-Path -LiteralPath $staged)) {
                Copy-Item -LiteralPath "$TMPDIR\extracted\auker.exe" -Destination $staged -Force -ErrorAction Stop
            }
            if (Test-Path -LiteralPath $target) {
                Move-Item -LiteralPath $target -Destination $aside -Force -ErrorAction Stop
                $movedAside = $true
            }
            Move-Item -LiteralPath $staged -Destination $target -Force -ErrorAction Stop
            $swapped = $true
        } catch {
            $lastError = $_.Exception.Message
            # Never leave the install without a binary.
            if ($movedAside -and -not (Test-Path -LiteralPath $target)) {
                Move-Item -LiteralPath $aside -Destination $target -Force -ErrorAction SilentlyContinue
            }
            if ($attempt -lt 6) { Start-Sleep -Milliseconds (250 * $attempt) }
        }
    }
    if (-not $swapped) {
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
        # Renaming the file aside is impossible here (for example the folder is
        # not writable), so closing Auker Dev cannot be avoided: say exactly why.
        $running = @(Get-Process -Name auker -ErrorAction SilentlyContinue)
        $hint = if ($running.Count -gt 0) { " $($running.Count) auker process(es) are running (PIDs: $(($running | ForEach-Object { $_.Id }) -join ', ')); close them and run this installer again." } else { " Check the permissions of $INSTALL_DIR, or choose another folder with `$env:AUKER_INSTALL_DIR." }
        throw "could not replace $target : $lastError.$hint"
    }
    Remove-Item -LiteralPath $aside -Force -ErrorAction SilentlyContinue   # fails harmlessly while a window still runs it
    # The receipt tells open Auker Dev windows (and the auto-updater) that this release
    # is already on disk, so they only suggest a restart and never re-download.
    try {
        $hash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLower()
        Set-Content -LiteralPath "$target.updated-version" -Value ('{"Version":"' + $Version.TrimStart('v') + '","Hash":"' + $hash + '"}') -NoNewline
    } catch { }
    if (Get-Process -Name auker -ErrorAction SilentlyContinue) {
        Write-Host "  Auker Dev is open in another window: it keeps running the old version. Restart it to use $Version."
    }

    $Step = "reviewing optional dependencies"
    if ($WithRuntimes) { & "$INSTALL_DIR\auker.exe" dependencies setup --yes }
    elseif ($WithoutRuntimes) { & "$INSTALL_DIR\auker.exe" dependencies setup --later }
    else { & "$INSTALL_DIR\auker.exe" dependencies setup }
    if ($LASTEXITCODE -ne 0) { throw "Dependency setup did not complete. Run auker dependencies setup to retry." }

    # Add to PATH for current session
    $Step = "adding $INSTALL_DIR to the user PATH"
    $userPath = [Environment]::GetEnvironmentVariable("PATH", "User")
    if ($userPath -notlike "*$INSTALL_DIR*") {
        [Environment]::SetEnvironmentVariable("PATH", "$userPath;$INSTALL_DIR", "User")
        $env:PATH = "$env:PATH;$INSTALL_DIR"
    }

    Write-Host ""
    Write-Host "  -> Installed: $INSTALL_DIR\auker.exe"
    Write-Host ""
    Write-Host "  Run 'auker' to get started!"
    Write-Host "  (Restart your terminal if 'auker' is not found in PATH)"
    Write-Host "  Update later with: auker update"
} catch {
    Write-StepFailure $_
    # throw, not exit: `irm | iex` runs in the caller's session, and exit would
    # close it before the diagnosis is read. A thrown error also yields a
    # non-zero exit for `powershell -c`.
    throw
} finally {
    Remove-Item -Recurse -Force -LiteralPath $TMPDIR -ErrorAction SilentlyContinue
}
