param(
    [Parameter(Mandatory = $false)]
    [ValidateSet('Release', 'Patch')]
    [string]$Tipo,

    [Parameter(Mandatory = $false)]
    [string]$ApliclassVersion,

    [Parameter(Mandatory = $false)]
    [string]$ApliclassNumber,

    [Parameter(Mandatory = $false)]
    [string]$Year,

    [Parameter(Mandatory = $false)]
    [string]$Version,

    [Parameter(Mandatory = $false)]
    [string]$Publicaciones = '\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS',

    [Parameter(Mandatory = $false)]
    [Alias('Columbus')]
    [string]$ColumbusUpdate,

    [Parameter(Mandatory = $false)]
    [string]$LocalFolder = "$env:TEMP\SMEOS_PREP"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:SmeosLocalPathForCleanup = $null
$script:LocalFolderPathForCleanup = $null

function Join-PathSafe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Base,

        [Parameter(Mandatory = $true)]
        [string[]]$Child
    )

    $path = $Base
    foreach ($part in $Child) {
        $path = Join-Path -Path $path -ChildPath $part
    }

    return $path
}

function Assert-FolderExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "No existe la carpeta requerida: $Path"
    }
}

function Assert-FileExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "No existe el fichero requerido: $Path"
    }
}

function New-CleanFolder {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force
    }

    New-Item -ItemType Directory -Path $Path -Force | Out-Null
}

function New-Folder {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    New-Item -ItemType Directory -Path $Path -Force | Out-Null
}

function Remove-FileIfExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Remove-Item -LiteralPath $Path -Force
    }
}

function Clear-SmeosLocalTemp {
    if (-not [string]::IsNullOrWhiteSpace($script:SmeosLocalPathForCleanup) -and
        (Test-Path -LiteralPath $script:SmeosLocalPathForCleanup)) {
        Write-Host "Limpiando temporales locales: $script:SmeosLocalPathForCleanup"
        Remove-Item -LiteralPath $script:SmeosLocalPathForCleanup -Recurse -Force
    }

    if (-not [string]::IsNullOrWhiteSpace($script:LocalFolderPathForCleanup) -and
        (Test-Path -LiteralPath $script:LocalFolderPathForCleanup)) {
        $remainingItems = @(Get-ChildItem -LiteralPath $script:LocalFolderPathForCleanup -Force)
        if ($remainingItems.Count -eq 0) {
            Write-Host "Limpiando carpeta temporal superior: $script:LocalFolderPathForCleanup"
            Remove-Item -LiteralPath $script:LocalFolderPathForCleanup -Force
        }
    }
}

function Copy-FolderContents {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    Assert-FolderExists -Path $Source
    New-Folder -Path $Destination
    Get-ChildItem -LiteralPath $Source -Force | Copy-Item -Destination $Destination -Recurse -Force
}

function Format-BytesAsGb {
    param(
        [Parameter(Mandatory = $true)]
        [long]$Bytes
    )

    return ([math]::Round($Bytes / 1GB, 2)).ToString()
}

function Get-FolderSizeBytes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    Assert-FolderExists -Path $Path
    $size = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $size) {
        return 0
    }

    return [long]$size
}

function Get-AvailableSpaceBytes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $fileSystemObject = New-Object -ComObject Scripting.FileSystemObject
    $driveName = $fileSystemObject.GetDriveName($Path)
    if ([string]::IsNullOrWhiteSpace($driveName)) {
        throw "No se ha podido obtener la unidad o recurso de red para: $Path"
    }

    $drive = $fileSystemObject.GetDrive($driveName)
    return [long]$drive.AvailableSpace
}

function Assert-EnoughSpaceForCopy {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $sourceSize = Get-FolderSizeBytes -Path $Source
    $availableSpace = Get-AvailableSpaceBytes -Path $Destination
    $minimumFreeSpaceAfterCopy = 100MB
    $requiredSpace = $sourceSize + $minimumFreeSpaceAfterCopy

    if ($availableSpace -lt $requiredSpace) {
        throw "Espacio insuficiente en destino. La carpeta origen ocupa $(Format-BytesAsGb -Bytes $sourceSize) GB y hay $(Format-BytesAsGb -Bytes $availableSpace) GB libres en el destino. Libere espacio en el recurso de red antes de ejecutar la automatizacion."
    }
}

