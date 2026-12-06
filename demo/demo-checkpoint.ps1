[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Save', 'Restore')]
    [string] $Action,

    [Parameter(Mandatory)]
    [string] $DemoBase,

    [Parameter(Mandatory)]
    [string] $Checkpoint
)

$ErrorActionPreference = 'Stop'
$base = Get-Item -LiteralPath $DemoBase
$checkpointDir = Get-Item -LiteralPath $Checkpoint
foreach ($directory in $base, $checkpointDir) {
    if (!$directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Укажите обычные локальные каталоги файловой демобазы и контрольной копии.'
    }
}
if ($base.FullName -eq $checkpointDir.FullName) {
    throw 'Контрольную копию нужно хранить в отдельном каталоге.'
}

$db = (Get-Item -LiteralPath (Join-Path $base.FullName '1Cv8.1CD')).FullName
$saved = Join-Path $checkpointDir.FullName 'checkpoint.1CD'
$manifest = Join-Path $checkpointDir.FullName 'checkpoint.json'

function Copy-ClosedFile([string] $Source, [string] $Destination) {
    $sourceStream = [IO.File]::Open($Source, 'Open', 'Read', 'None')
    try {
        $targetStream = [IO.File]::Open($Destination, 'CreateNew', 'Write', 'None')
        try {
            $sourceStream.CopyTo($targetStream)
            $targetStream.Flush($true)
        } finally {
            $targetStream.Dispose()
        }
    } finally {
        $sourceStream.Dispose()
    }
}

if ($Action -eq 'Save') {
    if ((Test-Path -LiteralPath $saved) -or (Test-Path -LiteralPath $manifest)) {
        throw 'Контрольная копия уже существует. Для новой копии укажите новый пустой каталог.'
    }
    if ($PSCmdlet.ShouldProcess($db, "Создать контрольную копию в $checkpointDir")) {
        Copy-ClosedFile $db $saved
        @{
            database = $db
            sha256 = (Get-FileHash -LiteralPath $saved -Algorithm SHA256).Hash
        } | ConvertTo-Json | Set-Content -LiteralPath $manifest -Encoding UTF8
        Write-Output "Контрольная копия сохранена в $checkpointDir"
    }
    return
}

$metadata = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 | ConvertFrom-Json
if ($metadata.database -ne $db) {
    throw 'Контрольная копия относится к другой демобазе.'
}
if (!$PSCmdlet.ShouldProcess($db, 'Восстановить демобазу из контрольной копии')) {
    return
}

# Временный файл и резервная копия находятся на том же томе, что и демобаза.
$staged = Join-Path $base.FullName ("wms-restore-{0}.tmp" -f [guid]::NewGuid())
$backup = Join-Path $base.FullName ("wms-before-restore-{0}.bak" -f [guid]::NewGuid())
try {
    Copy-ClosedFile $saved $staged
    if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -ne $metadata.sha256) {
        throw 'Контрольная сумма копии не совпала. Восстановление отменено.'
    }
    # Проба отказывает при активном сеансе. Публикация и все клиенты должны быть остановлены.
    [IO.File]::Open($db, 'Open', 'ReadWrite', 'None').Dispose()
    [IO.File]::Replace($staged, $db, $backup)
} finally {
    if (Test-Path -LiteralPath $staged) {
        Remove-Item -LiteralPath $staged
    }
}
Write-Output "Демобаза восстановлена. Её состояние до отката сохранено в $backup"
