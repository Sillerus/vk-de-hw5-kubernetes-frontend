param([string]$DataDir = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$Repo = $PSScriptRoot
$Csv = Join-Path $DataDir 'it_vacancies_2024.csv'

if (-not (Test-Path $Csv)) {
    Write-Host "Не найден файл $Csv"
    Write-Host 'Укажи папку с файлом: .\run_all.ps1 -DataDir C:\путь\к\папке'
    exit 1
}
docker info --format '{{.ServerVersion}}' *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Docker не отвечает: запусти Docker Desktop и дождись статуса Engine running'
    exit 1
}
Write-Host "Репозиторий: $Repo"
Write-Host "Данные:      $Csv"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
try { [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials } catch { }
function Get-File($Url, $Out) {
    if (Test-Path $Out) { return }
    Write-Host "Скачиваю $Url"
    try { Invoke-WebRequest -Uri $Url -OutFile $Out -UseBasicParsing }
    catch {
        Remove-Item $Out -ErrorAction SilentlyContinue
        Write-Host "Не удалось скачать: $($_.Exception.Message)"
        Write-Host "Скачай файл браузером и положи его как $Out, затем запусти скрипт снова"
        exit 1
    }
}
$Kind = Join-Path $Repo 'toolbox\kind'
Get-File 'https://github.com/kubernetes-sigs/kind/releases/download/v0.29.0/kind-linux-amd64' $Kind
$Bin = Join-Path $Repo 'bin'
New-Item -ItemType Directory -Force $Bin | Out-Null
$Rustfs = Join-Path $Bin 'rustfs'
if (-not (Test-Path $Rustfs)) {
    $Zip = Join-Path $Bin 'rustfs-1.0.1.zip'
    Get-File 'https://github.com/rustfs/rustfs/releases/download/1.0.1/rustfs-linux-x86_64-musl-latest.zip' $Zip
    $Tmp = Join-Path $Bin 'rustfs-unzip'
    Expand-Archive -Path $Zip -DestinationPath $Tmp -Force
    Copy-Item (Get-ChildItem $Tmp -Recurse -Filter 'rustfs' -File | Select-Object -First 1).FullName $Rustfs
    Remove-Item $Tmp -Recurse -Force
}

Write-Host '== Сборка рабочего образа hw5/toolbox'
docker build -t hw5/toolbox:1.0 (Join-Path $Repo 'toolbox')
if ($LASTEXITCODE -ne 0) { Write-Host 'Сборка hw5/toolbox не удалась'; exit 1 }

docker rm -f hw5-toolbox *> $null
Write-Host '== Прогон шагов (около 10 минут)'
docker run --rm --name hw5-toolbox `
    -v /var/run/docker.sock:/var/run/docker.sock `
    -v "${Repo}:/work/repo" `
    -v "${DataDir}:/work/data:ro" `
    hw5/toolbox:1.0 bash /work/repo/scripts/run_all.sh
exit $LASTEXITCODE
