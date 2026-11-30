#Requires -RunAsAdministrator
# Quita la impresora "PDF Light" y sus puertos. No toca Ghostscript ni el driver PostScript de Windows.
$ErrorActionPreference = 'Stop'
if (Get-Printer -Name 'PDF Light' -ErrorAction SilentlyContinue) {
    Get-PrintJob -PrinterName 'PDF Light' -ErrorAction SilentlyContinue | Remove-PrintJob
    Remove-Printer -Name 'PDF Light'
}
foreach ($puerto in '\\.\pipe\PDFLight', (Join-Path $env:ProgramData 'PDFLight\spool\trabajo.ps')) {
    if (Get-PrinterPort -Name $puerto -ErrorAction SilentlyContinue) { Remove-PrinterPort -Name $puerto }
}
Write-Host 'Impresora PDF Light eliminada.'