function Get-RelativeFilePaths {
    param(
        [Parameter(Mandatory = $true)]
        [string]$BasePath
    )

    Assert-FolderExists -Path $BasePath
    $baseFullPath = [System.IO.Path]::GetFullPath($BasePath).TrimEnd('\')

    return @(Get-ChildItem -LiteralPath $BasePath -Recurse -Force -File | ForEach-Object {
        [System.IO.Path]::GetFullPath($_.FullName).Substring($baseFullPath.Length + 1)
    } | Sort-Object)
}

function Assert-SameFileSet {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    $sourceFiles = @(Get-RelativeFilePaths -BasePath $SourcePath)
    $destinationFiles = @(Get-RelativeFilePaths -BasePath $DestinationPath)
    $missingFiles = @($sourceFiles | Where-Object { $destinationFiles -notcontains $_ })

    if ($missingFiles.Count -gt 0) {
        throw "No se han copiado todos los ficheros de GenericUpdate. Faltan: $($missingFiles -join ', ')"
    }
}

function Resolve-ApliclassVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PublicacionesPath,

        [Parameter(Mandatory = $false)]
        [string]$VersionName,

        [Parameter(Mandatory = $false)]
        [string]$VersionNumber
    )

    if (-not [string]::IsNullOrWhiteSpace($VersionName) -and -not [string]::IsNullOrWhiteSpace($VersionNumber)) {
        throw "Indique solo uno de estos parametros: -ApliclassVersion o -ApliclassNumber."
    }

    Assert-FolderExists -Path $PublicacionesPath

    if (-not [string]::IsNullOrWhiteSpace($VersionName)) {
        $path = Join-PathSafe -Base $PublicacionesPath -Child @($VersionName)
        Assert-FolderExists -Path $path
        return [PSCustomObject]@{
            FolderName = $VersionName
            Number = $null
        }
    }

    if ([string]::IsNullOrWhiteSpace($VersionNumber)) {
        $VersionNumber = Read-Host "Indica la version numerica de APLICLASS (ejemplo: 21.85.000)"
    }

    if ($VersionNumber -notmatch '^\d{2}\.\d{2}\.\d{3}$') {
        throw "La version numerica debe tener el formato NN.NN.NNN. Ejemplo: 21.85.000"
    }

    $folderName = "Apli_CLASS_$($VersionNumber.Replace('.', ''))"
    $folderPath = Join-PathSafe -Base $PublicacionesPath -Child @($folderName)
    Assert-FolderExists -Path $folderPath
    Write-Host "Carpeta APLICLASS seleccionada: $folderName"

    return [PSCustomObject]@{
        FolderName = $folderName
        Number = $VersionNumber
    }
}

function Resolve-Year {
    param(
        [Parameter(Mandatory = $false)]
        [string]$YearValue,

        [Parameter(Mandatory = $false)]
        [string]$ApliclassNumberValue
    )

    if (-not [string]::IsNullOrWhiteSpace($YearValue)) {
        return $YearValue
    }

    if ([string]::IsNullOrWhiteSpace($ApliclassNumberValue)) {
        throw "Debe indicar -Year cuando se usa -ApliclassVersion sin -ApliclassNumber."
    }

    if ($ApliclassNumberValue -notmatch '^(\d{2})\.\d{2}\.\d{3}$') {
        throw "No se puede calcular Year. La version numerica debe tener el formato NN.NN.NNN."
    }

    $shortYear = [int]$Matches[1]
    return (2005 + $shortYear).ToString()
}

function Resolve-Version {
    param(
        [Parameter(Mandatory = $false)]
        [string]$VersionValue,

        [Parameter(Mandatory = $false)]
        [string]$ApliclassNumberValue
    )

    if (-not [string]::IsNullOrWhiteSpace($VersionValue)) {
        return $VersionValue
    }

    if ([string]::IsNullOrWhiteSpace($ApliclassNumberValue)) {
        throw "Debe indicar -Version cuando se usa -ApliclassVersion sin -ApliclassNumber."
    }

    return $ApliclassNumberValue
}

