param([string]$PreviewDirectory)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

function Assert-Smoke($condition, [string]$message) {
    if (-not $condition) { throw $message }
}

function Get-Field($window, [string]$name) {
    $value = $window.GetType().GetField($name, 'Instance,NonPublic').GetValue($window)
    return ,$value
}

function Click($button) {
    $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
}

function Settle($window) {
    $window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::ContextIdle)
    Start-Sleep -Milliseconds 270
    $window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::ContextIdle)
    $window.UpdateLayout()
}

function Save-Preview($window, [string]$name) {
    if (-not $PreviewDirectory) { return }
    $root = $window.Content
    $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new([int]$root.ActualWidth, [int]$root.ActualHeight, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($root)
    $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $out = [IO.File]::Create((Join-Path $PreviewDirectory $name))
    try { $encoder.Save($out) } finally { $out.Dispose() }
}

$exe = Join-Path $PSScriptRoot 'Code\ClipboardTool.exe'
$temp = Join-Path ([IO.Path]::GetTempPath()) ('ClipboardTool-smoke-' + [Guid]::NewGuid())
$data = Join-Path $temp 'ClipboardToolData'
$null = New-Item -ItemType Directory $data
$window = $null
$reopened = $null
$app = $null
try {
    if ($PreviewDirectory) { $null = New-Item -ItemType Directory -Force $PreviewDirectory }
    Copy-Item $exe $temp
    Copy-Item (Join-Path $PSScriptRoot 'Code\Tesseract.dll') $temp
    $settings = Join-Path $data 'ClipboardTool.settings'
    $legacyBlack = [string][char]0x9ED1
    [IO.File]::WriteAllLines($settings, @("bgColor=$legacyBlack", 'topmost=false', 'maxHistory=37'))
    $history = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Clipboard smoke sample'))
    [IO.File]::WriteAllText((Join-Path $data 'ClipboardTool.history'), $history)
    [IO.File]::WriteAllText((Join-Path $data 'ClipboardTool.common'), 'Common smoke sample')

    $assembly = [Reflection.Assembly]::LoadFrom((Join-Path $temp 'ClipboardTool.exe'))
    $app = $assembly.CreateInstance('ClipboardTool.App')
    $app.ShutdownMode = 'OnExplicitShutdown'
    $window = $assembly.CreateInstance('ClipboardTool.MainWindow')
    (Get-Field $window '_clipboardWatcher').Stop()
    Assert-Smoke (Get-Field $window '_darkTheme') 'Legacy dark background did not migrate.'
    Assert-Smoke (-not $window.Topmost) 'Existing topmost setting did not load.'
    $window.Show()
    Settle $window
    Assert-Smoke ($window.ActualHeight -ge 120 -and $window.ActualHeight -lt 160) 'Home is not compact.'
    Save-Preview $window 'ClipboardTool-dark.png'

    Click (Get-Field $window '_settingsButton')
    Settle $window
    Assert-Smoke ((Get-Field $window '_settingsPanel').ActualHeight -gt 100 -and $window.ActualHeight -gt 200) 'Settings did not expand.'
    $windowBrush = Get-Field $window '_windowBrush'
    $before = $windowBrush.Color
    Click (Get-Field $window '_lightThemeButton')
    Assert-Smoke ($windowBrush.Color -ne $before -and -not (Get-Field $window '_darkTheme')) 'Light palette did not update the live window.'
    $written = [IO.File]::ReadAllText($settings)
    Assert-Smoke ($written.Contains('theme=light') -and $written.Contains('maxHistory=37') -and -not $written.Contains('bgColor=')) 'Theme or existing settings were not saved correctly.'
    Settle $window
    Save-Preview $window 'ClipboardTool-light.png'

    [Console]::WriteLine('Theme migration and live toggle passed.')
    $tabs = Get-Field $window '_pageTabs'
    Click $tabs[1]
    Click $tabs[2]
    Click $tabs[3]
    Click $tabs[1]
    Settle $window
    Assert-Smoke ((Get-Field $window '_currentPage') -eq 1 -and (Get-Field $window '_page1').IsVisible) 'Rapid navigation missed the last page.'
    Assert-Smoke ($window.ActualHeight -ge 440) 'List height did not settle.'
    Assert-Smoke ((Get-Field $window '_clipListPanel').Children.Count -eq 1) 'Seeded history did not render.'
    $searchRow = Get-Field $window '_clipSearchRow'
    $searchButton = $searchRow.Parent.Children | Where-Object { $_ -is [System.Windows.Controls.Button] }
    Click $searchButton
    (Get-Field $window '_clipSearchInput').Text = 'no match'
    Assert-Smoke ((Get-Field $window '_filteredClipItems').Count -eq 0) 'History search did not filter.'
    [Console]::WriteLine('Rapid navigation and history search passed.')
    Click $tabs[2]
    Settle $window
    Assert-Smoke ((Get-Field $window '_commonListPanel').Children.Count -eq 1) 'Seeded common item did not render.'
    Click $tabs[3]
    Settle $window
    Assert-Smoke ((Get-Field $window '_toolboxListPanel').Children.Count -gt 0) 'Toolbox did not render.'
    [Console]::WriteLine('Common items and toolbox passed.')
    Click $tabs[0]
    Settle $window
    Assert-Smoke ($window.ActualHeight -lt 160) 'Returning home did not restore height.'
    [Console]::WriteLine('Home layout passed.')

    $reopened = $assembly.CreateInstance('ClipboardTool.MainWindow')
    (Get-Field $reopened '_clipboardWatcher').Stop()
    Assert-Smoke (-not (Get-Field $reopened '_darkTheme')) 'Saved light theme did not reload.'
    Write-Output 'PASS: WPF startup, theme migration/toggle/reload, rapid navigation, layout, history/search, common items, toolbox.'
} catch {
    [Console]::Error.WriteLine($_.ToString() + "`n" + $_.ScriptStackTrace)
    throw
} finally {
    if ($reopened) { $reopened.Close() }
    if ($window) { $window.Close() }
    if ($app) { $app.Shutdown() }
    # The temporary assemblies remain locked until this PowerShell process exits.
    $cleanup = "Start-Sleep -Seconds 2; Remove-Item -LiteralPath '$($temp.Replace("'", "''"))' -Recurse -Force"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cleanup))
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -WindowStyle Hidden -ArgumentList '-NoProfile', '-EncodedCommand', $encoded
}
