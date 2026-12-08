@echo off
chcp 65001 >nul
set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$startup = [Environment]::GetFolderPath('Startup'); $lnkPath = Join-Path $startup 'AlexaKeepAlive.lnk'; $target = Join-Path '%SCRIPT_DIR%' 'iniciar-oculto.vbs'; $ws = New-Object -ComObject WScript.Shell; $sc = $ws.CreateShortcut($lnkPath); $sc.TargetPath = 'wscript.exe'; $sc.Arguments = '\"' + $target + '\"'; $sc.WorkingDirectory = '%SCRIPT_DIR%'; $sc.Description = 'Keep-Alive Bluetooth para Echo Dot'; $sc.Save(); Write-Host ('Atalho criado em: ' + $lnkPath)"
pause