function Resolve-Tipo {
    param(
        [Parameter(Mandatory = $false)]
        [string]$TipoValue,

        [Parameter(Mandatory = $false)]
        [string]$VersionValue
    )

    if (-not [string]::IsNullOrWhiteSpace($TipoValue)) {
        return $TipoValue
    }

    if ($VersionValue -notmatch '^\d{2,4}\.\d{2}\.(\d{3})$') {
        throw "No se puede calcular Tipo. Indique -Tipo Release o -Tipo Patch."
    }

    if ($Matches[1] -eq '000') {
        return 'Release'
    }

    return 'Patch'
}

function Get-PreviousVersionPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ColumbusYearPath,

        [Parameter(Mandatory = $true)]
        [string]$CurrentVersion
    )

    Assert-FolderExists -Path $ColumbusYearPath

    $previous = Get-ChildItem -LiteralPath $ColumbusYearPath -Directory |
        Where-Object { $_.Name -ne $CurrentVersion } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    if ($null -eq $previous) {
        throw "No se ha encontrado una version anterior en: $ColumbusYearPath"
    }

    return $previous.FullName
}

function Get-PreviousReleaseVersionPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ColumbusYearPath,

        [Parameter(Mandatory = $true)]
        [string]$CurrentVersion
    )

    Assert-FolderExists -Path $ColumbusYearPath

    $previousRelease = Get-ChildItem -LiteralPath $ColumbusYearPath -Directory |
        Where-Object { $_.Name -ne $CurrentVersion -and $_.Name -match '^\d{2,4}\.\d{2}\.000$' } |
        Sort-Object Name -Descending |
        Select-Object -First 1

    if ($null -eq $previousRelease) {
        throw "No se ha encontrado una version release anterior en: $ColumbusYearPath"
    }

    return $previousRelease.FullName
}

function Write-VersionData {
    param(
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,

        [Parameter(Mandatory = $true)]
        [string]$CurrentPath,

        [Parameter(Mandatory = $true)]
        [string]$PreviousPath
    )

    $content = @(
        "CurrentVersionPath=$CurrentPath"
        "PreviousVersionPath=$PreviousPath"
        "GeneratedAt=$((Get-Date).ToString('s'))"
    )

    Set-Content -LiteralPath $OutputPath -Value $content -Encoding UTF8
}

function Compress-PreparedApliclassFolder {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PreparedApliclassPath,

        [Parameter(Mandatory = $true)]
        [string]$ZipPath
    )

    Assert-FolderExists -Path $PreparedApliclassPath

    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force
    }

    $itemsToCompress = @(Get-ChildItem -LiteralPath $PreparedApliclassPath -Force)
    if ($itemsToCompress.Count -eq 0) {
        throw "No hay contenido para comprimir en: $PreparedApliclassPath"
    }

    $itemsToCompress | Compress-Archive -DestinationPath $ZipPath -CompressionLevel Optimal
}

function Update-GenericUpdateBat {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$CollectionText,

        [Parameter(Mandatory = $true)]
        [string]$PreviousVersion,

        [Parameter(Mandatory = $true)]
        [string]$CurrentVersion
    )

    Assert-FileExists -Path $Path
    Set-ItemProperty -LiteralPath $Path -Name IsReadOnly -Value $false

    $knownTexts = @(
        'Sage 200c Standard',
        'Sage 200c',
        'Sage Despachos Connected'
    )

    $content = Get-Content -LiteralPath $Path -Raw
    foreach ($knownText in $knownTexts) {
        $content = $content.Replace($knownText, $CollectionText)
    }

    $previousFullVersion = Convert-ToFullVersionName -VersionName $PreviousVersion
    $currentFullVersion = Convert-ToFullVersionName -VersionName $CurrentVersion
    $versionReplacementPairs = @(
        @{ Old = $previousFullVersion; New = $currentFullVersion },
        @{ Old = $previousFullVersion.Replace('.', ''); New = $currentFullVersion.Replace('.', '') },
        @{ Old = $PreviousVersion; New = $CurrentVersion },
        @{ Old = $PreviousVersion.Replace('.', ''); New = $CurrentVersion.Replace('.', '') }
    )

    foreach ($pair in $versionReplacementPairs) {
        if (-not [string]::IsNullOrWhiteSpace($pair.Old)) {
            $content = $content.Replace($pair.Old, $pair.New)
        }
    }

    $content = [regex]::Replace(
        $content,
        '(?<!\d)20\d{2}\.\d{2}\.\d{3}(?!\d)',
        $currentFullVersion
    )

    if ($content -notmatch 'set\s+.*trace.*=F:\\MuranoTemp\\GenericUpdate\.txt') {
        $content = $content.TrimEnd() + [Environment]::NewLine + 'set *trace*=F:\MuranoTemp\GenericUpdate.txt' + [Environment]::NewLine
    }

    Set-Content -LiteralPath $Path -Value $content -Encoding Default

    $updatedContent = Get-Content -LiteralPath $Path -Raw
    if ($updatedContent -notlike "*$CollectionText*") {
        throw "No se ha encontrado el texto '$CollectionText' en: $Path"
    }

    if ($updatedContent -notlike '*set *trace*=F:\MuranoTemp\GenericUpdate.txt*') {
        throw "No se ha encontrado el texto de trace en: $Path"
    }

    if ($updatedContent -notlike "*$currentFullVersion*") {
        throw "No se ha encontrado la version actual '$currentFullVersion' en: $Path"
    }
}

