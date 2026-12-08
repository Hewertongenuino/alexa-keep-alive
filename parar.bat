@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -Command "$procs = Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*alexa-keep-alive.ps1*' }; if ($procs) { $procs | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; Write-Host ('Alexa Keep-Alive parado (' + $procs.Count + ' processo(s) encerrado(s)).') } else { Write-Host 'Nenhum processo Alexa Keep-Alive em execucao.' }"
pause
