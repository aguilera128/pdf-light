#Requires -RunAsAdministrator
# Crea la impresora virtual "PDF Light": driver PostScript de Windows + puerto local a una tubería.
# La app (pdflight.exe) escucha en esa tubería y convierte cada trabajo con Ghostscript.
# Uso (PowerShell como administrador):  .\instalar-impresora.ps1 [-GhostscriptInstaller ruta\gsXXXXXw64.exe]
param([string]$GhostscriptInstaller)

$ErrorActionPreference = 'Stop'
$nombre = 'PDF Light'
# Driver v3 (pscript5) incluido en Windows. El "Microsoft PS Class Driver" (v4) no sirve:
# pone "%%Title: MSxpsPS" en vez del nombre del documento.
# De los dos que trae Windows se usa el Imagesetter: declara la página completa como imprimible.
# El "MS Publisher Color Printer" deja márgenes (en A4, 10 mm a la derecha y 19 mm abajo) y
# recorta lo que los programas dibujan ahí. Los dos son en color.
$driver = 'MS Publisher Imagesetter'
# Puerto local a una tubería con nombre: el spooler abre una conexión por trabajo, así que dos
# trabajos seguidos no se pisan, y si la app no está en marcha esperan en la cola de Windows.
$puerto = '\\.\pipe\PDFLight'
# Puerto a fichero que usaban las versiones anteriores a la 0.7.
$puertoAntiguo = Join-Path $env:ProgramData 'PDFLight\spool\trabajo.ps'
$datos = Join-Path $env:ProgramData 'PDFLight'

New-Item -ItemType Directory -Force $datos | Out-Null
Start-Transcript -Path (Join-Path $datos 'instalar.log') -Force | Out-Null
try {
    if ($GhostscriptInstaller) {
        Write-Host "Instalando Ghostscript desde $GhostscriptInstaller"
        $p = Start-Process $GhostscriptInstaller -ArgumentList '/S' -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "El instalador de Ghostscript terminó con código $($p.ExitCode)" }
    }

    if (-not (Get-PrinterPort -Name $puerto -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $puerto }
    if (-not (Get-PrinterDriver -Name $driver -ErrorAction SilentlyContinue)) { Add-PrinterDriver -Name $driver }
    if (-not (Get-Printer -Name $nombre -ErrorAction SilentlyContinue)) {
        Add-Printer -Name $nombre -DriverName $driver -PortName $puerto
    }
    else {
        # Al cambiar de driver Windows puede volver al papel por defecto del PPD: se conserva el que había.
        $papel = (Get-PrintConfiguration -PrinterName $nombre -ErrorAction SilentlyContinue).PaperSize
        Set-Printer -Name $nombre -DriverName $driver -PortName $puerto
        if ($papel) { Set-PrintConfiguration -PrinterName $nombre -PaperSize $papel -ErrorAction SilentlyContinue }
    }
    # Tras un cambio de driver la impresora puede quedar marcada como monocroma.
    Set-PrintConfiguration -PrinterName $nombre -Color $true -ErrorAction SilentlyContinue

    # Limpieza de la instalación antigua: el puerto a fichero y su carpeta abierta a todos los usuarios.
    if (Get-PrinterPort -Name $puertoAntiguo -ErrorAction SilentlyContinue) { Remove-PrinterPort -Name $puertoAntiguo }
    $spool = Join-Path $datos 'spool'
    if (Test-Path $spool) { Remove-Item $spool -Recurse -Force }

    Get-Printer -Name $nombre | Format-List Name, DriverName, PortName
    Write-Host 'OK'
}
catch { Write-Host "ERROR: $_"; throw }
finally { Stop-Transcript | Out-Null }
