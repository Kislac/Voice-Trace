param(
  [Parameter(Mandatory = $true)]
  [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildRoot = Join-Path $repoRoot 'apps\desktop\build\windows'
$window = Get-Process -Name voice_trace -ErrorAction SilentlyContinue |
  Where-Object { $_.MainWindowHandle -ne 0 -and $_.Path.StartsWith($buildRoot, [StringComparison]::OrdinalIgnoreCase) } |
  Select-Object -First 1
if (-not $window) {
  throw 'Start the Voice Trace Windows app and make its window visible before capturing a PR screenshot.'
}

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;

public static class VoiceTraceWindowCapture {
  [StructLayout(LayoutKind.Sequential)]
  public struct Rect { public int Left, Top, Right, Bottom; }

  [StructLayout(LayoutKind.Sequential)]
  public struct Point { public int X, Y; }

  [DllImport("user32.dll")]
  public static extern bool GetClientRect(IntPtr window, out Rect bounds);

  [DllImport("user32.dll")]
  public static extern bool GetWindowRect(IntPtr window, out Rect bounds);

  [DllImport("user32.dll")]
  public static extern bool ClientToScreen(IntPtr window, ref Point point);

  [DllImport("user32.dll")]
  public static extern bool IsIconic(IntPtr window);

  [DllImport("user32.dll")]
  public static extern bool ShowWindow(IntPtr window, int command);

  [DllImport("user32.dll")]
  public static extern bool PrintWindow(IntPtr window, IntPtr graphics, uint flags);
}
'@

if ([VoiceTraceWindowCapture]::IsIconic($window.MainWindowHandle)) {
  [VoiceTraceWindowCapture]::ShowWindow($window.MainWindowHandle, 9) | Out-Null
  if ([VoiceTraceWindowCapture]::IsIconic($window.MainWindowHandle)) {
    throw 'Could not restore the Voice Trace window; no screenshot was taken.'
  }
}
$bounds = New-Object VoiceTraceWindowCapture+Rect
$windowBounds = New-Object VoiceTraceWindowCapture+Rect
$origin = New-Object VoiceTraceWindowCapture+Point
if (-not [VoiceTraceWindowCapture]::GetClientRect($window.MainWindowHandle, [ref]$bounds) -or
    -not [VoiceTraceWindowCapture]::GetWindowRect($window.MainWindowHandle, [ref]$windowBounds) -or
    -not [VoiceTraceWindowCapture]::ClientToScreen($window.MainWindowHandle, [ref]$origin)) {
  throw 'Could not locate the Voice Trace client area on screen.'
}
$width = $bounds.Right - $bounds.Left
$height = $bounds.Bottom - $bounds.Top
$windowWidth = $windowBounds.Right - $windowBounds.Left
$windowHeight = $windowBounds.Bottom - $windowBounds.Top
$offsetX = $origin.X - $windowBounds.Left
$offsetY = $origin.Y - $windowBounds.Top
if ($width -le 0 -or $height -le 0 -or $offsetX -lt 0 -or $offsetY -lt 0 -or
    $offsetX + $width -gt $windowWidth -or $offsetY + $height -gt $windowHeight) {
  throw 'The Voice Trace window has invalid dimensions.'
}

New-Item -ItemType Directory -Path (Split-Path $OutputPath) -Force | Out-Null
$bitmap = New-Object System.Drawing.Bitmap($windowWidth, $windowHeight)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
try {
  $graphicsHandle = $graphics.GetHdc()
  try {
    $rendered = [VoiceTraceWindowCapture]::PrintWindow($window.MainWindowHandle, $graphicsHandle, 2)
  } finally {
    $graphics.ReleaseHdc($graphicsHandle)
  }
  if (-not $rendered) { throw 'Windows could not render the Voice Trace window.' }
  $clientArea = New-Object System.Drawing.Rectangle -ArgumentList $offsetX, $offsetY, $width, $height
  $clientBitmap = $bitmap.Clone($clientArea, $bitmap.PixelFormat)
  try {
    $clientBitmap.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $clientBitmap.Dispose()
  }
} finally {
  $graphics.Dispose()
  $bitmap.Dispose()
}
Write-Host "Voice Trace screenshot: $OutputPath"