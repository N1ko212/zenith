<#
  ZENITH - Windows Optimization Suite
  Uruchomienie lokalne:  powershell -ExecutionPolicy Bypass -File .\ZENITH.ps1
  Uruchomienie z sieci:  irm https://raw.githubusercontent.com/TWOJ_LOGIN/TWOJE_REPO/main/ZENITH.ps1 | iex
  (ustaw $ScriptUrl poniżej na swój adres, żeby auto-podniesienie uprawnień działało przy iex)
#>

$ScriptUrl = 'https://raw.githubusercontent.com/N1ko212/zenith/main/ZENITH.ps1'

# ───────────────────────── Uprawnienia administratora ─────────────────────────
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($PSCommandPath) { $arg = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" }
    else { $arg = "-NoProfile -ExecutionPolicy Bypass -Command `"irm '$ScriptUrl' | iex`"" }
    Start-Process powershell -Verb RunAs -WindowStyle Hidden -ArgumentList $arg
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# ───────────────────────── Helpery ─────────────────────────
function Brush($hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }
function Pump { [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background) }
function Wait-Ui($ms) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { Pump; Start-Sleep -Milliseconds 12 } }
function New-Anim($from, $to, $sec) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    $a.From = $from; $a.To = $to
    $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromSeconds($sec))
    $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
    return $a
}
function Set-Reg($Path, $Name, $Value, $Type = 'DWord') {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}
function Remove-Reg($Path, $Name) { Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue }
function Set-Svc($Name, $Mode) {
    $s = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $s) { return }
    if ($Mode -eq 'Disabled') { Stop-Service $Name -Force -ErrorAction SilentlyContinue }
    Set-Service -Name $Name -StartupType $Mode -ErrorAction SilentlyContinue
    if ($Mode -ne 'Disabled') { Start-Service $Name -ErrorAction SilentlyContinue }
}
function Start-Console($cmd) { Start-Process powershell -ArgumentList '-NoProfile', '-NoExit', '-Command', $cmd }

# ───────────────────────── Wykrywanie sprzętu ─────────────────────────
$Hw = [ordered]@{ Cpu = '?'; Gpu = '?'; Ram = 0; Ssd = $true; Hdd = $false; Laptop = $false; Os = '?'; Win11 = $false }
function Invoke-Background([scriptblock]$Script) {
    $ps = [powershell]::Create()
    $null = $ps.AddScript($Script)
    $h = $ps.BeginInvoke()
    while (-not $h.IsCompleted) { Pump; Start-Sleep -Milliseconds 15 }
    try { $out = $ps.EndInvoke($h) } catch { $out = $null }
    $ps.Dispose()
    return $out
}
$HwDetect = {
    $r = @{ Cpu = '?'; Gpu = '?'; Ram = 0; Ssd = $true; Hdd = $false; Laptop = $false; Os = '?'; Win11 = $false }
    try { $r.Cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim() } catch {}
    try { $r.Gpu = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Remote|Virtual' } | Select-Object -ExpandProperty Name) -join ', ' } catch {}
    try { $r.Ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch {}
    try { $r.Laptop = $null -ne (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) } catch {}
    try { $os = Get-CimInstance Win32_OperatingSystem; $r.Os = $os.Caption; $r.Win11 = ([int]$os.BuildNumber -ge 22000) } catch {}
    try {
        $disk = Get-Partition -DriveLetter C | Get-Disk
        $pd = Get-PhysicalDisk | Where-Object { "$($_.DeviceId)" -eq "$($disk.Number)" }
        if ($pd.MediaType -eq 'HDD') { $r.Hdd = $true; $r.Ssd = $false }
    } catch {}
    [pscustomobject]$r
}
$AdaptersData = @()

# ───────────────────────── Animacja startowa ─────────────────────────
$splashXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="600" Height="370" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterScreen" Topmost="True" ShowInTaskbar="False" Opacity="0">
  <Grid Margin="20">
    <Border CornerRadius="20" BorderThickness="1" BorderBrush="#2A3A5E">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
          <GradientStop Color="#0B0F1A" Offset="0"/><GradientStop Color="#16203A" Offset="1"/>
        </LinearGradientBrush>
      </Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="35" ShadowDepth="0" Color="#00D4FF" Opacity="0.4"/></Border.Effect>
      <Grid>
        <Grid HorizontalAlignment="Center" VerticalAlignment="Top" Margin="0,38,0,0" Width="112" Height="112">
          <Ellipse Stroke="#1D2744" StrokeThickness="4"/>
          <Ellipse x:Name="Arc1" Stroke="#00D4FF" StrokeThickness="4" StrokeDashArray="5 12" RenderTransformOrigin="0.5,0.5">
            <Ellipse.RenderTransform><RotateTransform Angle="0"/></Ellipse.RenderTransform>
          </Ellipse>
          <Ellipse x:Name="Arc2" Margin="16" Stroke="#8B5CFF" StrokeThickness="3" StrokeDashArray="3 8" RenderTransformOrigin="0.5,0.5">
            <Ellipse.RenderTransform><RotateTransform Angle="0"/></Ellipse.RenderTransform>
          </Ellipse>
          <TextBlock Text="Z" FontSize="40" FontWeight="Black" Foreground="#E6F9FF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Grid>
        <StackPanel VerticalAlignment="Top" Margin="0,170,0,0" HorizontalAlignment="Center">
          <TextBlock x:Name="Title" Text="Z E N I T H" FontSize="30" FontWeight="Bold" Foreground="#FFFFFF" HorizontalAlignment="Center"
                     RenderTransformOrigin="0.5,0.5" Opacity="0">
            <TextBlock.RenderTransform><ScaleTransform ScaleX="0.7" ScaleY="0.7"/></TextBlock.RenderTransform>
          </TextBlock>
          <TextBlock x:Name="Sub" Text="Windows Optimization Suite" FontSize="13" Foreground="#7F8CA8" HorizontalAlignment="Center" Margin="0,4,0,0" Opacity="0"/>
        </StackPanel>
        <TextBlock x:Name="Status" Text="Start..." FontSize="12" Foreground="#00D4FF" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,48"/>
        <Border Width="440" Height="6" CornerRadius="3" Background="#1D2744" VerticalAlignment="Bottom" Margin="0,0,0,30">
          <Border x:Name="Bar" Width="0" HorizontalAlignment="Left" CornerRadius="3">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#00D4FF" Offset="0"/><GradientStop Color="#8B5CFF" Offset="1"/></LinearGradientBrush>
            </Border.Background>
          </Border>
        </Border>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$sync = [hashtable]::Synchronized(@{ Status = 'Start...'; Progress = 0.0; Done = $false; Closed = $false; Ready = $false; Xaml = $splashXaml })

function Start-Splash {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync', $sync)
    $script:SplashPs = [powershell]::Create()
    $script:SplashPs.Runspace = $rs
    $null = $script:SplashPs.AddScript({
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        function New-Anim($from, $to, $sec, $delay = 0) {
            $a = New-Object Windows.Media.Animation.DoubleAnimation
            $a.From = $from; $a.To = $to
            $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromSeconds($sec))
            $a.BeginTime = [TimeSpan]::FromMilliseconds($delay)
            $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
            return $a
        }
        $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$sync.Xaml)))
        $arc1 = $w.FindName('Arc1'); $arc2 = $w.FindName('Arc2'); $title = $w.FindName('Title')
        $sub = $w.FindName('Sub'); $status = $w.FindName('Status'); $bar = $w.FindName('Bar')

        $r1 = New-Anim 0 360 1.4; $r1.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever; $r1.EasingFunction = $null
        $r2 = New-Anim 360 0 2.2; $r2.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever; $r2.EasingFunction = $null
        $arc1.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $r1)
        $arc2.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $r2)
        $w.BeginAnimation([Windows.Window]::OpacityProperty, (New-Anim 0 1 0.5))
        $title.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 1 0.7 250))
        $title.RenderTransform.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, (New-Anim 0.7 1 0.8 250))
        $title.RenderTransform.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, (New-Anim 0.7 1 0.8 250))
        $sub.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 1 0.6 600))

        $state = @{ Fading = $false; LastProg = -1.0 }
        $timer = New-Object Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(40)
        $timer.Add_Tick({
            $status.Text = $sync.Status
            if ($sync.Progress -ne $state.LastProg) {
                $state.LastProg = $sync.Progress
                $bar.BeginAnimation([Windows.FrameworkElement]::WidthProperty, (New-Anim $bar.ActualWidth (440 * $sync.Progress) 0.4))
            }
            if ($sync.Done -and -not $state.Fading) {
                $state.Fading = $true
                $f = New-Anim 1 0 0.45
                $f.Add_Completed({ $sync.Closed = $true; $w.Close(); [Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() })
                $w.BeginAnimation([Windows.Window]::OpacityProperty, $f)
            }
        })
        $timer.Start()
        $w.Show()
        $sync.Ready = $true
        [Windows.Threading.Dispatcher]::Run()
    })
    $script:SplashHandle = $script:SplashPs.BeginInvoke()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $sync.Ready -and $sw.ElapsedMilliseconds -lt 5000) { Start-Sleep -Milliseconds 20 }
}
function Set-Splash($text, $progress) { $sync.Status = $text; $sync.Progress = [double]$progress }
function Stop-Splash {
    Set-Splash 'Gotowe.' 1.0
    Start-Sleep -Milliseconds 450
    $sync.Done = $true
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $sync.Closed -and $sw.ElapsedMilliseconds -lt 3000) { Start-Sleep -Milliseconds 20 }
    try { $script:SplashPs.Stop() } catch {}
    try { $script:SplashPs.Dispose() } catch {}
}

Start-Splash
Set-Splash 'Sprawdzanie uprawnień administratora...' 0.10; Start-Sleep -Milliseconds 450
Set-Splash 'Skanowanie procesora i pamięci RAM...' 0.30
$x = @(& $HwDetect)[0]
if ($x) { foreach ($k in @($Hw.Keys)) { $Hw[$k] = $x.$k } }
Start-Sleep -Milliseconds 300
Set-Splash 'Wykrywanie karty graficznej i dysków...' 0.50; Start-Sleep -Milliseconds 450
Set-Splash 'Analiza kart sieciowych...' 0.65
$AdaptersData = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Select-Object Name, Status, InterfaceDescription, LinkSpeed, FullDuplex, InterfaceGuid)
Start-Sleep -Milliseconds 350

# ───────────────────────── Baza tweaków ─────────────────────────
# Rec: 1 = zawsze polecany, 0 = nie, 'ssd','hdd','desktop','laptop' = warunkowo
Set-Splash 'Ładowanie bazy tweaków...' 0.80
$Tweaks = @()
function Add-Tweak($Id, $Cat, $Name, $Desc, $Rec, [scriptblock]$Do, [scriptblock]$Undo) {
    $script:Tweaks += [pscustomobject]@{ Id = $Id; Cat = $Cat; Name = $Name; Desc = $Desc; Rec = "$Rec"; Do = $Do; Undo = $Undo }
}

$C1 = 'Wydajność i FPS'; $C2 = 'Sieć (system)'; $C3 = 'Prywatność'; $C4 = 'Interfejs i wygoda'

# --- Wydajność / FPS ---
Add-Tweak 'ultperf' $C1 'Plan zasilania: Ultimate Performance' 'Maksymalna wydajność CPU, brak oszczędzania. Na laptopie skraca baterię.' 'desktop' {
    $o = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1 | Out-String
    if ($o -match '([0-9a-fA-F\-]{36})') { powercfg -setactive $Matches[1] } else { powercfg -setactive e9a42b02-d5df-448d-aa00-03f14749eb61 }
} { powercfg -setactive 381b4222-f694-41f0-9685-ff5bb260df2e }

Add-Tweak 'gamemode' $C1 'Włącz Tryb gry (Game Mode)' 'Windows ogranicza zadania w tle podczas gry.' 1 {
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
} { Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 0 }

Add-Tweak 'gamedvr' $C1 'Wyłącz Game DVR / nagrywanie w tle' 'Wyłącza Xbox Game Bar DVR – mniej narzutu i mikroprzycięć.' 1 {
    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
} {
    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 1
    Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR'
}

Add-Tweak 'fso' $C1 'Wyłącz Fullscreen Optimizations (globalnie)' 'Część gier działa płynniej w "prawdziwym" fullscreenie. Efekt zależy od gry.' 0 {
    $p = 'HKCU:\System\GameConfigStore'
    Set-Reg $p 'GameDVR_FSEBehaviorMode' 2; Set-Reg $p 'GameDVR_HonorUserFSEBehaviorMode' 1
    Set-Reg $p 'GameDVR_FSEBehavior' 2; Set-Reg $p 'GameDVR_DXGIHonorFSEWindowsCompatible' 1
} {
    $p = 'HKCU:\System\GameConfigStore'
    'GameDVR_FSEBehaviorMode', 'GameDVR_HonorUserFSEBehaviorMode', 'GameDVR_FSEBehavior', 'GameDVR_DXGIHonorFSEWindowsCompatible' | ForEach-Object { Remove-Reg $p $_ }
}

Add-Tweak 'hags' $C1 'Hardware-Accelerated GPU Scheduling (HAGS)' 'Planowanie GPU sprzętowo. Wymaga nowszej karty i sterowników, restart. Czasem pomaga, czasem szkodzi.' 0 {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
} { Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 1 }

Add-Tweak 'mouseaccel' $C1 'Wyłącz przyspieszenie myszy (Enhance pointer precision)' 'Stała, przewidywalna czułość myszy – standard dla graczy FPS.' 1 {
    $p = 'HKCU:\Control Panel\Mouse'
    Set-Reg $p 'MouseSpeed' '0' 'String'; Set-Reg $p 'MouseThreshold1' '0' 'String'; Set-Reg $p 'MouseThreshold2' '0' 'String'
} {
    $p = 'HKCU:\Control Panel\Mouse'
    Set-Reg $p 'MouseSpeed' '1' 'String'; Set-Reg $p 'MouseThreshold1' '6' 'String'; Set-Reg $p 'MouseThreshold2' '10' 'String'
}

Add-Tweak 'gamestask' $C1 'Priorytet gier w harmonogramie (MMCSS)' 'Wyższy priorytet GPU/CPU dla gier, SystemResponsiveness = 0.' 1 {
    $p = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-Reg $p 'SystemResponsiveness' 0
    $g = "$p\Tasks\Games"
    Set-Reg $g 'GPU Priority' 8; Set-Reg $g 'Priority' 6
    Set-Reg $g 'Scheduling Category' 'High' 'String'; Set-Reg $g 'SFIO Priority' 'High' 'String'
} {
    $p = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-Reg $p 'SystemResponsiveness' 20
    $g = "$p\Tasks\Games"
    Set-Reg $g 'GPU Priority' 8; Set-Reg $g 'Priority' 2
    Set-Reg $g 'Scheduling Category' 'Medium' 'String'; Set-Reg $g 'SFIO Priority' 'Normal' 'String'
}

Add-Tweak 'prisep' $C1 'Win32PrioritySeparation = 38 (priorytet programu na pierwszym planie)' 'Aktywna aplikacja/gra dostaje więcej czasu CPU.' 1 {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
} { Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 2 }

Add-Tweak 'powerthrottle' $C1 'Wyłącz Power Throttling' 'Windows nie dławi procesów w tle (więcej zużycia prądu na laptopie).' 'desktop' {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1
} { Remove-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' }

Add-Tweak 'visualfx' $C1 'Efekty wizualne: najlepsza wydajność' 'Wyłącza animacje i cienie, menu bez opóźnienia. Wygląd mniej "miękki".' 0 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
} {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '400' 'String'
}

Add-Tweak 'transp' $C1 'Wyłącz przezroczystość Windows' 'Mniej obciążenia GPU w interfejsie.' 0 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
} { Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1 }

Add-Tweak 'startdelay' $C1 'Usuń opóźnienie uruchamiania programów startowych' 'Aplikacje autostartu ładują się od razu po zalogowaniu.' 1 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0
} { Remove-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' }

Add-Tweak 'sysmain' $C1 'Wyłącz SysMain (Superfetch)' 'Na SSD niepotrzebny. Na HDD zostaw włączony.' 'ssd' {
    Set-Svc 'SysMain' 'Disabled'
} { Set-Svc 'SysMain' 'Automatic' }

Add-Tweak 'wsearch' $C1 'Wyłącz indeksowanie (Windows Search)' 'Dla HDD – mniej obciążenia dysku. Wyszukiwanie plików będzie wolniejsze.' 'hdd' {
    Set-Svc 'WSearch' 'Disabled'
} { Set-Svc 'WSearch' 'Automatic' }

Add-Tweak 'hibernate' $C1 'Wyłącz hibernację (zwalnia kilka GB)' 'Usuwa hiberfil.sys. Traci się hibernację i Fast Startup.' 'desktop' {
    powercfg -h off
} { powercfg -h on }

Add-Tweak 'faststart' $C1 'Wyłącz Fast Startup' 'Pełne wyłączanie systemu – mniej dziwnych błędów po restarcie/wyłączeniu.' 0 {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0
} { Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 1 }

# --- Sieć (systemowa) ---
Add-Tweak 'nothrottle' $C2 'Wyłącz Network Throttling Index' 'Zdejmuje limit pakietów multimedialnych – niższy ping w grach.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' 0xFFFFFFFF
} { Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' 10 }

Add-Tweak 'tcpopt' $C2 'Optymalizacja TCP (autotuning, RSS, ECN off, timestamps off)' 'Stabilne ustawienia stosu TCP pod gry i streaming.' 1 {
    netsh int tcp set global autotuninglevel=normal | Out-Null
    netsh int tcp set global rss=enabled | Out-Null
    netsh int tcp set global ecncapability=disabled | Out-Null
    netsh int tcp set global timestamps=disabled | Out-Null
} { netsh int tcp reset | Out-Null }

Add-Tweak 'nagle' $C2 'Wyłącz algorytm Nagle (wszystkie aktywne karty)' 'TcpAckFrequency=1, TCPNoDelay=1 – mniejsze opóźnienie w grach online. Korzyść bywa niewielka.' 1 {
    foreach ($a in (Get-NetAdapter -Physical | Where-Object Status -eq 'Up')) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        Set-Reg $p 'TcpAckFrequency' 1; Set-Reg $p 'TCPNoDelay' 1; Set-Reg $p 'TcpDelAckTicks' 0
    }
} {
    foreach ($a in (Get-NetAdapter -Physical)) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        'TcpAckFrequency', 'TCPNoDelay', 'TcpDelAckTicks' | ForEach-Object { Remove-Reg $p $_ }
    }
}

Add-Tweak 'qos' $C2 'Wyłącz rezerwację pasma QoS (20%)' 'Windows nie rezerwuje pasma dla własnych usług.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched' 'NonBestEffortLimit' 0
} { Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched' 'NonBestEffortLimit' }

Add-Tweak 'delivopt' $C2 'Wyłącz Delivery Optimization (P2P aktualizacji)' 'Komputer nie wysyła aktualizacji innym przez Twoje łącze.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode' 0
} { Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode' 1 }

# --- Prywatność ---
Add-Tweak 'telemetry' $C3 'Wyłącz telemetrię (DiagTrack)' 'Ogranicza zbieranie danych diagnostycznych.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Set-Svc 'DiagTrack' 'Disabled'; Set-Svc 'dmwappushservice' 'Disabled'
} {
    Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry'
    Set-Svc 'DiagTrack' 'Automatic'; Set-Svc 'dmwappushservice' 'Manual'
}

Add-Tweak 'adid' $C3 'Wyłącz identyfikator reklamowy' 'Aplikacje nie śledzą Cię reklamowo.' 1 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
} { Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 1 }

Add-Tweak 'bing' $C3 'Wyłącz wyszukiwanie Bing w menu Start' 'Start przeszukuje tylko komputer.' 1 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
} {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 1
    Remove-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions'
}

Add-Tweak 'activity' $C3 'Wyłącz historię aktywności' 'Brak wysyłania historii działań do Microsoft.' 1 {
    $p = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
    Set-Reg $p 'EnableActivityFeed' 0; Set-Reg $p 'PublishUserActivities' 0; Set-Reg $p 'UploadUserActivities' 0
} {
    $p = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
    'EnableActivityFeed', 'PublishUserActivities', 'UploadUserActivities' | ForEach-Object { Remove-Reg $p $_ }
}

Add-Tweak 'consumer' $C3 'Wyłącz sugerowane aplikacje i reklamy w Start' 'Koniec z automatycznie instalowanymi "polecanymi" aplikacjami.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    'SystemPaneSuggestionsEnabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353698Enabled', 'SilentInstalledAppsEnabled' | ForEach-Object { Set-Reg $p $_ 0 }
} {
    Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures'
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    'SystemPaneSuggestionsEnabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353698Enabled', 'SilentInstalledAppsEnabled' | ForEach-Object { Set-Reg $p $_ 1 }
}

Add-Tweak 'copilot' $C3 'Wyłącz Windows Copilot' 'Ukrywa i wyłącza Copilota.' 0 {
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
} { Remove-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' }

Add-Tweak 'widgets' $C3 'Wyłącz Widżety / Wiadomości na pasku' 'Mniej procesów w tle i mniej treści sponsorowanych.' 1 {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
} { Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' }

# --- Interfejs ---
Add-Tweak 'ext' $C4 'Pokaż rozszerzenia plików i ukryte pliki' 'Widzisz prawdziwe nazwy plików (bezpieczniej).' 1 {
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Reg $p 'HideFileExt' 0; Set-Reg $p 'Hidden' 1
} {
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Reg $p 'HideFileExt' 1; Set-Reg $p 'Hidden' 2
}

Add-Tweak 'classicmenu' $C4 'Klasyczne menu prawego przycisku (Windows 11)' 'Pełne menu bez klikania "Pokaż więcej opcji".' 'win11' {
    $k = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    New-Item -Path $k -Force | Out-Null
    New-ItemProperty -Path $k -Name '(default)' -Value '' -Force | Out-Null
} { Remove-Item 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}' -Recurse -Force -ErrorAction SilentlyContinue }

Add-Tweak 'taskbar' $C4 'Pasek zadań wyrównany do lewej (Windows 11)' 'Ikony od lewej, jak w Windows 10.' 0 {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAl' 0
} { Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAl' 1 }

Add-Tweak 'dark' $C4 'Tryb ciemny' 'Ciemny motyw systemu i aplikacji.' 0 {
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    Set-Reg $p 'AppsUseLightTheme' 0; Set-Reg $p 'SystemUsesLightTheme' 0
} {
    $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    Set-Reg $p 'AppsUseLightTheme' 1; Set-Reg $p 'SystemUsesLightTheme' 1
}

Add-Tweak 'sticky' $C4 'Wyłącz okienko Sticky Keys (5x Shift)' 'Koniec z irytującym oknem w trakcie gry.' 1 {
    Set-Reg 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '506' 'String'
} { Set-Reg 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '510' 'String' }

$ExplorerTweaks = @('ext', 'classicmenu', 'taskbar', 'dark', 'transp', 'visualfx')

function Test-Rec($t) {
    switch ($t.Rec) {
        '1' { return $true } '0' { return $false }
        'ssd' { return $Hw.Ssd } 'hdd' { return $Hw.Hdd }
        'desktop' { return (-not $Hw.Laptop) } 'laptop' { return $Hw.Laptop }
        'win11' { return $Hw.Win11 }
        default { return $false }
    }
}

# ───────────────────────── Główne okno ─────────────────────────
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ZENITH - Windows Optimization Suite" Width="1040" Height="800" MinWidth="900" MinHeight="650"
        WindowStartupLocation="CenterScreen" Background="#0B0F1A" Foreground="#E6EAF2" FontFamily="Segoe UI" Opacity="0">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#E6EAF2"/><Setter Property="Background" Value="#1B2438"/>
      <Setter Property="Padding" Value="14,8"/><Setter Property="Margin" Value="4"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}" BorderBrush="#2A3A5E" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#26324D"/><Setter TargetName="bd" Property="BorderBrush" Value="#00D4FF"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Background" Value="#0E7490"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#0E7490"/><Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#E6EAF2"/></Style>
    <Style TargetType="ComboBox"><Setter Property="Foreground" Value="Black"/><Setter Property="Margin" Value="0,4,0,8"/><Setter Property="Padding" Value="6,4"/></Style>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#0F1626"/><Setter Property="Foreground" Value="#CFE8F5"/><Setter Property="BorderBrush" Value="#2A3A5E"/></Style>
    <Style TargetType="PasswordBox"><Setter Property="Background" Value="#0F1626"/><Setter Property="Foreground" Value="#CFE8F5"/><Setter Property="BorderBrush" Value="#2A3A5E"/><Setter Property="Padding" Value="6"/></Style>
    <Style TargetType="TabControl"><Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/></Style>
    <Style TargetType="TabItem">
      <Setter Property="Foreground" Value="#9AA6C0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border x:Name="tb" Margin="2,0" Padding="16,9" CornerRadius="8,8,0,0" Background="Transparent" BorderThickness="0,0,0,2" BorderBrush="Transparent">
              <ContentPresenter ContentSource="Header" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="tb" Property="BorderBrush" Value="#00D4FF"/><Setter TargetName="tb" Property="Background" Value="#141C33"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="130"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <Border Grid.Row="0" CornerRadius="14" Padding="18,12" Margin="0,0,0,10" x:Name="Header">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#10304A" Offset="0"/><GradientStop Color="#241B4D" Offset="1"/></LinearGradientBrush></Border.Background>
      <StackPanel>
        <TextBlock Text="Z E N I T H" FontSize="26" FontWeight="Bold" Foreground="#FFFFFF"/>
        <TextBlock x:Name="TxtInfo" Text="" FontSize="12" Foreground="#9FD9EA" Margin="0,4,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Border>

    <TabControl Grid.Row="1" x:Name="Tabs">
      <TabItem Header="Tweaki">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="10"><StackPanel x:Name="PnlTweaks"/></ScrollViewer>
      </TabItem>

      <TabItem Header="Karta sieciowa">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14">
          <StackPanel MaxWidth="760" HorizontalAlignment="Left">
            <TextBlock Text="Wybierz kartę sieciową" FontWeight="SemiBold"/>
            <ComboBox x:Name="CmbAdapter"/>
            <TextBlock x:Name="TxtAdapter" Foreground="#8A94A8" FontSize="12" Margin="0,0,0,10" TextWrapping="Wrap"/>
            <TextBlock Text="Prędkość i duplex" FontWeight="SemiBold"/>
            <ComboBox x:Name="CmbSpeed"/>
            <TextBlock Text="Uwaga: ręczne wymuszenie prędkości przy złym kablu/routerze zerwie połączenie. Zalecane: Auto Negotiation." Foreground="#E3A857" FontSize="11.5" Margin="0,0,0,12" TextWrapping="Wrap"/>
            <TextBlock Text="Opcje karty (zaznacz, aby WYŁĄCZYĆ na karcie)" FontWeight="SemiBold" Margin="0,4,0,4"/>
            <CheckBox x:Name="ChkEEE" Content="Energy Efficient Ethernet / Green Ethernet / oszczędzanie energii karty (mniejsze opóźnienia)" Margin="0,3"/>
            <CheckBox x:Name="ChkFlow" Content="Flow Control (kontrola przepływu)" Margin="0,3"/>
            <CheckBox x:Name="ChkInt" Content="Interrupt Moderation (niższy ping kosztem trochę większego użycia CPU)" Margin="0,3"/>
            <CheckBox x:Name="ChkLso" Content="Large Send Offload v2 (IPv4/IPv6)" Margin="0,3"/>
            <CheckBox x:Name="ChkPwr" Content="Pozwól komputerowi wyłączać kartę dla oszczędzania energii" Margin="0,3"/>
            <CheckBox x:Name="ChkNagle" Content="Wyłącz algorytm Nagle na tej karcie" Margin="0,3"/>
            <TextBlock Text="Serwery DNS" FontWeight="SemiBold" Margin="0,14,0,0"/>
            <ComboBox x:Name="CmbDns"/>
            <CheckBox x:Name="ChkRestartAd" Content="Zrestartuj kartę po zastosowaniu (zalecane)" IsChecked="True" Margin="0,4,0,10"/>
            <WrapPanel>
              <Button x:Name="BtnNetApply" Style="{StaticResource Accent}" Content="Zastosuj na karcie"/>
              <Button x:Name="BtnNetProps" Content="Pokaż wszystkie opcje karty w logu"/>
              <Button x:Name="BtnNetFlush" Content="Wyczyść cache DNS"/>
            </WrapPanel>
          </StackPanel>
        </ScrollViewer>
      </TabItem>

      <TabItem Header="Czyszczenie">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14">
          <StackPanel>
            <StackPanel x:Name="PnlClean"/>
            <Button x:Name="BtnClean" Style="{StaticResource Accent}" Content="Wyczyść zaznaczone" HorizontalAlignment="Left" Margin="0,12,0,0"/>
          </StackPanel>
        </ScrollViewer>
      </TabItem>

      <TabItem Header="Debloat">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14">
          <StackPanel>
            <TextBlock Text="Usuwa wbudowane aplikacje Microsoft. Można je później doinstalować ze Sklepu." Foreground="#8A94A8" Margin="0,0,0,8"/>
            <StackPanel x:Name="PnlDebloat"/>
            <Button x:Name="BtnDebloat" Style="{StaticResource Accent}" Content="Usuń zaznaczone aplikacje" HorizontalAlignment="Left" Margin="0,12,0,0"/>
          </StackPanel>
        </ScrollViewer>
      </TabItem>

      <TabItem Header="Programy">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14">
          <StackPanel>
            <TextBlock Text="Instalacja przez winget (otworzy się okno z postępem)." Foreground="#8A94A8" Margin="0,0,0,8"/>
            <WrapPanel x:Name="PnlApps"/>
            <Button x:Name="BtnInstall" Style="{StaticResource Accent}" Content="Zainstaluj zaznaczone" HorizontalAlignment="Left" Margin="0,12,0,0"/>
          </StackPanel>
        </ScrollViewer>
      </TabItem>

      <TabItem Header="Narzędzia">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14"><WrapPanel x:Name="PnlTools"/></ScrollViewer>
      </TabItem>

      <TabItem Header="AI Doradca">
        <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="14">
          <StackPanel MaxWidth="800" HorizontalAlignment="Left">
            <TextBlock TextWrapping="Wrap" Foreground="#9AA6C0" Text="AI dobierze tweaki do Twojego sprzętu i zaznaczy je w zakładce Tweaki. Wysyłane jest tylko podsumowanie sprzętu (CPU, GPU, RAM, typ dysku, laptop/desktop) i lista nazw tweaków. Potrzebujesz własnego klucza API Anthropic (console.anthropic.com). Klucz nie jest nigdzie zapisywany."/>
            <TextBlock Text="Klucz API" FontWeight="SemiBold" Margin="0,12,0,4"/>
            <PasswordBox x:Name="PwdKey"/>
            <TextBlock Text="Dodatkowy opis (np. 'gram w CS2 i Valorant, mam słabe Wi-Fi')" FontWeight="SemiBold" Margin="0,12,0,4"/>
            <TextBox x:Name="TxtGoal" Height="60" TextWrapping="Wrap" AcceptsReturn="True" Padding="6"/>
            <Button x:Name="BtnAI" Style="{StaticResource Accent}" Content="Poproś AI o rekomendacje" HorizontalAlignment="Left" Margin="0,12,0,0"/>
            <TextBox x:Name="TxtAI" Height="220" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Padding="8" Margin="0,8,0,0"/>
          </StackPanel>
        </ScrollViewer>
      </TabItem>
    </TabControl>

    <TextBox Grid.Row="2" x:Name="LogBox" IsReadOnly="True" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12" Padding="8" Margin="0,8,0,8"/>

    <Grid Grid.Row="3">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <StackPanel Orientation="Horizontal">
        <CheckBox x:Name="ChkRestore" Content="Utwórz punkt przywracania przed zmianami" IsChecked="True" VerticalAlignment="Center" Margin="4,0,12,0"/>
      </StackPanel>
      <WrapPanel Grid.Column="1" HorizontalAlignment="Right">
        <Button x:Name="BtnRec" Content="Rekomendowane"/>
        <Button x:Name="BtnNone" Content="Odznacz wszystko"/>
        <Button x:Name="BtnUndo" Content="Cofnij zaznaczone"/>
        <Button x:Name="BtnApply" Style="{StaticResource Accent}" Content="Zastosuj zaznaczone"/>
      </WrapPanel>
    </Grid>
  </Grid>
</Window>
'@

Set-Splash 'Przygotowywanie interfejsu...' 0.92
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xaml)))
$names = 'TxtInfo','Tabs','PnlTweaks','CmbAdapter','TxtAdapter','CmbSpeed','ChkEEE','ChkFlow','ChkInt','ChkLso','ChkPwr','ChkNagle','CmbDns','ChkRestartAd','BtnNetApply','BtnNetProps','BtnNetFlush','PnlClean','BtnClean','PnlDebloat','BtnDebloat','PnlApps','BtnInstall','PnlTools','PwdKey','TxtGoal','BtnAI','TxtAI','LogBox','ChkRestore','BtnRec','BtnNone','BtnUndo','BtnApply','Header'
foreach ($n in $names) { Set-Variable -Name $n -Value $win.FindName($n) }

function Log($m) { $LogBox.AppendText("[$(Get-Date -Format HH:mm:ss)] $m`r`n"); $LogBox.ScrollToEnd(); Pump }

function New-Check($panel, $title, $desc) {
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Margin = '0,5,0,5'
    $sp = New-Object Windows.Controls.StackPanel
    $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = $title; $t1.FontWeight = 'SemiBold'; $t1.Foreground = (Brush '#E6EAF2')
    $sp.Children.Add($t1) | Out-Null
    if ($desc) {
        $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = $desc; $t2.FontSize = 11.5; $t2.TextWrapping = 'Wrap'; $t2.MaxWidth = 800; $t2.Foreground = (Brush '#8A94A8')
        $sp.Children.Add($t2) | Out-Null
    }
    $cb.Content = $sp
    $panel.Children.Add($cb) | Out-Null
    return $cb
}
function New-Heading($panel, $text) {
    $h = New-Object Windows.Controls.TextBlock
    $h.Text = $text.ToUpper(); $h.FontWeight = 'Bold'; $h.FontSize = 13; $h.Margin = '0,16,0,4'; $h.Foreground = (Brush '#00D4FF')
    $panel.Children.Add($h) | Out-Null
}

$TxtInfo.Text = "$($Hw.Os)  |  CPU: $($Hw.Cpu)  |  GPU: $($Hw.Gpu)  |  RAM: $($Hw.Ram) GB  |  Dysk C: $(if($Hw.Hdd){'HDD'}else{'SSD/NVMe'})  |  Typ: $(if($Hw.Laptop){'Laptop'}else{'Desktop'})"

# --- Zakładka Tweaki ---
$TweakBoxes = @{}
foreach ($cat in ($Tweaks | Select-Object -ExpandProperty Cat -Unique)) {
    New-Heading $PnlTweaks $cat
    foreach ($t in ($Tweaks | Where-Object Cat -eq $cat)) {
        $cb = New-Check $PnlTweaks $t.Name $t.Desc
        $TweakBoxes[$t.Id] = $cb
    }
}

function New-RestorePoint {
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description 'ZENITH' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Log 'Utworzono punkt przywracania.'
    } catch { Log "Punkt przywracania nie został utworzony (Windows pozwala zwykle raz na 24h): $($_.Exception.Message)" }
}
function Restart-ExplorerIfNeeded($ids) {
    if ($ids | Where-Object { $ExplorerTweaks -contains $_ }) { Log 'Restart Eksploratora...'; Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue }
}
function Get-Selected { $Tweaks | Where-Object { $TweakBoxes[$_.Id].IsChecked } }

$BtnRec.Add_Click({
    foreach ($t in $Tweaks) { $TweakBoxes[$t.Id].IsChecked = [bool](Test-Rec $t) }
    Log 'Zaznaczono tweaki rekomendowane dla wykrytego sprzętu.'
})
$BtnNone.Add_Click({ foreach ($t in $Tweaks) { $TweakBoxes[$t.Id].IsChecked = $false } })
$BtnApply.Add_Click({
    $sel = @(Get-Selected)
    if (-not $sel) { Log 'Nic nie zaznaczono.'; return }
    if ($ChkRestore.IsChecked) { New-RestorePoint }
    foreach ($t in $sel) {
        try { & $t.Do; Log "✔ $($t.Name)" } catch { Log "✖ $($t.Name): $($_.Exception.Message)" }
        Pump
    }
    Restart-ExplorerIfNeeded ($sel.Id)
    Log 'Gotowe. Część zmian (HAGS, usługi, TCP) wymaga restartu komputera.'
})
$BtnUndo.Add_Click({
    $sel = @(Get-Selected)
    if (-not $sel) { Log 'Nic nie zaznaczono.'; return }
    foreach ($t in $sel) {
        try { & $t.Undo; Log "↩ Cofnięto: $($t.Name)" } catch { Log "✖ $($t.Name): $($_.Exception.Message)" }
        Pump
    }
    Restart-ExplorerIfNeeded ($sel.Id)
})

# --- Zakładka Karta sieciowa ---
'Bez zmian', 'Auto Negotiation (zalecane)', '100 Mbps Full Duplex', '1 Gbps Full Duplex' | ForEach-Object { $CmbSpeed.Items.Add($_) | Out-Null }
'Bez zmian', 'Cloudflare (1.1.1.1)', 'Google (8.8.8.8)', 'Quad9 (9.9.9.9)', 'Automatyczny (DHCP)' | ForEach-Object { $CmbDns.Items.Add($_) | Out-Null }
$CmbSpeed.SelectedIndex = 0; $CmbDns.SelectedIndex = 0

$ads = @($AdaptersData)
foreach ($a in $ads) { $CmbAdapter.Items.Add($a.Name) | Out-Null }
$up = $ads | Where-Object Status -eq 'Up' | Select-Object -First 1
if ($up) { $CmbAdapter.SelectedItem = $up.Name } elseif ($CmbAdapter.Items.Count) { $CmbAdapter.SelectedIndex = 0 }

$CmbAdapter.Add_SelectionChanged({
    $a = Get-NetAdapter -Name $CmbAdapter.SelectedItem -ErrorAction SilentlyContinue
    if ($a) { $TxtAdapter.Text = "$($a.InterfaceDescription)  |  Status: $($a.Status)  |  Prędkość: $($a.LinkSpeed)  |  Full duplex: $($a.FullDuplex)" }
})
if ($CmbAdapter.SelectedItem) {
    $a0 = $ads | Where-Object Name -eq $CmbAdapter.SelectedItem | Select-Object -First 1
    $TxtAdapter.Text = "$($a0.InterfaceDescription)  |  Status: $($a0.Status)  |  Prędkość: $($a0.LinkSpeed)  |  Full duplex: $($a0.FullDuplex)"
}

function Set-Adv($name, $keyword, $value) {
    $p = Get-NetAdapterAdvancedProperty -Name $name -RegistryKeyword $keyword -ErrorAction SilentlyContinue
    if ($p) {
        try { Set-NetAdapterAdvancedProperty -Name $name -RegistryKeyword $keyword -RegistryValue $value -ErrorAction Stop; Log "  ✔ $($p.DisplayName) -> ustawiono" }
        catch { Log "  ✖ $($p.DisplayName): $($_.Exception.Message)" }
    }
}

$BtnNetApply.Add_Click({
    $name = $CmbAdapter.SelectedItem
    if (-not $name) { Log 'Wybierz kartę sieciową.'; return }
    $ad = Get-NetAdapter -Name $name
    if ($ChkRestore.IsChecked) { New-RestorePoint }
    Log "Karta: $name"
    switch ($CmbSpeed.SelectedIndex) {
        1 { Set-Adv $name '*SpeedDuplex' 0 }
        2 { Set-Adv $name '*SpeedDuplex' 4 }
        3 { Set-Adv $name '*SpeedDuplex' 6 }
    }
    if ($ChkEEE.IsChecked) { foreach ($k in '*EEE', 'EnableGreenEthernet', 'AdvancedEEE', 'ULPMode', 'PowerSavingMode', 'EEELinkAdvertisement', 'GigaLite') { Set-Adv $name $k 0 } }
    if ($ChkFlow.IsChecked) { Set-Adv $name '*FlowControl' 0 }
    if ($ChkInt.IsChecked) { Set-Adv $name '*InterruptModeration' 0 }
    if ($ChkLso.IsChecked) { Set-Adv $name '*LsoV2IPv4' 0; Set-Adv $name '*LsoV2IPv6' 0 }
    if ($ChkPwr.IsChecked) {
        $cls = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
        foreach ($k in Get-ChildItem $cls -ErrorAction SilentlyContinue) {
            $id = (Get-ItemProperty $k.PSPath -Name NetCfgInstanceId -ErrorAction SilentlyContinue).NetCfgInstanceId
            if ($id -eq $ad.InterfaceGuid) { Set-Reg $k.PSPath 'PnPCapabilities' 24; Log '  ✔ Wyłączono oszczędzanie energii karty (PnPCapabilities)' }
        }
    }
    if ($ChkNagle.IsChecked) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($ad.InterfaceGuid)"
        Set-Reg $p 'TcpAckFrequency' 1; Set-Reg $p 'TCPNoDelay' 1; Set-Reg $p 'TcpDelAckTicks' 0
        Log '  ✔ Wyłączono algorytm Nagle na karcie'
    }
    switch ($CmbDns.SelectedIndex) {
        1 { Set-DnsClientServerAddress -InterfaceAlias $name -ServerAddresses @('1.1.1.1', '1.0.0.1'); Log '  ✔ DNS: Cloudflare' }
        2 { Set-DnsClientServerAddress -InterfaceAlias $name -ServerAddresses @('8.8.8.8', '8.8.4.4'); Log '  ✔ DNS: Google' }
        3 { Set-DnsClientServerAddress -InterfaceAlias $name -ServerAddresses @('9.9.9.9', '149.112.112.112'); Log '  ✔ DNS: Quad9' }
        4 { Set-DnsClientServerAddress -InterfaceAlias $name -ResetServerAddresses; Log '  ✔ DNS: automatyczny' }
    }
    if ($ChkRestartAd.IsChecked) { Log 'Restart karty (połączenie zniknie na chwilę)...'; Restart-NetAdapter -Name $name -ErrorAction SilentlyContinue }
    Log 'Zakończono ustawienia karty.'
})
$BtnNetProps.Add_Click({
    $name = $CmbAdapter.SelectedItem
    if (-not $name) { return }
    Log "Opcje zaawansowane karty $name :"
    Get-NetAdapterAdvancedProperty -Name $name -ErrorAction SilentlyContinue | ForEach-Object { Log "  $($_.DisplayName) = $($_.DisplayValue)  [$($_.RegistryKeyword)]" }
})
$BtnNetFlush.Add_Click({ ipconfig /flushdns | Out-Null; Log 'Wyczyszczono cache DNS.' })

# --- Zakładka Czyszczenie ---
$CleanItems = @(
    @{ N = 'Pliki tymczasowe użytkownika';        P = { @("$env:TEMP") } },
    @{ N = 'Pliki tymczasowe Windows';            P = { @("$env:WINDIR\Temp") } },
    @{ N = 'Prefetch';                            P = { @("$env:WINDIR\Prefetch") } },
    @{ N = 'Cache Windows Update';                P = { @("$env:WINDIR\SoftwareDistribution\Download") }; Svc = @('wuauserv', 'bits') },
    @{ N = 'Raporty błędów Windows (WER)';        P = { @("$env:ProgramData\Microsoft\Windows\WER") } },
    @{ N = 'Cache shaderów DirectX / NVIDIA';     P = { @("$env:LOCALAPPDATA\D3DSCache", "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache") } },
    @{ N = 'Cache Chrome / Edge (zamknij przeglądarki)'; P = { @("$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache", "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache") } },
    @{ N = 'Cache miniatur';                      P = { @("$env:LOCALAPPDATA\Microsoft\Windows\Explorer") }; Filter = 'thumbcache_*.db' },
    @{ N = 'Kosz';                                Recycle = $true }
)
$CleanBoxes = @()
foreach ($ci in $CleanItems) { $cb = New-Check $PnlClean $ci.N $null; $cb.IsChecked = $true; $CleanBoxes += $cb }

function Get-DirSize($path, $filter) {
    if (-not (Test-Path $path)) { return 0 }
    $items = if ($filter) { Get-ChildItem -Path $path -Filter $filter -Recurse -Force -File -ErrorAction SilentlyContinue } else { Get-ChildItem -Path $path -Recurse -Force -File -ErrorAction SilentlyContinue }
    return [long](($items | Measure-Object Length -Sum).Sum)
}
$BtnClean.Add_Click({
    $total = 0L
    for ($i = 0; $i -lt $CleanItems.Count; $i++) {
        if (-not $CleanBoxes[$i].IsChecked) { continue }
        $ci = $CleanItems[$i]
        Log "Czyszczenie: $($ci.N)"
        if ($ci.Recycle) { try { Clear-RecycleBin -Force -ErrorAction SilentlyContinue } catch {}; continue }
        if ($ci.Svc) { $ci.Svc | ForEach-Object { Stop-Service $_ -Force -ErrorAction SilentlyContinue } }
        foreach ($p in (& $ci.P)) {
            $before = Get-DirSize $p $ci.Filter
            if (Test-Path $p) {
                if ($ci.Filter) { Get-ChildItem -Path $p -Filter $ci.Filter -Force -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue }
                else { Get-ChildItem -Path $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
            }
            $after = Get-DirSize $p $ci.Filter
            $total += [math]::Max(0, $before - $after)
        }
        if ($ci.Svc) { $ci.Svc | ForEach-Object { Start-Service $_ -ErrorAction SilentlyContinue } }
        Pump
    }
    Log ("Gotowe. Zwolniono około {0:N0} MB." -f ($total / 1MB))
})

# --- Zakładka Debloat ---
$Debloat = [ordered]@{
    'Wiadomości (Bing News)' = 'Microsoft.BingNews'; 'Pogoda' = 'Microsoft.BingWeather'; 'Groove Muzyka' = 'Microsoft.ZuneMusic'
    'Filmy i TV' = 'Microsoft.ZuneVideo'; 'Solitaire Collection' = 'Microsoft.MicrosoftSolitaireCollection'; 'Uzyskaj pomoc' = 'Microsoft.GetHelp'
    'Wprowadzenie (Tips)' = 'Microsoft.Getstarted'; 'Telefon (Your Phone)' = 'Microsoft.YourPhone'; 'Clipchamp' = 'Clipchamp.Clipchamp'
    'Microsoft Teams (osobisty)' = 'MicrosoftTeams'; 'Centrum opinii' = 'Microsoft.WindowsFeedbackHub'; 'Power Automate' = 'Microsoft.PowerAutomateDesktop'
    'Microsoft To Do' = 'Microsoft.Todos'; 'Mapy' = 'Microsoft.WindowsMaps'; 'Skype' = 'Microsoft.SkypeApp'; 'Mixed Reality Portal' = 'Microsoft.MixedReality.Portal'
}
$DebloatBoxes = @{}
foreach ($k in $Debloat.Keys) { $DebloatBoxes[$k] = New-Check $PnlDebloat $k $null }
$BtnDebloat.Add_Click({
    foreach ($k in $Debloat.Keys) {
        if (-not $DebloatBoxes[$k].IsChecked) { continue }
        try { Get-AppxPackage -AllUsers -Name $Debloat[$k] | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue; Log "✔ Usunięto: $k" } catch { Log "✖ $k : $($_.Exception.Message)" }
        Pump
    }
    Log 'Debloat zakończony.'
})

# --- Zakładka Programy ---
$Apps = [ordered]@{
    'Google Chrome' = 'Google.Chrome'; 'Firefox' = 'Mozilla.Firefox'; 'Brave' = 'Brave.Brave'; '7-Zip' = '7zip.7zip'; 'VLC' = 'VideoLAN.VLC'
    'Discord' = 'Discord.Discord'; 'Steam' = 'Valve.Steam'; 'Notepad++' = 'Notepad++.Notepad++'; 'VS Code' = 'Microsoft.VisualStudioCode'
    'Spotify' = 'Spotify.Spotify'; 'OBS Studio' = 'OBSProject.OBSStudio'; 'Git' = 'Git.Git'; 'PowerToys' = 'Microsoft.PowerToys'
    'HWiNFO' = 'REALiX.HWiNFO'; 'MSI Afterburner' = 'Guru3D.Afterburner'; 'CPU-Z' = 'CPUID.CPU-Z'
}
$AppBoxes = @{}
foreach ($k in $Apps.Keys) { $cb = New-Check $PnlApps $k $null; $cb.Width = 210; $AppBoxes[$k] = $cb }
$BtnInstall.Add_Click({
    $ids = @($Apps.Keys | Where-Object { $AppBoxes[$_].IsChecked } | ForEach-Object { $Apps[$_] })
    if (-not $ids) { Log 'Nie wybrano programów.'; return }
    $cmd = ($ids | ForEach-Object { "winget install -e --id $_ --accept-source-agreements --accept-package-agreements" }) -join '; '
    Start-Console $cmd
    Log "Uruchomiono instalację: $($ids -join ', ')"
})

# --- Zakładka Narzędzia ---
$Tools = @(
    @('SFC - napraw pliki systemowe',        { Start-Console 'sfc /scannow' }),
    @('DISM - napraw obraz Windows',         { Start-Console 'DISM /Online /Cleanup-Image /RestoreHealth' }),
    @('CHKDSK - skan dysku C:',              { Start-Console 'chkdsk C: /scan' }),
    @('Aktualizuj wszystkie programy (winget)', { Start-Console 'winget upgrade --all --accept-source-agreements --accept-package-agreements' }),
    @('Reset sieci (Winsock + IP + DNS)',    { Start-Console 'netsh winsock reset; netsh int ip reset; ipconfig /flushdns; Write-Host "Zrestartuj komputer."' }),
    @('Utwórz punkt przywracania',           { New-RestorePoint }),
    @('Menedżer zadań',                      { Start-Process taskmgr }),
    @('Autostart (Ustawienia)',              { Start-Process 'ms-settings:startupapps' }),
    @('Menedżer urządzeń',                   { Start-Process devmgmt.msc }),
    @('Usługi',                              { Start-Process services.msc }),
    @('Połączenia sieciowe',                 { Start-Process ncpa.cpl }),
    @('Opcje zasilania',                     { Start-Process powercfg.cpl }),
    @('Windows Update',                      { Start-Process 'ms-settings:windowsupdate' }),
    @('Oczyszczanie dysku (cleanmgr)',       { Start-Process cleanmgr })
)
foreach ($t in $Tools) {
    $b = New-Object Windows.Controls.Button
    $b.Content = $t[0]; $b.Width = 300; $b.Tag = $t[1]
    $b.Add_Click({ param($s, $e) & $s.Tag })
    $PnlTools.Children.Add($b) | Out-Null
}

# --- Zakładka AI Doradca ---
$BtnAI.Add_Click({
    $key = $PwdKey.Password
    if (-not $key) { $TxtAI.Text = 'Wpisz klucz API.'; return }
    $TxtAI.Text = 'Pytam AI...'; Pump
    $list = ($Tweaks | ForEach-Object { "$($_.Id): $($_.Name)" }) -join "`n"
    $prompt = @"
Sprzęt użytkownika: CPU: $($Hw.Cpu); GPU: $($Hw.Gpu); RAM: $($Hw.Ram) GB; dysk C: $(if($Hw.Hdd){'HDD'}else{'SSD'}); typ: $(if($Hw.Laptop){'laptop'}else{'desktop'}); system: $($Hw.Os).
Cel użytkownika: $($TxtGoal.Text)

Dostępne tweaki Windows (id: nazwa):
$list

Wybierz tylko te tweaki, które realnie mają sens dla tego sprzętu i celu (unikaj ryzykownych). Odpowiedz WYŁĄCZNIE poprawnym JSON-em bez markdown, w formacie:
{"ids":["id1","id2"],"opis":"krótkie uzasadnienie po polsku, max 8 zdań"}
"@
    $body = @{ model = 'claude-sonnet-4-6'; max_tokens = 1500; messages = @(@{ role = 'user'; content = $prompt }) } | ConvertTo-Json -Depth 6
    try {
        $r = Invoke-RestMethod -Uri 'https://api.anthropic.com/v1/messages' -Method Post -ContentType 'application/json; charset=utf-8' `
            -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } -Body ([Text.Encoding]::UTF8.GetBytes($body))
        $txt = ($r.content | Where-Object type -eq 'text' | Select-Object -First 1).text
        $m = [regex]::Match($txt, '\{[\s\S]*\}')
        $j = $m.Value | ConvertFrom-Json
        foreach ($t in $Tweaks) { $TweakBoxes[$t.Id].IsChecked = ($j.ids -contains $t.Id) }
        $TxtAI.Text = "Zaznaczono $(@($j.ids).Count) tweaków w zakładce Tweaki.`r`n`r`n$($j.opis)"
        Log 'AI zaznaczyło rekomendowane tweaki. Sprawdź je i kliknij "Zastosuj zaznaczone".'
    } catch { $TxtAI.Text = "Błąd: $($_.Exception.Message)" }
})

# ───────────────────────── Start ─────────────────────────
Log 'ZENITH gotowy. Kliknij "Rekomendowane" aby zaznaczyć tweaki dopasowane do Twojego sprzętu.'
$win.Add_ContentRendered({
    $win.BeginAnimation([Windows.Window]::OpacityProperty, (New-Anim 0 1 0.6))
    $tt = New-Object Windows.Media.TranslateTransform
    $Header.RenderTransform = $tt
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-Anim -30 0 0.6))
})
Stop-Splash
$win.ShowDialog() | Out-Null