function Assert-FileContainsText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Text
    )

    Assert-FileExists -Path $Path

    $content = Get-Content -LiteralPath $Path -Raw
    if ($content -notlike "*$Text*") {
        throw "No se ha encontrado el texto '$Text' en: $Path"
    }
}

function Update-CollectionNameInfo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$CollectionText
    )

    Assert-FileExists -Path $Path
    Set-ItemProperty -LiteralPath $Path -Name IsReadOnly -Value $false

    Set-Content -LiteralPath $Path -Value $CollectionText -Encoding Default
    Assert-FileContainsText -Path $Path -Text $CollectionText
}

function Compress-FolderContents {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$ZipPath
    )

    Assert-FolderExists -Path $SourcePath

    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force
    }

    $itemsToCompress = @(Get-ChildItem -LiteralPath $SourcePath -Force)
    if ($itemsToCompress.Count -eq 0) {
        throw "No hay contenido para comprimir en: $SourcePath"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $SourcePath,
        $ZipPath,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false
    )
}

function Convert-ToFullVersionName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$VersionName
    )

    if ($VersionName -notmatch '^(\d{2})\.(\d{2})\.(\d{3})$') {
        return $VersionName
    }

    $year = (2005 + [int]$Matches[1]).ToString()
    return "$year.$($Matches[2]).$($Matches[3])"
}

function Get-GenericUpdateProductNames {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CollectionName
    )

    switch ($CollectionName) {
        'Sage200cSTD' { return @('Sage200cSTD', 'Sage200cStd', 'Sage200c') }
        'SDcSTD' { return @('SDcSTD', 'SDCstd', 'SDCStd', 'SDC') }
        default { return @($CollectionName) }
    }
}

function Test-GenericUpdateZipName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipName,

        [Parameter(Mandatory = $true)]
        [string[]]$ProductNames,

        [Parameter(Mandatory = $true)]
        [string[]]$VersionNames
    )

    $hasProductName = $false
    foreach ($productName in $ProductNames) {
        if ($ZipName -like "*$productName*") {
            $hasProductName = $true
            break
        }
    }

    if (-not $hasProductName) {
        return $false
    }

    foreach ($versionName in $VersionNames) {
        if ($ZipName -like "*$versionName*") {
            return $true
        }
    }

    return $false
}

