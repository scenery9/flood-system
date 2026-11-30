# JKR incident logger, run on this PC by Windows Task Scheduler twice a day (12:30 and 21:30,
# "run as soon as possible after a missed start" off, so a switched-off laptop does not catch up at startup).
#
# Why here and not in GitHub Actions / Supabase: bencana.jkr.gov.my refuses connections
# from cloud servers outside Malaysia (both GitHub's runners and Supabase time out at the
# TCP handshake), but answers a Malaysian home connection at once.
#
# Needs logger\.env (gitignored, never commit it) with two lines:
#   SUPABASE_URL=https://<project>.supabase.co
#   SUPABASE_SECRET_KEY=<secret key>
# Each run appends to logger\jkr_local.log.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$python = 'D:\Anaconda\python.exe'
$log = Join-Path $here 'jkr_local.log'

foreach ($line in Get-Content (Join-Path $here '.env')) {
    if ($line -match '^\s*([A-Z_]+)\s*=\s*(.+?)\s*$') {
        Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2]
    }
}

Set-Location $here
Add-Content $log "=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
# cmd does the redirect: PowerShell 5.1 turns native stderr into errors under 'Stop', and Out-File can hit a locked log.
$env:PYTHONIOENCODING = 'utf-8'
cmd /c "`"$python`" -m jps_logger.jkr collect >> `"$log`" 2>&1"
exit $LASTEXITCODE
