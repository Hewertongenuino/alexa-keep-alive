@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -Command "$startup = [Environment]::GetFolderPath('Startup'); $lnkPath = Join-Path $startup 'AlexaKeepAlive.lnk'; if (Test-Path $lnkPath) { Remove-Item $lnkPath -Force; Write-Host ('Atalho removido: ' + $lnkPath) } else { Write-Host 'Atalho de inicializacao nao encontrado.' }"
pause