function Get-GenericUpdatePackageInfo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PreviousCollectionPath,

        [Parameter(Mandatory = $true)]
        [string]$CurrentVersion
    )

    $collectionName = Split-Path -Leaf $PreviousCollectionPath
    $previousVersionName = Split-Path -Leaf (Split-Path -Parent $PreviousCollectionPath)
    $previousVersionCompact = $previousVersionName.Replace('.', '')
    $previousFullVersionName = Convert-ToFullVersionName -VersionName $previousVersionName
    $previousFullVersionCompact = $previousFullVersionName.Replace('.', '')
    $currentVersionCompact = $CurrentVersion.Replace('.', '')
    $currentFullVersionName = Convert-ToFullVersionName -VersionName $CurrentVersion
    $currentFullVersionCompact = $currentFullVersionName.Replace('.', '')
    $productNames = Get-GenericUpdateProductNames -CollectionName $collectionName
    $versionNames = @(
        $previousVersionName,
        $previousVersionCompact,
        $previousFullVersionName,
        $previousFullVersionCompact
    )

    $genericUpdateZipCandidates = @(Get-ChildItem -LiteralPath $PreviousCollectionPath -File -Filter 'GenericUpdate*.zip' |
        Where-Object {
            Test-GenericUpdateZipName -ZipName $_.Name -ProductNames $productNames -VersionNames $versionNames
        } |
        Sort-Object LastWriteTime -Descending)

    if ($genericUpdateZipCandidates.Count -eq 0) {
        $genericUpdateZipCandidates = @(Get-ChildItem -LiteralPath $PreviousCollectionPath -File -Filter 'GenericUpdate*.zip' |
            Where-Object {
                $zipName = $_.Name
                @($productNames | Where-Object { $zipName -like "*$_*" }).Count -gt 0
            } |
            Sort-Object LastWriteTime -Descending)
    }

    if ($genericUpdateZipCandidates.Count -eq 0) {
        throw "No existe ZIP GenericUpdate con nomenclatura de version/producto en: $PreviousCollectionPath"
    }

    if ($genericUpdateZipCandidates.Count -gt 1) {
        $candidateNames = ($genericUpdateZipCandidates | ForEach-Object { $_.Name }) -join ', '
        throw "Hay varios ZIP GenericUpdate candidatos para $collectionName en ${PreviousCollectionPath}: $candidateNames"
    }

    $genericUpdateZip = $genericUpdateZipCandidates[0].FullName
    $outputZipName = [System.IO.Path]::GetFileName($genericUpdateZip)
    $replacementPairs = @(
        @{ Old = $previousFullVersionName; New = $currentFullVersionName },
        @{ Old = $previousFullVersionCompact; New = $currentFullVersionCompact },
        @{ Old = $previousVersionName; New = $CurrentVersion },
        @{ Old = $previousVersionCompact; New = $currentVersionCompact }
    )

    foreach ($pair in $replacementPairs) {
        if ($outputZipName -like "*$($pair.Old)*") {
            $outputZipName = $outputZipName.Replace($pair.Old, $pair.New)
            break
        }
    }

    if ($outputZipName -eq [System.IO.Path]::GetFileName($genericUpdateZip)) {
        $outputZipName = "GenericUpdate_$CurrentVersion`_$collectionName.zip"
    }

    return [PSCustomObject]@{
        SourceZipPath = $genericUpdateZip
        OutputZipName = $outputZipName
        OutputFolderName = [System.IO.Path]::GetFileNameWithoutExtension($outputZipName)
    }
}

function Get-GenericUpdateContentRoot {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExtractPath
    )

    $directBatPath = Join-PathSafe -Base $ExtractPath -Child @('GenericUpdate.bat')
    if (Test-Path -LiteralPath $directBatPath -PathType Leaf) {
        return $ExtractPath
    }

    $genericUpdateFolder = Join-PathSafe -Base $ExtractPath -Child @('GenericUpdate')
    $genericUpdateBatPath = Join-PathSafe -Base $genericUpdateFolder -Child @('GenericUpdate.bat')
    if (Test-Path -LiteralPath $genericUpdateBatPath -PathType Leaf) {
        return $genericUpdateFolder
    }

    $folderWithBat = Get-ChildItem -LiteralPath $ExtractPath -Directory -Recurse |
        Where-Object { Test-Path -LiteralPath (Join-PathSafe -Base $_.FullName -Child @('GenericUpdate.bat')) -PathType Leaf } |
        Select-Object -First 1

    if ($null -eq $folderWithBat) {
        throw "No se ha encontrado GenericUpdate.bat dentro del ZIP descomprimido: $ExtractPath"
    }

    return $folderWithBat.FullName
}

