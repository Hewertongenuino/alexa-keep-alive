$ErrorActionPreference = "Stop"

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Solicitando permissao de Administrador..."
    Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $PSCommandPath + '"')) -Verb RunAs
    exit 0
}

Write-Host "=== Aplicando correcoes Bluetooth do Windows para Amazon Echo / Alexa ===" -ForegroundColor Cyan
Write-Host ""

try {
    $usbBtAdapters = @(Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like "USB\*" })
    $powerItems = @(Get-WmiObject -Namespace root\wmi -Class MSPower_DeviceEnable -ErrorAction SilentlyContinue)
    $powerChanged = 0

    if ($usbBtAdapters.Count -gt 0 -and $powerItems.Count -gt 0) {
        foreach ($adapter in $usbBtAdapters) {
            $prefix = $adapter.InstanceId
            $matchedPower = @($powerItems | Where-Object { $_.InstanceName -like "$prefix*" })
            foreach ($item in $matchedPower) {
                $item.Enable = $false
                $item.Put() | Out-Null
                $powerChanged++
                Write-Host ("[OK] Economia de energia desativada em: " + $adapter.FriendlyName + " (" + $item.InstanceName + ")") -ForegroundColor Green
            }
        }
    }

    if ($powerChanged -eq 0) {
        Write-Host "[AVISO] Nenhum adaptador Bluetooth USB com gerenciamento de energia encontrado." -ForegroundColor Yellow
    }

    $a2dpSinks = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object {
        $_.InstanceId -like "BTHENUM\{0000110A-*" -and ($_.FriendlyName -like "*Echo*" -or $_.FriendlyName -like "*Alexa*")
    })

    if ($a2dpSinks.Count -gt 0) {
        foreach ($dev in $a2dpSinks) {
            if ($dev.Status -eq "OK") {
                Disable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false
                Write-Host ("[OK] Perfil conflitante desativado: " + $dev.FriendlyName + " (" + $dev.InstanceId + ")") -ForegroundColor Green
            }
            else {
                Write-Host ("[INFO] Perfil ja estava desativado: " + $dev.FriendlyName + " (Status=" + $dev.Status + ")") -ForegroundColor Gray
            }
        }
    }
    else {
        Write-Host "[AVISO] Nenhum perfil A2DP SNK de Echo/Alexa encontrado (verifique se a Alexa esta pareada)." -ForegroundColor Yellow
    }
}
catch {
    Write-Host ("[ERRO] " + $_.Exception.Message) -ForegroundColor Red
}

Write-Host ""
Write-Host "Concluido! Se o Bluetooth ainda estiver conectado, desconecte e reconecte a Echo uma vez."
Read-Host "Pressione Enter para fechar" | Out-Null
