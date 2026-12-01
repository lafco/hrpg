# Instala ou atualiza o hrpg (mesa de RPG) no Windows, sem instalador.
#
# Baixa o zip da ultima release, extrai em %LOCALAPPDATA%\Programs\hrpg e cria
# atalhos no Menu Iniciar e na Area de Trabalho. O banco fica em
# %LOCALAPPDATA%\hrpg e nao e tocado por atualizacoes.
#
# Uso rapido:
#   irm https://raw.githubusercontent.com/lafco/hrpg/main/scripts/install-windows.ps1 | iex
#
# Opcoes:
#   -Launch     abre o hrpg depois de instalar
#   -Autostart  tambem cria o atalho na pasta de inicializacao do Windows
#   -Uninstall  remove atalhos e o programa (mantem os dados)
param(
    [switch]$Launch,
    [switch]$Autostart,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

# Garante TLS 1.2 no Windows PowerShell 5.1.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repo = 'lafco/hrpg'
$destino = Join-Path $env:LOCALAPPDATA 'Programs\hrpg'
$iniciar = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$atalhoIniciar = Join-Path $iniciar 'hrpg.lnk'
$areaTrabalho = [Environment]::GetFolderPath('Desktop')
$atalhoDesktop = Join-Path $areaTrabalho 'hrpg.lnk'
$autostartDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
$atalhoAuto = Join-Path $autostartDir 'hrpg.lnk'
$vbs = Join-Path $destino 'hrpg.vbs'

function Novo-Atalho($caminho, $alvo) {
    $shell = New-Object -ComObject WScript.Shell
    $atalho = $shell.CreateShortcut($caminho)
    $atalho.TargetPath = 'wscript.exe'
    $atalho.Arguments = "`"$alvo`""
    $atalho.WorkingDirectory = $destino
    $atalho.IconLocation = "$destino\hrpg.ico"
    $atalho.Description = 'hrpg - mesa de RPG'
    $atalho.Save()
}

if ($Uninstall) {
    foreach ($atalho in @($atalhoIniciar, $atalhoDesktop, $atalhoAuto)) {
        Remove-Item $atalho -Force -ErrorAction SilentlyContinue
    }
    Get-Process hrpg -ErrorAction SilentlyContinue | Stop-Process -Force
    Remove-Item $destino -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "hrpg removido. Os dados continuam em $env:LOCALAPPDATA\hrpg"
    return
}

Write-Host "Buscando a ultima release do hrpg..."
$releases = @(Invoke-RestMethod `
    -Uri "https://api.github.com/repos/$repo/releases?per_page=100" `
    -Headers @{ 'User-Agent' = 'hrpg-installer' })

$release = $releases |
    Where-Object { $_.assets.name -like 'hrpg-windows-*.zip' } |
    Select-Object -First 1

if (-not $release) {
    throw "Nenhum hrpg-windows-*.zip encontrado nas releases. Rode o workflow de release primeiro."
}

$asset = $release.assets |
    Where-Object { $_.name -like 'hrpg-windows-*.zip' } |
    Select-Object -First 1

$tmp = Join-Path $env:TEMP $asset.name
Write-Host "Baixando $($release.tag_name) ($($asset.name))..."
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $tmp -UseBasicParsing

# Fecha o hrpg em execucao: o .exe travado impede a troca.
Get-Process hrpg -ErrorAction SilentlyContinue | Stop-Process -Force

$staging = Join-Path $env:TEMP 'hrpg-unzip'
Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
Expand-Archive -Path $tmp -DestinationPath $staging -Force
Remove-Item $tmp -Force -ErrorAction SilentlyContinue

# O zip traz uma pasta <produto>-windows-x86_64/ na raiz. Zips antigos (antes
# de 2026-12) vinham com os arquivos soltos: aceita os dois formatos.
$origem = Get-ChildItem $staging -Directory | Select-Object -First 1
$raiz = if ($origem) { $origem.FullName } else { $staging }

New-Item -ItemType Directory -Force -Path $destino | Out-Null
Copy-Item (Join-Path $raiz '*') $destino -Recurse -Force
Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $vbs)) {
    throw "Instalacao incompleta: $vbs nao encontrado."
}

Novo-Atalho $atalhoIniciar $vbs
Novo-Atalho $atalhoDesktop $vbs
if ($Autostart) { Novo-Atalho $atalhoAuto $vbs }

Write-Host "hrpg instalado em $destino"
Write-Host "Abra pelo atalho 'hrpg' no Menu Iniciar (ou na Area de Trabalho)."
Write-Host "Banco e imagens: $env:LOCALAPPDATA\hrpg"

if ($Launch) {
    Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$vbs`""
}