function Copy-GenericUpdateFromZip {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceZipPath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationGenericUpdatePath
    )

    Write-Host "Usando GenericUpdate origen: $SourceZipPath"
    New-CleanFolder -Path $DestinationGenericUpdatePath

    $tempExtractPath = Join-PathSafe -Base ([System.IO.Path]::GetTempPath()) -Child @("SmeosGenericUpdate_$([guid]::NewGuid().ToString('N'))")
    try {
        New-CleanFolder -Path $tempExtractPath
        Expand-Archive -LiteralPath $SourceZipPath -DestinationPath $tempExtractPath -Force
        $contentRoot = Get-GenericUpdateContentRoot -ExtractPath $tempExtractPath
        Copy-FolderContents -Source $contentRoot -Destination $DestinationGenericUpdatePath
        Assert-SameFileSet -SourcePath $contentRoot -DestinationPath $DestinationGenericUpdatePath
        Get-ChildItem -LiteralPath $DestinationGenericUpdatePath -Recurse -Force -File | ForEach-Object {
            Set-ItemProperty -LiteralPath $_.FullName -Name IsReadOnly -Value $false
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempExtractPath) {
            Remove-Item -LiteralPath $tempExtractPath -Recurse -Force
        }
    }
}

$collectionsByType = @{
    Release = @('Sage200cSTD', 'Sage200c', 'SDC', 'SDcSTD')
    Patch   = @('Sage200c', 'SDC')
}

$zipRules = @(
    @{
        Collection = 'Sage200c'
        FileCloned = 'InstalarSage200c.cfg'
        FileDeleted = 'InstalarDespachosFLc200.cfg'
    },
    @{
        Collection = 'SDC'
        FileCloned = 'InstalarDespachosFLc200.cfg'
        FileDeleted = 'InstalarSage200c.cfg'
    }
)

$genericUpdateRules = @(
    @{
        Collection = 'Sage200c'
        BatText = 'Sage 200c'
        InfoText = 'Sage 200c Online'
    },
    @{
        Collection = 'Sage200cSTD'
        BatText = 'Sage 200c Standard'
        InfoText = 'Sage 200c Standard Online'
    },
    @{
        Collection = 'SDC'
        BatText = 'Sage Despachos Connected'
        InfoText = 'Sage Despachos Connected'
    },
    @{
        Collection = 'SDcSTD'
        BatText = 'Sage Despachos Connected'
        InfoText = 'Sage Despachos Connected Estandar'
    }
)

trap {
    $originalError = $_
    try {
        Clear-SmeosLocalTemp
    }
    catch {
        Write-Warning "No se han podido limpiar los temporales locales: $($_.Exception.Message)"
    }

    Write-Error $originalError
    exit 1
}

$apliclass = Resolve-ApliclassVersion -PublicacionesPath $Publicaciones -VersionName $ApliclassVersion -VersionNumber $ApliclassNumber
$ApliclassVersion = $apliclass.FolderName
$Year = Resolve-Year -YearValue $Year -ApliclassNumberValue $apliclass.Number
$Version = Resolve-Version -VersionValue $Version -ApliclassNumberValue $apliclass.Number
$Tipo = Resolve-Tipo -TipoValue $Tipo -VersionValue $Version
if ([string]::IsNullOrWhiteSpace($ColumbusUpdate)) {
    $ColumbusUpdate = Join-PathSafe -Base $Publicaciones -Child @('ColumbusUpdates')
}
Write-Host "Tipo seleccionado: $Tipo"
Write-Host "Anio ColumbusUpdate seleccionado: $Year"
Write-Host "Version ColumbusUpdate seleccionada: $Version"

$smeosLocalPath = Join-PathSafe -Base $LocalFolder -Child @('SMEOS')
$script:SmeosLocalPathForCleanup = $smeosLocalPath
$script:LocalFolderPathForCleanup = $LocalFolder
$publicVersionPath = Join-PathSafe -Base $Publicaciones -Child @($ApliclassVersion)
$columbusYearPath = Join-PathSafe -Base $ColumbusUpdate -Child @($Year)
$columbusVersionPath = Join-PathSafe -Base $columbusYearPath -Child @($Version)
$columbusApliclassPath = Join-PathSafe -Base $columbusVersionPath -Child @($ApliclassVersion)
$localApliclassPath = Join-PathSafe -Base $smeosLocalPath -Child @($ApliclassVersion)

Write-Host "Step 01 - Recreando carpeta local SMEOS"
New-CleanFolder -Path $smeosLocalPath
Assert-FolderExists -Path $smeosLocalPath

