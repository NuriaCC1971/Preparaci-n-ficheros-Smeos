Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$scriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'SmeosPreparation.ps1'

function New-Label {
    param(
        [string]$Text,
        [int]$X,
        [int]$Y,
        [int]$Width = 120
    )

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Text
    $label.Location = New-Object System.Drawing.Point($X, $Y)
    $label.Size = New-Object System.Drawing.Size($Width, 22)
    return $label
}

function New-TextBox {
    param(
        [int]$X,
        [int]$Y,
        [int]$Width = 220,
        [string]$Text = ''
    )

    $textBox = New-Object System.Windows.Forms.TextBox
    $textBox.Location = New-Object System.Drawing.Point($X, $Y)
    $textBox.Size = New-Object System.Drawing.Size($Width, 24)
    $textBox.Text = $Text
    return $textBox
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Preparacion SMEOS'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object System.Drawing.Size(720, 430)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false

$versionLabel = New-Label -Text 'Version:' -X 20 -Y 24
$versionTextBox = New-TextBox -X 150 -Y 20 -Width 160

$runButton = New-Object System.Windows.Forms.Button
$runButton.Text = 'Ejecutar'
$runButton.Location = New-Object System.Drawing.Point(150, 62)
$runButton.Size = New-Object System.Drawing.Size(110, 32)

$closeButton = New-Object System.Windows.Forms.Button
$closeButton.Text = 'Cerrar'
$closeButton.Location = New-Object System.Drawing.Point(275, 62)
$closeButton.Size = New-Object System.Drawing.Size(110, 32)
$closeButton.Add_Click({ $form.Close() })

$outputBox = New-Object System.Windows.Forms.TextBox
$outputBox.Location = New-Object System.Drawing.Point(20, 115)
$outputBox.Size = New-Object System.Drawing.Size(650, 240)
$outputBox.Multiline = $true
$outputBox.ScrollBars = 'Vertical'
$outputBox.ReadOnly = $true
$outputBox.Font = New-Object System.Drawing.Font('Consolas', 9)

$runButton.Add_Click({
    $version = $versionTextBox.Text.Trim()

    if ($version -notmatch '^\d{2}\.\d{2}\.\d{3}$') {
        [System.Windows.Forms.MessageBox]::Show('La version debe tener el formato 21.85.000', 'Version no valida', 'OK', 'Warning') | Out-Null
        return
    }

    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
        [System.Windows.Forms.MessageBox]::Show("No se encuentra el script: $scriptPath", 'Error', 'OK', 'Error') | Out-Null
        return
    }

    $outputBox.Clear()
    $outputBox.AppendText("Ejecutando preparacion SMEOS para version $version...`r`n`r`n")
    $runButton.Enabled = $false
    $form.Refresh()

    $arguments = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', $scriptPath,
        '-ApliclassNumber', $version
    )

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo.FileName = 'powershell.exe'
    $process.StartInfo.Arguments = (($arguments | ForEach-Object {
        if ($_ -match '\s|\\') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }) -join ' ')
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    $process.StartInfo.CreateNoWindow = $true

    try {
        [void]$process.Start()
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $process.WaitForExit()

        if (-not [string]::IsNullOrWhiteSpace($stdout)) {
            $outputBox.AppendText($stdout.Replace("`n", "`r`n"))
        }

        if (-not [string]::IsNullOrWhiteSpace($stderr)) {
            $outputBox.AppendText("`r`nERRORES:`r`n")
            $outputBox.AppendText($stderr.Replace("`n", "`r`n"))
        }

        if ($process.ExitCode -eq 0) {
            $outputBox.AppendText("`r`nProceso finalizado correctamente.`r`n")
            [System.Windows.Forms.MessageBox]::Show('Proceso finalizado correctamente.', 'SMEOS', 'OK', 'Information') | Out-Null
        }
        else {
            $outputBox.AppendText("`r`nEl proceso ha finalizado con errores. Codigo: $($process.ExitCode)`r`n")
            [System.Windows.Forms.MessageBox]::Show('El proceso ha finalizado con errores. Revisa la salida en pantalla.', 'SMEOS', 'OK', 'Error') | Out-Null
        }
    }
    catch {
        $outputBox.AppendText("Error al ejecutar: $($_.Exception.Message)`r`n")
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Error', 'OK', 'Error') | Out-Null
    }
    finally {
        $runButton.Enabled = $true
    }
})

$form.Controls.AddRange(@(
    $versionLabel,
    $versionTextBox,
    $runButton,
    $closeButton,
    $outputBox
))

[void]$form.ShowDialog()
