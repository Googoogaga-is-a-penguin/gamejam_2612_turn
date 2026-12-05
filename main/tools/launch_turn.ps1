$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework

$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$xaml = Join-Path $root 'main\ui\loading\startup_window.xaml'
$window = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText($xaml))
$status = $window.FindName('StatusText')
$detail = $window.FindName('ErrorDetail')
$track = $window.FindName('LoadingTrack')
$window.FindName('CloseButton').Add_Click({ $window.Close() })

$settings = Join-Path $env:APPDATA 'Godot\app_userdata\TURN\turn_options.cfg'
$windowed = (Test-Path -LiteralPath $settings) -and ($null -ne (Select-String -LiteralPath $settings -Pattern '^display\.fullscreen\s*=\s*false$'))
if (-not $windowed -and '--windowed' -notin $args) {
    $window.WindowState = [Windows.WindowState]::Maximized
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('TURN-startup-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$ready = Join-Path $work 'ready'
$gameLog = Join-Path $work 'game.log'
$quotedGameLog = '"' + $gameLog + '"'
$gameArgs = @('--path', 'main', '--log-file', $quotedGameLog) + $args
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(80)
$script:child = $null
$script:stage = 'prepare'
$script:failed = $false
$script:handedOff = $false
$script:gameEngine = $null
$script:importEngine = $null

function Start-LoadingStep([string]$file, [string]$arguments) {
    $processOptions = @{
        FilePath = $file
        ArgumentList = $arguments
        WorkingDirectory = $root
        WindowStyle = 'Hidden'
        RedirectStandardOutput = Join-Path $work ($script:stage + '.log')
        RedirectStandardError = Join-Path $work ($script:stage + '.err')
        PassThru = $true
    }
    $script:child = Start-Process @processOptions
    # Keep the process handle so Windows PowerShell can read the exit code after it exits.
    $null = $script:child.Handle
}

function Show-StartupError([string]$message) {
    $timer.Stop()
    $script:failed = $true
    $errorLog = Join-Path $work 'startup.err'
    if (-not (Test-Path -LiteralPath $errorLog)) {
        Set-Content -LiteralPath $errorLog -Value $message -Encoding UTF8
    }
    $track.Visibility = [Windows.Visibility]::Hidden
    $status.Text = $message
    $detail.Text = '启动日志位于 ' + $work
    $detail.Visibility = [Windows.Visibility]::Visible
}

$window.Add_ContentRendered({
    try {
        $python = Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $prefix = @('-3', '-X', 'utf8')
        if ($null -eq $python) {
            $python = Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue |
                Where-Object Source -NotMatch '\\Microsoft\\WindowsApps\\' | Select-Object -First 1
            $prefix = @('-X', 'utf8')
        }
        if ($null -eq $python) {
            Show-StartupError '找不到 Python 3'
            return
        }
        $finder = Join-Path $root 'main\tools\run_turn.py'
        $selection = & $python.Source @prefix $finder '--find-godot'
        if ($LASTEXITCODE -ne 0) { throw ("Python could not launch " + $window.Title + ".") }
        $engine = if ($selection) { ($selection | ConvertFrom-Json).path } else { $null }
        if (-not $engine) {
            $dialog = New-Object Microsoft.Win32.OpenFileDialog
            $dialog.Title = '请选择已安装的 Godot 4.7.2 可执行文件'
            $dialog.Filter = 'Godot 可执行文件 (*.exe)|*.exe'
            if (-not $dialog.ShowDialog($window)) {
                Show-StartupError '请安装 Godot 4.7.2，然后重新启动并选择 Godot'
                return
            }
            $engine = $dialog.FileName
            $preferences = Join-Path $env:LOCALAPPDATA 'TurnGameJam'
            [void][IO.Directory]::CreateDirectory($preferences)
            Set-Content -LiteralPath (Join-Path $preferences 'godot-path.txt') -Value $engine -Encoding UTF8
        }
        $script:gameEngine = $engine
        $script:importEngine = $engine
        if ($engine -match '_console\.exe$') {
            $gui = $engine -replace '_console\.exe$', '.exe'
            if (Test-Path -LiteralPath $gui -PathType Leaf) { $script:gameEngine = $gui }
        } else {
            $console = $engine -replace '\.exe$', '_console.exe'
            if (Test-Path -LiteralPath $console -PathType Leaf) { $script:importEngine = $console }
        }
        Start-LoadingStep $python.Source (($prefix -join ' ') + ' main\tools\prepare_game.py')
        $timer.Start()
    } catch {
        Set-Content -LiteralPath (Join-Path $work 'startup.err') -Value $_.ToString() -Encoding UTF8
        Show-StartupError '无法准备游戏资源'
    }
})

$timer.Add_Tick({
    try {
        if ($script:stage -eq 'game') {
            if (Test-Path -LiteralPath $ready) {
                $script:handedOff = $true
                $window.Close()
            } elseif ($script:game.HasExited -or [DateTime]::UtcNow -ge $script:gameDeadline) {
                Show-StartupError '未能进入游戏主菜单'
            }
            return
        }

        if (-not $script:child.HasExited) { return }
        if ($script:child.ExitCode -ne 0) {
            $action = switch ($script:stage) {
                'prepare' { '准备' }
                'import' { '导入' }
                'cook' { '烘焙' }
            }
            Show-StartupError ('游戏资源' + $action + '失败')
            return
        }
        if ($script:stage -eq 'prepare') {
            $script:stage = 'import'
            $status.Text = '正在导入游戏资源'
            Start-LoadingStep $script:importEngine '--headless --path main --editor --import'
            return
        }

        if ($script:stage -eq 'import') {
            $importLogs = @((Join-Path $work 'import.log'), (Join-Path $work 'import.err'))
            if (Select-String -LiteralPath $importLogs -Pattern '^(SCRIPT ERROR:|ERROR: Failed to load)' -Quiet) {
                Show-StartupError '游戏脚本导入失败'
                return
            }
            $script:stage = 'cook'
            $status.Text = '正在检查楼顶场景'
            Start-LoadingStep $script:importEngine '--headless --path main --script res://tools/cook_assets.gd -- --no-cooked --refresh-rooftop'
            return
        }

        $script:stage = 'game'
        $status.Text = '正在进入主菜单'
        $env:TURN_STARTUP_READY_FILE = $ready
        try {
            $script:game = Start-Process -FilePath $script:gameEngine -ArgumentList $gameArgs -WorkingDirectory $root -PassThru
        } finally {
            Remove-Item Env:TURN_STARTUP_READY_FILE -ErrorAction SilentlyContinue
        }
        $script:gameDeadline = [DateTime]::UtcNow.AddSeconds(45)
    } catch {
        Set-Content -LiteralPath (Join-Path $work 'startup.err') -Value $_.ToString() -Encoding UTF8
        Show-StartupError ($window.Title + " 启动失败")
    }
})

try {
    [void]$window.ShowDialog()
} finally {
    $timer.Stop()
}
if ($script:failed) { exit 1 }
if ($script:handedOff) {
    foreach ($name in @('prepare.log', 'prepare.err', 'import.log', 'import.err', 'cook.log', 'cook.err', 'ready', 'game.log')) {
        Remove-Item -LiteralPath (Join-Path $work $name) -ErrorAction SilentlyContinue
    }
    # The game may retain the log while it is running.
    try { [IO.Directory]::Delete($work) } catch [IO.IOException] {}
}