Write-Host "Step 02 - Moviendo version actual a ColumbusUpdate"
Assert-FolderExists -Path $publicVersionPath
New-Folder -Path $columbusYearPath
New-CleanFolder -Path $columbusVersionPath
Assert-EnoughSpaceForCopy -Source $publicVersionPath -Destination $columbusVersionPath
New-Folder -Path $columbusApliclassPath
Copy-FolderContents -Source $publicVersionPath -Destination $columbusApliclassPath

Write-Host "Step 03 - Creando carpetas de coleccion"
foreach ($collection in $collectionsByType[$Tipo]) {
    $collectionPath = Join-PathSafe -Base $columbusVersionPath -Child @($collection)
    New-Folder -Path $collectionPath
    Assert-FolderExists -Path $collectionPath
}

Write-Host "Step 04 - Copiando version a local"
New-Folder -Path $localApliclassPath
Copy-FolderContents -Source $columbusApliclassPath -Destination $localApliclassPath
Assert-FolderExists -Path $localApliclassPath

Write-Host "Step 05 - Eliminando instalador SQL"
$sqlInstallerPath = Join-PathSafe -Base $localApliclassPath -Child @('Requirements', 'SQLEXPR_x86_ESN.exe')
Remove-FileIfExists -Path $sqlInstallerPath
if (Test-Path -LiteralPath $sqlInstallerPath -PathType Leaf) {
    throw "No se ha podido eliminar: $sqlInstallerPath"
}

Write-Host "Step 06 - Guardando datos de version"
$previousVersionPath = Get-PreviousVersionPath -ColumbusYearPath $columbusYearPath -CurrentVersion $Version
$versionDataPath = Join-PathSafe -Base $smeosLocalPath -Child @('SmeosVersionData.properties')
Write-VersionData -OutputPath $versionDataPath -CurrentPath $publicVersionPath -PreviousPath $previousVersionPath

Write-Host "Step 07 - Generando ZIPs de instalacion"
foreach ($rule in $zipRules) {
    $collection = $rule.Collection
    $collectionPath = Join-PathSafe -Base $smeosLocalPath -Child @($collection)
    New-CleanFolder -Path $collectionPath
    Copy-FolderContents -Source $localApliclassPath -Destination $collectionPath

    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @('Instalar.cfg'))
    Assert-FileExists -Path (Join-PathSafe -Base $collectionPath -Child @($rule.FileCloned))
    Copy-Item -LiteralPath (Join-PathSafe -Base $collectionPath -Child @($rule.FileCloned)) -Destination (Join-PathSafe -Base $collectionPath -Child @('Instalar.cfg')) -Force

    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @('InstalarDespachos.cfg'))
    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @('InstalarDespachosFLc50.cfg'))
    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @($rule.FileDeleted))
    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @('InstalarNPEA.cfg'))
    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @('InstalarClass.cfg'))
    Remove-FileIfExists -Path (Join-PathSafe -Base $collectionPath -Child @($rule.FileCloned))

    $zipName = "$ApliclassVersion`_$collection.zip"
    $zipLocalPath = Join-PathSafe -Base $smeosLocalPath -Child @($zipName)
    Write-Host "Comprimiendo carpeta APLICLASS preparada para $collection"
    Compress-PreparedApliclassFolder -PreparedApliclassPath $collectionPath -ZipPath $zipLocalPath
    Assert-FileExists -Path $zipLocalPath

    $zipDestinationFolder = Join-PathSafe -Base $columbusVersionPath -Child @($collection)
    New-Folder -Path $zipDestinationFolder
    Copy-Item -LiteralPath $zipLocalPath -Destination $zipDestinationFolder -Force
}

Write-Host "Step 08 - Copiando PowerShellUpdate_SubsUnits.ps1 desde version anterior"
$previousPowerShellUpdate = Join-PathSafe -Base $previousVersionPath -Child @('PowerShellUpdate_SubsUnits.ps1')
Assert-FileExists -Path $previousPowerShellUpdate
Copy-Item -LiteralPath $previousPowerShellUpdate -Destination $smeosLocalPath -Force
Copy-Item -LiteralPath (Join-PathSafe -Base $smeosLocalPath -Child @('PowerShellUpdate_SubsUnits.ps1')) -Destination $columbusVersionPath -Force
Assert-FileExists -Path (Join-PathSafe -Base $columbusVersionPath -Child @('PowerShellUpdate_SubsUnits.ps1'))

