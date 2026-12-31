param(
    [string]$ExecutablePath,
    [switch]$Unregister
)

# Explicit user-run, per-user registration. Never changes a default ZIP handler.
$ErrorActionPreference = 'Stop'
$classRoot = 'HKCU:\Software\Classes'
$progId = 'ComicReader.Archive'
$extensions = '.zip', '.cbz', '.tar', '.cbt', '.pdf', '.rar', '.cbr', '.7z', '.cb7', '.epub', '.tgz', '.tbz', '.tbz2', '.txz', '.gz', '.bz2', '.xz'
if ($Unregister) {
    foreach ($extension in $extensions) {
        $key = "$classRoot\$extension\OpenWithProgids"
        if (Test-Path $key) { Remove-ItemProperty -Path $key -Name $progId -ErrorAction SilentlyContinue }
    }
    if (Test-Path "$classRoot\$progId") { Remove-Item "$classRoot\$progId" -Recurse }
    return
}
if (-not $ExecutablePath -or -not (Test-Path -LiteralPath $ExecutablePath -PathType Leaf)) {
    throw 'Pass -ExecutablePath pointing to the installed comic reader executable.'
}
$executable = (Resolve-Path -LiteralPath $ExecutablePath).Path
New-Item "$classRoot\$progId\shell\open\command" -Force | Out-Null
Set-Item "$classRoot\$progId" 'Comic Reader Archive'
Set-Item "$classRoot\$progId\shell\open\command" ('"' + $executable + '" "%1"')
foreach ($extension in $extensions) {
    $key = "$classRoot\$extension\OpenWithProgids"
    New-Item $key -Force | Out-Null
    New-ItemProperty -Path $key -Name $progId -PropertyType String -Value '' -Force | Out-Null
}
Write-Output 'Comic Reader is available in Open with for comic archives, EPUB and PDF. Choose the default app in Windows Settings if desired.'
