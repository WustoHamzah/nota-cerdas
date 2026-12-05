$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host ''
Write-Host '=========================================' -ForegroundColor Cyan
Write-Host '       NOTACERDAS - FASTAPI BACKEND' -ForegroundColor Cyan
Write-Host '=========================================' -ForegroundColor Cyan

$venvPath = Join-Path $PSScriptRoot '.venv'
$python = Join-Path $venvPath 'Scripts\python.exe'

if (-not (Test-Path $python)) {
    Write-Host 'Membuat virtual environment Python...' -ForegroundColor Yellow
    if (Get-Command py -ErrorAction SilentlyContinue) {
        $installedVersions = (& py -0p 2>$null | Out-String)
        if ($installedVersions -match '3\.12') {
            & py -3.12 -m venv $venvPath
        } elseif ($installedVersions -match '3\.11') {
            & py -3.11 -m venv $venvPath
        } else {
            & py -3 -m venv $venvPath
        }
    } elseif (Get-Command python -ErrorAction SilentlyContinue) {
        & python -m venv $venvPath
    } else {
        throw 'Python tidak ditemukan. Instal Python 3.11 atau lebih baru, lalu ulangi.'
    }
    if ($LASTEXITCODE -ne 0) { throw 'Pembuatan virtual environment gagal.' }
}
if (-not (Test-Path $python)) { throw 'Python virtual environment gagal dibuat.' }

$pythonVersion = & $python -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')"
$versionParts = $pythonVersion.Trim().Split('.')
if ([int]$versionParts[0] -lt 3 -or ([int]$versionParts[0] -eq 3 -and [int]$versionParts[1] -lt 11)) {
    throw "Python $pythonVersion terdeteksi. NotaCerdas membutuhkan Python 3.11 atau lebih baru."
}
Write-Host "Python backend: $pythonVersion" -ForegroundColor DarkGray

if (-not (Test-Path '.env')) { Copy-Item '.env.example' '.env' }
$envFile = Join-Path $PSScriptRoot '.env'
$secretMarker = Join-Path $PSScriptRoot '.secret_rotated'
$envText = Get-Content '.env' -Raw
$secretMatch = [regex]::Match($envText, '(?m)^JWT_SECRET_KEY=(.*)$')
$existingSecret = if ($secretMatch.Success) { $secretMatch.Groups[1].Value.Trim() } else { '' }
$mustRotate = (-not (Test-Path $secretMarker)) -or ($existingSecret.Length -lt 32) -or ($existingSecret -match 'GANTI_DENGAN_SECRET|CHANGE_THIS')

if ($mustRotate) {
    Write-Host 'Membuat JWT secret baru untuk instalasi ini...' -ForegroundColor Yellow
    $bytes = New-Object byte[] 64
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $rng.Dispose()
    $secret = [Convert]::ToBase64String($bytes)
    if ($secretMatch.Success) {
        $envText = [regex]::Replace($envText, '(?m)^JWT_SECRET_KEY=.*$', "JWT_SECRET_KEY=$secret")
    } else {
        $envText += "`r`nJWT_SECRET_KEY=$secret`r`n"
    }
    $utf8NoBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText($envFile, $envText, $utf8NoBom)
    New-Item -ItemType File -Path $secretMarker -Force | Out-Null
}

$requirementsHash = (Get-FileHash '.\requirements.txt' -Algorithm SHA256).Hash
$requirementsMarker = Join-Path $PSScriptRoot '.requirements.sha256'
$installedHash = if (Test-Path $requirementsMarker) { (Get-Content $requirementsMarker -Raw).Trim() } else { '' }
if ($installedHash -ne $requirementsHash) {
    Write-Host 'Memasang / memperbarui dependency backend...' -ForegroundColor Yellow
    & $python -m pip install --disable-pip-version-check -r requirements.txt
    if ($LASTEXITCODE -ne 0) { throw 'Instalasi dependency backend gagal. Periksa koneksi internet dan pesan pip.' }
    Set-Content -Path $requirementsMarker -Value $requirementsHash -NoNewline -Encoding ascii
} else {
    Write-Host 'Dependency backend sudah sesuai.' -ForegroundColor DarkGray
}

if (-not (Get-Command tesseract -ErrorAction SilentlyContinue)) {
    Write-Host 'INFO: Tesseract belum terpasang. OCR server Windows/Web tidak aktif sampai Tesseract dipasang.' -ForegroundColor DarkYellow
    Write-Host 'Jalankan INSTALL_OCR_WINDOWS.bat; OCR lokal Android tetap tersedia.' -ForegroundColor DarkYellow
}

$env:PYTHONUNBUFFERED = '1'
# Batas thread untuk menghindari lonjakan CPU/RAM pada laptop rendah spesifikasi.
$env:OMP_NUM_THREADS = '2'
$env:OPENBLAS_NUM_THREADS = '2'
$env:MKL_NUM_THREADS = '2'
$env:NUMEXPR_NUM_THREADS = '2'
Write-Host ''
Write-Host 'Backend berjalan pada http://127.0.0.1:8000' -ForegroundColor Green
Write-Host 'Dokumentasi API: http://127.0.0.1:8000/docs' -ForegroundColor Green
Write-Host 'Jangan tutup jendela terminal ini selama aplikasi digunakan.' -ForegroundColor Yellow
& $python -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 1 --log-level info