if ($Tipo -eq 'Patch') {
    Write-Host "GenericUpdate omitido: la version actual es Patch."
}
else {
    Write-Host "Step 09 - Preparando GenericUpdate para Release"
    $previousReleaseVersionPath = Get-PreviousReleaseVersionPath -ColumbusYearPath $columbusYearPath -CurrentVersion $Version
    Write-Host "Version release anterior para GenericUpdate: $previousReleaseVersionPath"

    New-CleanFolder -Path $smeosLocalPath
    Assert-FolderExists -Path $smeosLocalPath

    foreach ($rule in $genericUpdateRules) {
        $collection = $rule.Collection
        $collectionLocalPath = Join-PathSafe -Base $smeosLocalPath -Child @($collection)
        $previousCollectionPath = Join-PathSafe -Base $previousReleaseVersionPath -Child @($collection)

        Write-Host "Preparando GenericUpdate para $collection"
        Assert-FolderExists -Path $previousCollectionPath
        $genericUpdatePackage = Get-GenericUpdatePackageInfo -PreviousCollectionPath $previousCollectionPath -CurrentVersion $Version
        $genericUpdateLocalPath = Join-PathSafe -Base $collectionLocalPath -Child @($genericUpdatePackage.OutputFolderName)
        New-Folder -Path $collectionLocalPath
        Copy-GenericUpdateFromZip -SourceZipPath $genericUpdatePackage.SourceZipPath -DestinationGenericUpdatePath $genericUpdateLocalPath

        $genericUpdateBatPath = Join-PathSafe -Base $genericUpdateLocalPath -Child @('GenericUpdate.bat')
        Update-GenericUpdateBat `
            -Path $genericUpdateBatPath `
            -CollectionText $rule.BatText `
            -PreviousVersion (Split-Path -Leaf $previousReleaseVersionPath) `
            -CurrentVersion $Version

        Remove-FileIfExists -Path (Join-PathSafe -Base $genericUpdateLocalPath -Child @('Dll', 'scPlatformM.dll'))
        Remove-FileIfExists -Path (Join-PathSafe -Base $genericUpdateLocalPath -Child @('Dll', 'scTrayM.dll'))

        $collectionNameInfoPath = Join-PathSafe -Base $genericUpdateLocalPath -Child @('Files', 'CollectionName.info')
        Update-CollectionNameInfo -Path $collectionNameInfoPath -CollectionText $rule.InfoText

        $shortcutPath = Join-PathSafe -Base $genericUpdateLocalPath -Child @('Shortcut')
        Assert-FolderExists -Path $shortcutPath
        $shortcutLnkPath = Join-PathSafe -Base $shortcutPath -Child @('Sage Online Services.lnk')
        $shortcutInkPath = Join-PathSafe -Base $shortcutPath -Child @('Sage Online Services.ink')
        if (-not (Test-Path -LiteralPath $shortcutLnkPath -PathType Leaf) -and -not (Test-Path -LiteralPath $shortcutInkPath -PathType Leaf)) {
            throw "No existe el acceso directo Sage Online Services (.lnk o .ink) en: $shortcutPath"
        }

        $zipLocalPath = Join-PathSafe -Base $collectionLocalPath -Child @($genericUpdatePackage.OutputZipName)
        Compress-FolderContents -SourcePath $genericUpdateLocalPath -ZipPath $zipLocalPath
        Assert-FileExists -Path $zipLocalPath

        $zipDestinationFolder = Join-PathSafe -Base $columbusVersionPath -Child @($collection)
        New-Folder -Path $zipDestinationFolder
        Copy-Item -LiteralPath $zipLocalPath -Destination $zipDestinationFolder -Force

        if (Test-Path -LiteralPath $collectionLocalPath) {
            Remove-Item -LiteralPath $collectionLocalPath -Recurse -Force
        }
    }
}

Clear-SmeosLocalTemp

Write-Host "Preparacion SMEOS finalizada correctamente."
