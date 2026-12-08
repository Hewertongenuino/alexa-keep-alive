# Alexa Bluetooth Keep-Alive (Windows)

Solução leve e 100% nativa para Windows (PowerShell + WinMM, sem executáveis ou dependências externas) para acabar com os avisos repetidos da **Amazon Echo / Alexa** dizendo *"Agora conectado a..."* e *"Desconectado"* quando usada como caixa de som Bluetooth no PC/notebook.

> **English summary:** Zero-dependency Windows PowerShell + WinMM keep-alive utility that prevents Amazon Echo / Alexa devices (Echo Dot, Echo Pop, Echo Show, etc.) from dropping Bluetooth A2DP during silence and repeating *"Now connected to..."* announcements. Includes optional scripts to disable USB Bluetooth power-saving and the conflicting A2DP Sink (`0000110A`) profile.

---

## Por que isso acontece?

Ao conectar uma Echo (como Echo Dot 4ª/5ª geração, Echo Pop, etc.) via Bluetooth no Windows, três fatores causam quedas silenciosas de 1 segundo seguidas de reconexão imediata (e o anúncio em voz alta da Alexa):

1. **Suspensão do canal A2DP no silêncio:** quando não há áudio tocando, o Windows encerra o fluxo A2DP e a Echo/adaptador entram em economia de energia.
2. **Economia de energia do adaptador Bluetooth USB:** o Windows pode suspender temporariamente o rádio Bluetooth para economizar bateria.
3. **Conflito de perfil `A2DP SNK` (`0000110A`):** o Windows registra o perfil *A2DP Sink* junto com o *A2DP Source* (`0000110B`), causando renegociações e microdesconexões.

---

## Como este projeto resolve

1. **Fluxo contínuo inaudível (`alexa-keep-alive.ps1`):**
   - Localiza automaticamente qualquer saída de áudio contendo `Echo` no nome (ex.: `Alto-falantes (Echo Dot-XXX)`).
   - Mantém um canal de áudio aberto via `winmm.dll` com *double-buffering* contínuo de 2 segundos (senoide pura de `18 Hz` a ~`-66 dBFS`, totalmente inaudível nos alto-falantes da Echo e sem estalos).
   - Se a Echo estiver desconectada, aguarda em silêncio sem enviar áudio para os alto-falantes do notebook ou fones.
   - Se desconectar e reconectar depois, detecta e retoma automaticamente.
   - Usa *Mutex* único (`Local\AlexaBluetoothKeepAlive`) para nunca duplicar processos em segundo plano.

2. **Correção de estabilidade Bluetooth no Windows (`corrigir-bluetooth-windows.bat`):**
   - Desativa o gerenciamento de energia do adaptador Bluetooth USB no Windows.
   - Desativa apenas o perfil conflitante `A2DP SNK` (`{0000110A-...}`) da Echo, mantendo intacta a saída de áudio normal (`A2DP Source`, `{0000110B-...}`).

---

## Arquivos do repositório

| Arquivo | Função |
| --- | --- |
| `alexa-keep-alive.ps1` | Script principal (fluxo contínuo via `winmm.dll`). |
| `iniciar-oculto.vbs` | Inicia o *keep-alive* em segundo plano sem janela visível. |
| `parar.bat` | Encerra o processo em segundo plano. |
| `corrigir-bluetooth-windows.bat` / `.ps1` | **(Recomendado, requer Admin)** Desativa economia de energia do Bluetooth USB e o perfil conflitante `A2DP SNK`. |
| `reverter-bluetooth-windows.bat` / `.ps1` | Desfaz as alterações de registro/dispositivo feitas acima. |
| `ativar-com-windows.bat` | Cria um atalho na pasta **Inicializar** (`shell:startup`) para iniciar automaticamente com o Windows. |
| `desativar-com-windows.bat` | Remove o atalho da inicialização automática. |

---

## Como usar

1. **Baixe ou clone este repositório** para uma pasta no seu Windows (ex.: `C:\Ferramentas\alexa-keep-alive`).
2. **Aplique a correção do Bluetooth (apenas 1 vez):**
   - Dê dois cliques em `corrigir-bluetooth-windows.bat` e aceite a permissão de **Administrador**.
3. **Inicie o Keep-Alive em segundo plano:**
   - Dê dois cliques em `iniciar-oculto.vbs`.
4. **(Opcional) Iniciar automaticamente com o Windows:**
   - Dê dois cliques em `ativar-com-windows.bat`.

### Testar manualmente no PowerShell

```powershell
# Teste rápido de 5 segundos (cria/atualiza alexa-keep-alive.log na pasta)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\alexa-keep-alive.ps1" -RunOnce
```

### Parâmetros avançados (`alexa-keep-alive.ps1`)

| Parâmetro | Padrão | Descrição |
| --- | --- | --- |
| `-DevicePattern` | `"Echo"` | Trecho do nome do dispositivo de áudio no Windows (ex.: `"Alexa"`, `"Echo Pop"`). |
| `-Mode` | `"Continuous"` | `"Continuous"` (fluxo contínuo, recomendado) ou `"Pulse"` (pulsos periódicos). |
| `-IntervalSeconds` | `45` | Intervalo entre pulsos quando `-Mode Pulse` é usado. |
| `-PulseDurationMs` | `1500` | Duração de cada pulso no modo `Pulse`. |
| `-FallbackToDefault` | `$false` | Se definido, envia para o dispositivo padrão do Windows caso nenhuma Echo seja encontrada. |
| `-RunOnce` | `$false` | Executa um teste único (5s no modo `Continuous` ou 1 pulso no modo `Pulse`) e encerra. |

---

## Dica extra (Telefonia Viva-Voz)

Caso seu dispositivo também apareça com perfil de chamada/viva-voz instável:
1. Pressione `Win + R`, digite `control printers` e aperte Enter.
2. Clique com o botão direito na sua Echo → **Propriedades**.
3. Na aba **Serviços**, desmarque **Telefonia Viva-Voz** (*Handsfree Telephony*) e clique em **OK**.

---

## Como desinstalar / reverter

1. Execute `parar.bat` para encerrar o processo em segundo plano.
2. Execute `desativar-com-windows.bat` para remover da inicialização automática.
3. (Opcional) Execute `reverter-bluetooth-windows.bat` como Administrador para restaurar as configurações originais do adaptador Bluetooth.
4. Apague a pasta do projeto.

---

## Licença

Distribuído sob a licença **MIT**. Veja [LICENSE](LICENSE) para mais detalhes.
