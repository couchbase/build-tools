@echo off
rem Sign a product's Windows installer or executable from latestbuilds, unless
rem it's already signed.
rem
rem Uses PRODUCT, RELEASE, VERSION, BLD_NUM, ARCHITECTURE and, for products which
rem have one, EDITION from the environment. smctl's API key and certificate
rem password must already be set up. A newly signed file is left in WORKSPACE, or
rem next to this script if that isn't set, and its name is added to
rem signed_file.txt there.

setlocal
if not defined WORKSPACE set "WORKSPACE=%~dp0."
cd /d "%WORKSPACE%" || exit /b 1
set "PATH=%PATH%;C:\Program Files (x86)\Windows Kits\8.1\bin\x64"
set "SM_HOST=https://clientauth.one.digicert.com"
set "SM_CLIENT_CERT_FILE=C:\Users\Administrator\.signingmanager\Certificate_pkcs12.p12"
set "SM_KEYPAIR_ALIAS=key_1516743357"

set "SOURCE=http://latestbuilds.service.couchbase.com/builds/latestbuilds/%PRODUCT%/%RELEASE%/%BLD_NUM%"

set "NAME="
set "EXT=msi"
if "%PRODUCT%"=="couchbase-server" set "NAME=couchbase-server-%EDITION%_%VERSION%-%BLD_NUM%-windows_%ARCHITECTURE%"
if "%PRODUCT%"=="sync_gateway" set "NAME=couchbase-sync-gateway-%EDITION%_%VERSION%-%BLD_NUM%_%ARCHITECTURE%"
if "%PRODUCT%"=="couchbase-converge-cbcmsync" (
    set "NAME=cbcmsync-windows-%ARCHITECTURE%_%VERSION%-%BLD_NUM%"
    set "EXT=exe"
)
if not defined NAME (
    echo Nothing to sign for product "%PRODUCT%", skipping
    exit /b 0
)
set "SIGNED=%NAME%.%EXT%"
set "UNSIGNED=%NAME%-unsigned.%EXT%"

call :download "%SIGNED%" || exit /b 1
if exist "%SIGNED%" (
    echo %SIGNED% is already signed
    exit /b 0
)

call :download "%UNSIGNED%" || exit /b 1
if not exist "%UNSIGNED%" (
    echo ERROR: %UNSIGNED% not found
    exit /b 1
)

rem smctl exits 0 even when it fails, eg. when we run out of signing units, so
rem check the signature itself.
smctl sign --simple --keypair-alias %SM_KEYPAIR_ALIAS% --input "%UNSIGNED%"
powershell -NoProfile -Command "$s = Get-AuthenticodeSignature '%UNSIGNED%'; $s | Format-List Status, StatusMessage, SignerCertificate, TimeStamperCertificate; if ($s.Status -ne 'Valid') { exit 1 }" || (
    echo ERROR: %UNSIGNED% has no valid signature
    exit /b 1
)

move "%UNSIGNED%" "%SIGNED%" || exit /b 1
echo %SIGNED% >> signed_file.txt || exit /b 1
exit /b 0

:download
rem A missing file isn't an error here, but anything else is. Otherwise a server
rem problem would look like an unsigned build, and we'd sign it again.
echo Downloading %SOURCE%/%~1
powershell -NoProfile -Command "try { (New-Object Net.WebClient).DownloadFile('%SOURCE%/%~1', '%~1') } catch { $e = $_.Exception.InnerException; Write-Host $e.Message; if ([int]$e.Response.StatusCode -ne 404) { exit 1 } }"
exit /b %ERRORLEVEL%
