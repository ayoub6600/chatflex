// The PowerShell helper ChatFlex on Windows writes next to itself and runs:
// Windows UI Automation for reading the screen, clicks and typing, read-only
// SQL for the program's own database, and WhatsApp sending.
const agentScript = r'''
# ChatFlex desktop helper: finds and drives the customer's programs (first: Aboghris).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File agent.ps1 <command> <input.json>
param([string]$Cmd, [string]$InFile)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Text;
public static class CfW {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, IntPtr e);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public struct RECT { public int L, T, R, B; }
}
"@
[void][CfW]::SetProcessDPIAware()
$in = @{}
if ($InFile -and (Test-Path $InFile)) { $in = Get-Content -Raw -Encoding UTF8 $InFile | ConvertFrom-Json }
$Pattern = 'ghris|غريس|AbuGh|Aboghris'
function Out($o) { $o | ConvertTo-Json -Depth 6 -Compress }

function Find-Window([string]$app) {
  $pat = if ($app -and $app -notmatch 'غريس|ghris') { [regex]::Escape($app) } else { $Pattern }
  Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and ($_.MainWindowTitle -match $pat -or $_.ProcessName -match $pat) } | Select-Object -First 1
}
function Front([IntPtr]$h) {
  if ([CfW]::IsIconic($h)) { [void][CfW]::ShowWindow($h, 9) }
  [CfW]::keybd_event(0x12, 0, 0, [IntPtr]::Zero); [CfW]::keybd_event(0x12, 0, 2, [IntPtr]::Zero)
  [void][CfW]::SetForegroundWindow($h); Start-Sleep -Milliseconds 300
}
function Target {
  $fg = [CfW]::GetForegroundWindow()
  $p = Find-Window $in.app
  if ($p) { return $p.MainWindowHandle }
  return $fg
}
function Shot([IntPtr]$h, [int]$max) {
  $r = New-Object CfW+RECT; [void][CfW]::GetWindowRect($h, [ref]$r)
  $w = [Math]::Max(1, $r.R - $r.L); $hh = [Math]::Max(1, $r.B - $r.T)
  $bmp = New-Object Drawing.Bitmap $w, $hh
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
  $scale = [Math]::Min(1.0, $max / $w)
  if ($scale -lt 1.0) {
    $small = New-Object Drawing.Bitmap ([int]($w * $scale)), ([int]($hh * $scale))
    $g2 = [Drawing.Graphics]::FromImage($small); $g2.InterpolationMode = 'HighQualityBicubic'; $g2.DrawImage($bmp, 0, 0, $small.Width, $small.Height); $g2.Dispose()
    $bmp.Dispose(); $bmp = $small
  }
  $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
  return @{ bmp = $bmp; png = $ms.ToArray(); left = $r.L; top = $r.T; scale = $scale }
}

switch ($Cmd) {
  'detect' {
    $found = @()
    foreach ($p in (Get-Process | Where-Object { $_.ProcessName -match $Pattern -or $_.MainWindowTitle -match $Pattern })) {
      $path = try { $p.MainModule.FileName } catch { '' }
      $found += @{ name = 'أبو غريس'; path = $path; running = $true; title = $p.MainWindowTitle }
    }
    $sh = New-Object -ComObject WScript.Shell
    $links = @()
    foreach ($d in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), "$env:APPDATA\Microsoft\Windows\Start Menu", "$env:ProgramData\Microsoft\Windows\Start Menu")) {
      if (Test-Path $d) { $links += Get-ChildItem $d -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $Pattern } }
    }
    $dirs = @()
    # Scan the running program's own folder (and a couple levels up), where its config usually lives.
    foreach ($pr in $found) {
      if ($pr.path) {
        $d0 = try { Split-Path $pr.path } catch { '' }
        if ($d0) { $dirs += $d0; $up = try { Split-Path $d0 } catch { '' }; if ($up) { $dirs += $up; $up2 = try { Split-Path $up } catch { '' }; if ($up2) { $dirs += $up2 } } }
      }
    }
    foreach ($l in $links) { $t = $sh.CreateShortcut($l.FullName).TargetPath; if ($t) { $dirs += Split-Path $t; if (-not ($found | Where-Object { $_.path -eq $t })) { $found += @{ name = 'أبو غريس'; path = $t; running = $false; title = $l.BaseName } } } }
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'C:\', 'D:\')) {
      if ($root -and (Test-Path $root)) { $dirs += Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $Pattern } | ForEach-Object FullName }
    }
    # Aboghris connects to SQL Server itself, so its own connection string (with the
    # server, database, user and password) is usually in its config files or the registry.
    # We collect every candidate so ChatFlex can read the database the same way, read-only.
    $conns = @(); $data = @()
    function Add-Conn([string]$s) {
      if (-not $s) { return }
      $s = $s.Trim().Trim('"').Trim("'")
      if ($s -match '(?i)(data source|server|address|addr|network address)\s*=' -and $script:conns -notcontains $s) { $script:conns += $s }
    }
    # Some programs keep the server, database, user and password as SEPARATE keys (in a
    # config file or a registry key) instead of one connection string. Pull them out and
    # assemble a candidate; try_conn checks each one with a real query, so a wrong guess just fails.
    function Pick([string]$txt, [string[]]$keys) {
      foreach ($k in $keys) {
        $m = [regex]::Match([string]$txt, '(?i)(?:^|[;\s",''{>\]])' + [regex]::Escape($k) + '["'']?\s*[=:]\s*["'']?([^;"''<>\r\n,}\]]+)')
        if ($m.Success -and $m.Groups[1].Value.Trim()) { return $m.Groups[1].Value.Trim() }
      }
      return ''
    }
    function Assemble([string]$txt) {
      $srv = Pick $txt @('data source', 'servername', 'server name', 'server', 'address', 'network address', 'host', 'db_server')
      $db = Pick $txt @('initial catalog', 'database name', 'database', 'catalog', 'db_name', 'dbname')
      $usr = Pick $txt @('user id', 'userid', 'uid', 'user name', 'username', 'db_user', 'login')
      $pwd = Pick $txt @('password', 'pwd', 'db_pass')
      if ($srv -and $db) {
        if ($usr) { Add-Conn "Server=$srv;Database=$db;User Id=$usr;Password=$pwd;" }
        else { Add-Conn "Server=$srv;Database=$db;Integrated Security=true;" }
      }
    }
    $rx = '(?i)((?:data source|server|address|addr|network address)\s*=\s*[^;"''<>\r\n]+;(?:[^"''<>\r\n]*=[^;"''<>\r\n]*;?)*)'
    foreach ($dir in ($dirs | Select-Object -Unique)) {
      $files = Get-ChildItem $dir -Recurse -Depth 3 -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(ini|config|xml|txt|udl|cfg|dat|conf|json|dll)$' -and $_.Length -lt 20000000 }
      foreach ($f in $files) {
        if ($f.Extension -notmatch 'dll') { $data += $f.FullName }
        if ($f.Length -lt 2000000) {
          $txt = Get-Content -Raw -ErrorAction SilentlyContinue $f.FullName
          foreach ($m in [regex]::Matches([string]$txt, $rx)) { Add-Conn $m.Groups[1].Value }
          Assemble ([string]$txt)
        }
      }
    }
    # Aboghris keeps settings in the registry too.
    foreach ($base in @('HKCU:\Software', 'HKLM:\Software', 'HKLM:\Software\WOW6432Node')) {
      foreach ($key in (Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match $Pattern })) {
        $blob = ''
        foreach ($p in (Get-ItemProperty $key.PSPath -ErrorAction SilentlyContinue).PSObject.Properties) {
          if ($p.Value -is [string]) { $blob += ($p.Name + '=' + $p.Value + ";`n"); foreach ($m in [regex]::Matches($p.Value, $rx)) { Add-Conn $m.Groups[1].Value } }
        }
        Assemble $blob
      }
    }
    # Aboghris is already talking to its SQL Server. Find that server from its live
    # network connections, and add Windows-auth candidates: if Aboghris signs in to SQL
    # with the Windows user, ChatFlex (same user) can read the same database with no password.
    $servers = @()
    try {
      $pids = @((Get-Process | Where-Object { $_.ProcessName -match $Pattern -or $_.MainWindowTitle -match $Pattern }).Id)
      if ($pids.Count) {
        foreach ($t in (netstat -ano)) {
          if ($t -notmatch 'ESTABLISHED') { continue }
          $parts = ($t.Trim() -split '\s+')
          if ($parts.Count -lt 5 -or $parts[0] -ne 'TCP') { continue }
          if ($pids -notcontains [int]$parts[$parts.Count - 1]) { continue }
          $mm = [regex]::Match($parts[2], '^(.*):(\d+)$')
          if (-not $mm.Success) { continue }
          $ip = $mm.Groups[1].Value; $port = $mm.Groups[2].Value
          if (-not $ip -or $ip -match '^(127\.|0\.0\.0\.0|::1|\[)') { continue }
          $cand = if ($port -eq '1433') { $ip } else { "$ip,$port" }
          if ($servers -notcontains $cand) { $servers += $cand }
        }
      }
    } catch {}
    foreach ($cs in $conns) {
      $m = [regex]::Match($cs, '(?i)(?:data source|server|address|addr|network address)\s*=\s*([^;]+)')
      if ($m.Success) { $s = $m.Groups[1].Value.Trim(); if ($s -and $servers -notcontains $s) { $servers += $s } }
    }
    $dbs = @()
    foreach ($cs in $conns) {
      $m = [regex]::Match($cs, '(?i)(?:initial catalog|database)\s*=\s*([^;]+)')
      if ($m.Success) { $d = $m.Groups[1].Value.Trim(); if ($d -and $dbs -notcontains $d) { $dbs += $d } }
    }
    if ($dbs.Count -eq 0) { $dbs = @('Marketing') }
    foreach ($srv in $servers) { foreach ($db in $dbs) { Add-Conn "Server=$srv;Database=$db;Integrated Security=true;TrustServerCertificate=true;Encrypt=false" } }
    Out @{ found = $found; data = ($data | Select-Object -First 20); conns = $conns; conn = ($conns | Select-Object -First 1); servers = $servers; dirs = ($dirs | Select-Object -Unique) }
  }
  'try_conn' {
    # Tries each candidate connection string read-only and returns the first that can actually
    # run a query (not just open — Integrated Security can open but have no read rights).
    $ok = $null; $errors = @()
    foreach ($base in @($in.conns)) {
      if (-not $base) { continue }
      $cand = @($base)
      if ($base -notmatch '(?i)TrustServerCertificate') { $cand += ($base.TrimEnd(';') + ';TrustServerCertificate=true') }
      if ($base -notmatch '(?i)Encrypt=') { $cand += ($base.TrimEnd(';') + ';TrustServerCertificate=true;Encrypt=false') }
      foreach ($cs in $cand) {
        try {
          $c = New-Object Data.SqlClient.SqlConnection $cs; $c.Open()
          $cmd = $c.CreateCommand(); $cmd.CommandText = "SELECT TOP 1 TABLE_NAME FROM INFORMATION_SCHEMA.TABLES"; $cmd.CommandTimeout = 10
          [void]$cmd.ExecuteScalar(); $c.Close()
          $ok = $cs; break
        } catch { $errors += ($_.Exception.Message); try { $c.Close() } catch {} }
      }
      if ($ok) { break }
    }
    Out @{ conn = $ok; errors = ($errors | Select-Object -First 4) }
  }
  'schema' {
    try {
      $c = New-Object Data.SqlClient.SqlConnection $in.conn; $c.Open()
      $cmd = $c.CreateCommand(); $cmd.CommandText = "SELECT TABLE_NAME, COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS ORDER BY TABLE_NAME, ORDINAL_POSITION"; $cmd.CommandTimeout = 30
      $rd = $cmd.ExecuteReader(); $t = [ordered]@{}
      while ($rd.Read()) { $n = $rd.GetString(0); if (-not $t.Contains($n)) { $t[$n] = @() }; $t[$n] += $rd.GetString(1) }
      $c.Close()
      Out @{ schema = (($t.Keys | ForEach-Object { "$_(" + ($t[$_] -join ',') + ')' }) -join "`n"); tables = $t.Keys.Count }
    } catch { try { $c.Close() } catch {}; Out @{ error = $_.Exception.Message } }
  }
  'databases' {
    $c = New-Object Data.SqlClient.SqlConnection $in.conn; $c.Open()
    $cmd = $c.CreateCommand(); $cmd.CommandText = "SELECT name FROM sys.databases WHERE database_id > 4"
    $rd = $cmd.ExecuteReader(); $l = @(); while ($rd.Read()) { $l += $rd.GetString(0) }; $c.Close()
    Out @{ databases = $l }
  }
  'sql' {
    $q = [string]$in.query
    if ($q -notmatch '^\s*(SELECT|WITH)\b' -or $q -match '(?i)\b(INSERT|UPDATE|DELETE|DROP|ALTER|EXEC|EXECUTE|MERGE|TRUNCATE|CREATE|GRANT|INTO)\b|;') { Out @{ error = 'قراية بس: SELECT واحد.' }; break }
    try {
      $c = New-Object Data.SqlClient.SqlConnection $in.conn; $c.Open()
      $cmd = $c.CreateCommand(); $cmd.CommandText = $q; $cmd.CommandTimeout = 20
      $rd = $cmd.ExecuteReader(); $cols = @(0..($rd.FieldCount - 1) | ForEach-Object { $rd.GetName($_) })
      $rows = @(($cols -join "`t")); $n = 0
      while ($rd.Read() -and $n -lt 60) { $rows += (@(0..($rd.FieldCount - 1) | ForEach-Object { "$($rd.GetValue($_))" }) -join "`t"); $n++ }
      $c.Close()
      Out @{ rows = ($rows -join "`n") }
    } catch { try { $c.Close() } catch {}; Out @{ error = $_.Exception.Message } }
  }
  'snapshot' {
    $h = Target; Front $h
    $s = Shot $h ([int]($in.max | ForEach-Object { if ($_) { $_ } else { 1280 } }))
    $root = [Windows.Automation.AutomationElement]::FromHandle($h)
    $all = $root.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    $els = @(); $i = 0
    foreach ($e in $all) {
      if ($i -ge 300) { break }
      try {
        $cur = $e.Current
        if ($cur.IsOffscreen -or $cur.BoundingRectangle.IsEmpty) { continue }
        $type = $cur.ControlType.ProgrammaticName -replace 'ControlType\.', ''
        if ($type -in @('Pane', 'Image', 'Separator', 'ScrollBar', 'Thumb', 'TitleBar') -and -not $cur.Name) { continue }
        $val = ''
        try { $vp = $e.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern); $val = $vp.Current.Value } catch {}
        $b = $cur.BoundingRectangle
        $els += @{ i = $i; type = $type; name = $cur.Name; value = $val; cx = [int]($b.X + $b.Width / 2); cy = [int]($b.Y + $b.Height / 2) }
        $i++
      } catch {}
    }
    $sb = New-Object Text.StringBuilder 256; [void][CfW]::GetWindowText($h, $sb, 256)
    Out @{ title = $sb.ToString(); elements = $els; image = [Convert]::ToBase64String($s.png); left = $s.left; top = $s.top; scale = $s.scale }
  }
  'click' {
    [void][CfW]::SetCursorPos([int]$in.x, [int]$in.y); Start-Sleep -Milliseconds 80
    $down = 2; $up = 4; if ($in.button -eq 'right') { $down = 8; $up = 16 }
    $times = if ($in.double) { 2 } else { 1 }
    for ($k = 0; $k -lt $times; $k++) { [CfW]::mouse_event($down, 0, 0, 0, [IntPtr]::Zero); [CfW]::mouse_event($up, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 60 }
    Out @{ ok = $true }
  }
  'scroll' {
    [void][CfW]::SetCursorPos([int]$in.x, [int]$in.y)
    $d = if ($in.dir -eq 'up') { 360 } else { [uint32]::MaxValue - 359 }
    [CfW]::mouse_event(0x0800, 0, 0, $d, [IntPtr]::Zero); Out @{ ok = $true }
  }
  'type' {
    [Windows.Forms.Clipboard]::SetText([string]$in.text); Start-Sleep -Milliseconds 80
    [Windows.Forms.SendKeys]::SendWait('^v'); Out @{ ok = $true }
  }
  'key' {
    $map = @{ 'ENTER' = '{ENTER}'; 'TAB' = '{TAB}'; 'ESC' = '{ESC}'; 'BACKSPACE' = '{BACKSPACE}'; 'DELETE' = '{DELETE}'; 'UP' = '{UP}'; 'DOWN' = '{DOWN}'; 'LEFT' = '{LEFT}'; 'RIGHT' = '{RIGHT}'; 'HOME' = '{HOME}'; 'END' = '{END}'; 'PGDN' = '{PGDN}'; 'PGUP' = '{PGUP}' }
    $out = ''
    foreach ($part in ([string]$in.keys).ToUpper().Split('+')) {
      switch -regex ($part) {
        '^CTRL$' { $out += '^' } '^ALT$' { $out += '%' } '^SHIFT$' { $out += '+' }
        '^F\d{1,2}$' { $out += '{' + $part + '}' }
        default { if ($map.ContainsKey($part)) { $out += $map[$part] } else { $out += $part.ToLower() } }
      }
    }
    [Windows.Forms.SendKeys]::SendWait($out); Out @{ ok = $true; sent = $out }
  }
  'focus' { $p = Find-Window $in.app; if ($p) { Front $p.MainWindowHandle; Out @{ ok = $true } } else { Out @{ ok = $false; error = 'البرنامج مش مفتوح.' } } }
  'open' { Start-Process -FilePath $in.path; Start-Sleep -Seconds 4; Out @{ ok = $true } }
  'capture' {
    $h = Target; Front $h; $s = Shot $h 1600
    if ($in.clip) { [Windows.Forms.Clipboard]::SetImage($s.bmp) }
    Out @{ image = [Convert]::ToBase64String($s.png) }
  }
  'whatsapp' {
    # Opens WhatsApp on the chat (by number, or by name through its search), pastes the picture and the text, sends.
    if ($in.phone) { Start-Process ("whatsapp://send?phone=" + $in.phone) } else { Start-Process 'whatsapp:' }
    Start-Sleep -Seconds 4
    $p = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and ($_.ProcessName -match 'WhatsApp' -or $_.MainWindowTitle -match 'WhatsApp') } | Select-Object -First 1
    if (-not $p) { Out @{ ok = $false; error = 'واتساب مش منصّب على الكمبيوتر.' }; break }
    Front $p.MainWindowHandle
    if (-not $in.phone -and $in.name) {
      [Windows.Forms.SendKeys]::SendWait('^f'); Start-Sleep -Milliseconds 500
      [Windows.Forms.Clipboard]::SetText([string]$in.name); [Windows.Forms.SendKeys]::SendWait('^v'); Start-Sleep -Milliseconds 1500
      [Windows.Forms.SendKeys]::SendWait('{DOWN}'); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('{ENTER}'); Start-Sleep -Milliseconds 1200
    }
    if ($in.image) {
      $bytes = [Convert]::FromBase64String($in.image); $ms = New-Object IO.MemoryStream (, $bytes)
      [Windows.Forms.Clipboard]::SetImage([Drawing.Image]::FromStream($ms)); [Windows.Forms.SendKeys]::SendWait('^v'); Start-Sleep -Seconds 2
      if ($in.text) { [Windows.Forms.Clipboard]::SetText([string]$in.text); [Windows.Forms.SendKeys]::SendWait('^v'); Start-Sleep -Milliseconds 400 }
      [Windows.Forms.SendKeys]::SendWait('{ENTER}')
    } elseif ($in.text) {
      [Windows.Forms.Clipboard]::SetText([string]$in.text); [Windows.Forms.SendKeys]::SendWait('^v'); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('{ENTER}')
    }
    Out @{ ok = $true }
  }
  default { Out @{ error = "unknown command $Cmd" } }
}
''';
