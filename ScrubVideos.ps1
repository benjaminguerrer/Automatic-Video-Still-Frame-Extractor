param([string]$Root)

$ErrorActionPreference = 'Stop'
$LaunchDirectory = (Get-Location).Path
$ScriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$FFmpeg = Join-Path $ScriptDirectory 'ffmpeg.exe'
$FFprobe = Join-Path $ScriptDirectory 'ffprobe.exe'
$OutputDirectory = Join-Path $LaunchDirectory 'extracted_frames'

$Errors = [System.Collections.Generic.List[object]]::new()
$Processed = [System.Collections.Generic.List[string]]::new()
$Skipped = [System.Collections.Generic.List[string]]::new()
$Unprocessed = [System.Collections.Generic.List[string]]::new()
$Incomplete = [System.Collections.Generic.List[object]]::new()
$Complete = [System.Collections.Generic.List[string]]::new()
$ExitCode = 0
$RunStatus = 'Running'
$Timer = [System.Diagnostics.Stopwatch]::StartNew()

function Show-RunningErrorCounts {
    $ErrorFileCountNow = @(
        $Errors |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_.File) } |
            Select-Object -ExpandProperty File -Unique
    ).Count

    $MajorErrorFileCountNow = @(
        $Errors |
            Where-Object {
                $_.Type -eq 'Corrupt NAL data' -and
                -not [string]::IsNullOrWhiteSpace($_.File)
            } |
            Select-Object -ExpandProperty File -Unique
    ).Count
    if ($ErrorFileCountNow -eq 0) {
        Write-Host "No previous errors." -ForegroundColor Green
    } else {
        Write-Host "File(s) with errors: $ErrorFileCountNow file(s); $MajorErrorFileCountNow with major errors." -ForegroundColor Red
    }
}

$LogStamp = Get-Date -Format 'yyyy-MM-dd-HH-mm-ss'
$LogsDirectory = Join-Path $LaunchDirectory 'logs'
	if (-not (Test-Path -LiteralPath $LogsDirectory)) {
		New-Item -ItemType Directory -Path $LogsDirectory | Out-Null
	}
$LogPath = Join-Path $LogsDirectory "scrublog-$LogStamp.txt"
$Suffix = 1
while (Test-Path -LiteralPath $LogPath) {
    $LogPath = Join-Path $LogsDirectory "scrublog-$LogStamp-$Suffix.txt"
    $Suffix++
}

try {
    if (-not (Test-Path -LiteralPath $FFmpeg -PathType Leaf)) {
        throw "Could not find ffmpeg.exe beside the script: $FFmpeg"
    }
    if (-not (Test-Path -LiteralPath $FFprobe -PathType Leaf)) {
        throw "Could not find ffprobe.exe beside the script: $FFprobe"
    }

    $HwAccelArgs = @()

Write-Host
Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
Write-Host '               VIDEO FRAME SAMPLER                 ' -ForegroundColor Cyan
Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
Write-Host
Write-Host 'Recursively samples frames from video files'
Write-Host 'and saves them for easy review.' -ForegroundColor Gray
Write-Host
Write-Host "Output: $OutputDirectory" -ForegroundColor Gray
Write-Host
Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
Write-Host '                  SCRIPT SETTINGS                   ' -ForegroundColor Cyan
Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
Write-Host
$EnableAnswer = Read-Host 'Enable hardware acceleration? (Y/N)'
if ($EnableAnswer -match '^(?i)y(es)?$') {
    $HwAccelOutput = @(& $FFmpeg -hide_banner -hwaccels 2>&1)
    $HwAccelOptions = @(
        $HwAccelOutput |
            ForEach-Object { ($_ -as [string]).Trim() } |
            Where-Object { $_ -and $_ -notmatch '^Hardware acceleration methods:' }
    )

    if ($HwAccelOptions.Count -eq 0) {
            Write-Host 'No hardware acceleration methods were reported.' -ForegroundColor Yellow
        } else {
            Write-Host
            Write-Host 'Available hardware acceleration methods:'
            for ($OptionIndex = 0; $OptionIndex -lt $HwAccelOptions.Count; $OptionIndex++) {
                Write-Host "$($OptionIndex + 1). $($HwAccelOptions[$OptionIndex])"
            }
            Write-Host

            do {
                $Selection = Read-Host 'Select a hardware acceleration method by number'
                [int]$SelectedIndex = 0
                $ValidSelection = [int]::TryParse($Selection, [ref]$SelectedIndex)
            } while (-not $ValidSelection -or
                    $SelectedIndex -lt 1 -or
                    $SelectedIndex -gt $HwAccelOptions.Count)

            $SelectedHwAccel = $HwAccelOptions[$SelectedIndex - 1]
            $HwAccelArgs = @('-hwaccel', $SelectedHwAccel)
            Write-Host
            Write-Host "Hardware acceleration enabled: $SelectedHwAccel"  -ForegroundColor Green
            Write-Host
        }
    }

if (-not $Root) {
        $Root = Read-Host 'Folder path (wildcards accepted)'
    }
    Write-Host
    if ($Root -match '[*?]') {
        $ScanRoots = @(
            Get-ChildItem -Path $Root -Directory -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        )
        $Folders = @(
            foreach ($ScanRoot in $ScanRoots) {
                Get-Item -LiteralPath $ScanRoot
                Get-ChildItem -LiteralPath $ScanRoot -Directory -Recurse -ErrorAction SilentlyContinue
            }
        ) | Sort-Object -Property FullName -Unique

        $FolderCount = $Folders.Count
        if ($FolderCount -gt 0) {
            Write-Host "Found $FolderCount folder(s) to scan."  -ForegroundColor Green
            Write-Host
        }

        if ($ScanRoots.Count -eq 0) {
            throw "No folders matched: $Root"
        }
    } else {
        if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
            throw "Folder not found: $Root"
        }
        $Root = (Resolve-Path -LiteralPath $Root).Path
        $ScanRoots = @($Root)
    }
    $FrameInput = Read-Host 'Frames to extract per movie (default is 25)'
	[int]$FrameCount = 0

	if ([string]::IsNullOrWhiteSpace($FrameInput)) {
		$FrameCount = 25
	} else {
		[int]$ParsedFrameCount = 0
		if (-not [int]::TryParse($FrameInput, [ref]$ParsedFrameCount) -or $ParsedFrameCount -lt 1) {
			throw 'Enter a positive whole number of frames.'
		}
		$FrameCount = $ParsedFrameCount
	}
    Write-Host
    $SkipAnswer = Read-Host 'Skip a movie if its output folder already contains JPG files? (Y/N)'
    $SkipExisting = $SkipAnswer -match '^(?i)y(es)?$'

    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
    }

    $Extensions = @('.mp4', '.avi', '.mkv', '.mov', '.webm', '.flv', '.wmv', '.ts', '.m2ts', '.rm', '.rmvb')
    $ScanErrors = @()
    $AllFiles = foreach ($ScanRoot in $ScanRoots) {
        Get-ChildItem -LiteralPath $ScanRoot -File -Recurse `
            -ErrorAction SilentlyContinue -ErrorVariable +ScanErrors
    }

    $Videos = @(
        $AllFiles |
            Where-Object { $Extensions -contains $_.Extension.ToLowerInvariant() } |
            Sort-Object FullName -Unique
    )

    foreach ($ScanError in $ScanErrors) {
        $Errors.Add([pscustomobject]@{
            Type = 'Folder scan error'
            File = [string]$ScanError.TargetObject
            Detail = $ScanError.Exception.Message
        })
    }

    $Total = $Videos.Count


    for ($FileIndex = 0; $FileIndex -lt $Total; $FileIndex++) {
        $Video = $Videos[$FileIndex]
        $SafeFolderName = $Video.BaseName.TrimEnd([char[]]@(' ', '.'))
        if ([string]::IsNullOrWhiteSpace($SafeFolderName)) {
            $SafeFolderName = '_unnamed_video'
        }
        $OutputFolder = Join-Path $OutputDirectory $SafeFolderName
        $Extracted = 0
        $NalError = $false

        Clear-Host
        Write-Host
        Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host '                  RUNNING SCRIPT                    ' -ForegroundColor Cyan
        Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host
        Write-Host "Found $Total video file(s)."
        Write-Host
        Write-Host "Skipped: $($Skipped.Count)"
        Write-Host
        Show-RunningErrorCounts
        Write-Host
        Write-Host "Ctrl + C to abort" -ForegroundColor Yellow
        Write-Host "`nFile [$($FileIndex + 1)/$Total]: $($Video.FullName)"
        Write-Host
        

        

        try {
            if (Test-Path -LiteralPath $OutputFolder -PathType Container) {
                if ($SkipExisting) {
                    $ExistingJpg = Get-ChildItem -LiteralPath $OutputFolder -File -Filter '*.jpg' `
                        -ErrorAction SilentlyContinue |
                        Select-Object -First 1

                    if ($null -ne $ExistingJpg) {
                        Write-Host "Skipping; JPG frames already exist: $OutputFolder"
                        $Skipped.Add($Video.FullName)
                        continue
                    }
                }
            } else {
                New-Item -ItemType Directory -Path $OutputFolder | Out-Null
            }
            $ProbeOutput = @(& $FFprobe -v error -show_entries format=duration `
                -of default=noprint_wrappers=1:nokey=1 $Video.FullName 2>&1)
            $ProbeExit = $LASTEXITCODE
            $DurationText = (($ProbeOutput | ForEach-Object { "$_" }) -join '').Trim()
            $Duration = 0.0

            if ($ProbeExit -ne 0 -or
                -not [double]::TryParse(
                    $DurationText,
                    [Globalization.NumberStyles]::Float,
                    [Globalization.CultureInfo]::InvariantCulture,
                    [ref]$Duration
                ) -or $Duration -le 0) {
                $Detail = (($ProbeOutput | ForEach-Object { "$_" }) -join ' ').Trim()
                if (-not $Detail) { $Detail = 'Could not read a valid video duration.' }
                $Errors.Add([pscustomobject]@{
                    Type = 'ffprobe/duration error'
                    File = $Video.FullName
                    Detail = $Detail
                })
                $Unprocessed.Add($Video.FullName)
                Write-Host 'Could not read video duration; skipping.'
                continue
            }

            $NamePrefix = "$($Video.BaseName)_"
            Get-ChildItem -LiteralPath $OutputFolder -File -Filter "$NamePrefix*.jpg" -ErrorAction SilentlyContinue |
                Remove-Item -Force

            for ($Sample = 0; $Sample -lt $FrameCount; $Sample++) {
                if ($FrameCount -eq 1) {
                    $SampleTime = $Duration / 2
                } else {
                    $SampleTime = ([Math]::Max(0, $Duration - 0.5)) * $Sample / ($FrameCount - 1)
                }

                $Index = $Sample + 1
                $IndexText = '{0:D3}' -f $Index
                $TimeText = $SampleTime.ToString('F3', [Globalization.CultureInfo]::InvariantCulture)
                $ImagePath = Join-Path $OutputFolder "$($Video.BaseName)_$IndexText.jpg"

                Write-Host -NoNewline 'Processing frame '
                Write-Host -NoNewline "[$Index/$FrameCount]" -ForegroundColor Green
                Write-Host " at $TimeText seconds" -NoNewline

                $PreviousErrorActionPreference = $ErrorActionPreference
				try {
					$ErrorActionPreference = 'Continue'
					$FFmpegOutput = @(& $FFmpeg -y -hide_banner -loglevel warning `
						@HwAccelArgs -ss $TimeText -i $Video.FullName -frames:v 1 $ImagePath 2>&1 |
						ForEach-Object { "$_" })
					$FFmpegExit = $LASTEXITCODE
				} finally {
					$ErrorActionPreference = $PreviousErrorActionPreference
				}

				$HasNalError = ($FFmpegOutput -match 'Invalid NAL unit size|Error splitting the input into NAL units').Count -gt 0

				if ($HasNalError) {
					if (Test-Path -LiteralPath $ImagePath) {
						Remove-Item -LiteralPath $ImagePath -Force
					}
					$NalError = $true
					$Errors.Add([pscustomobject]@{
						Type = 'Corrupt NAL data'
						File = $Video.FullName
						Detail = 'Incomplete video data. Extracted only available frames.'
					})
                    Write-Host
					Write-Host 'Corrupt NAL data detected; skipping remaining samples for this movie.' -ForegroundColor Red
					break
				}

				if ($FFmpegExit -ne 0 -or
					-not (Test-Path -LiteralPath $ImagePath -PathType Leaf) -or
					(Get-Item -LiteralPath $ImagePath).Length -eq 0) {
                        if (Test-Path -LiteralPath $ImagePath) {
                            Remove-Item -LiteralPath $ImagePath -Force
                        }
                        $Detail = ($FFmpegOutput -join ' ').Trim()
                        if (-not $Detail) { $Detail = "FFmpeg exit code: $FFmpegExit" }
                        $Errors.Add([pscustomobject]@{
                            Type = 'Frame extraction error'
                            File = $Video.FullName
                            Detail = "Sample $Index at $TimeText sec: $Detail"
                        })
                    Write-Host -NoNewline " [Error]" -ForegroundColor Red
                    Write-Host
					continue
				}
                Write-Host
				$Extracted++
            }

            if ($Extracted -gt 0) {
                $Processed.Add($Video.FullName)
                if ($Extracted -lt $FrameCount) {
                    $Incomplete.Add([pscustomobject]@{
                        File = $Video.FullName
                        Extracted = $Extracted
                        Requested = $FrameCount
                        NAL = $NalError
                    })
                } else {
                    $Complete.Add($Video.FullName)
                }
            } else {
                $Unprocessed.Add($Video.FullName)
            }
        } catch {
            $Errors.Add([pscustomobject]@{
                Type = 'Processing error'
                File = $Video.FullName
                Detail = $_.Exception.Message
            })
            if (-not $Unprocessed.Contains($Video.FullName)) {
                $Unprocessed.Add($Video.FullName)
            }
            Write-Host "Could not process this file: $($_.Exception.Message)"
        }
    }
    $RunStatus = 'Completed'
} catch {
    $RunStatus = 'Failed'
    $ExitCode = 1
    $Errors.Add([pscustomobject]@{
        Type = 'Script/setup error'
        File = 'None'
        Detail = $_.Exception.Message
    })
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host
    Write-Host 'Press any key to continue...' -NoNewline
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
    Write-Host
} finally {
    $Timer.Stop()
    $Elapsed = $Timer.Elapsed
    $ElapsedText = '{0:00}:{1:00}:{2:00}' -f [int]$Elapsed.TotalHours, $Elapsed.Minutes, $Elapsed.Seconds
    $TotalFiles = if ($Videos) { $Videos.Count } else { 0 }
    if ($RunStatus -eq 'Running') {
    $RunStatus = 'Interrupted or stopped before completion'
}
    $Report = [System.Collections.Generic.List[string]]::new()
    $Report.Add('Video frame extraction scrub log')
    $Report.Add("Created: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    $Report.Add("Scan folder: $Root")
    $Report.Add("Output folder: $OutputDirectory")
    $Report.Add("Requested frames per video: $FrameCount")
    $Report.Add('')
    $Report.Add("[$($Processed.Count)/$TotalFiles] files processed (at least one frame extracted)")
    $Report.Add("Run status: $RunStatus")
    $Report.Add("Fully reached requested frame count: $($Complete.Count)")
    $Report.Add("Could not reach requested frame count: $($Incomplete.Count)")
    $Report.Add("Skipped due to existing output folder: $($Skipped.Count)")
    $Report.Add("Could not be processed at all (zero frames): $($Unprocessed.Count)")
    $Report.Add("Total runtime: $ElapsedText")
    $Report.Add('')

    $Report.Add('Files skipped:')
    if ($Skipped.Count) { foreach ($Item in $Skipped) { $Report.Add("  $Item") } }
    else { $Report.Add('  None') }

    $Report.Add('')
    $Report.Add('Files that could not be processed at all:')
    if ($Unprocessed.Count) { foreach ($Item in $Unprocessed) { $Report.Add("  $Item") } }
    else { $Report.Add('  None') }

    $Report.Add('')
    $Report.Add('Files with fewer frames than requested:')
    if ($Incomplete.Count) {
        foreach ($Item in $Incomplete) {
            $Reason = if ($Item.NAL) { ' (NAL error stopped further samples)' } else { '' }
            $Report.Add("  $($Item.File) - $($Item.Extracted)/$($Item.Requested)$Reason")
        }
    } else { $Report.Add('  None') }

    $Report.Add('')
    $Report.Add('Error types and affected files:')
    if ($Errors.Count) {
        foreach ($Group in ($Errors | Group-Object Type)) {
            $Report.Add('')
            $Report.Add("  $($Group.Name):")
            foreach ($Item in $Group.Group) {
                $Report.Add("    File: $($Item.File)")
                if ($Item.Detail) { $Report.Add("    Details: $($Item.Detail)") }
                $Report.Add('')
            }
            $Report.Add('')
        }
    } else { $Report.Add('  None') }

    try {
        $Report | Set-Content -LiteralPath $LogPath -Encoding UTF8
        $FilesWithErrors = @(
			$Errors |
				Where-Object { -not [string]::IsNullOrWhiteSpace($_.File) } |
				Select-Object -ExpandProperty File -Unique
		).Count

		$FilesWithMajorErrors = @(
			$Errors |
				Where-Object { $_.Type -eq 'Corrupt NAL data' -and -not [string]::IsNullOrWhiteSpace($_.File) } |
				Select-Object -ExpandProperty File -Unique
		).Count
        Clear-Host
        Write-Host
        Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host '                       RESULTS                      ' -ForegroundColor Cyan
        Write-Host '+--------------------------------------------------+' -ForegroundColor DarkCyan
        Write-Host
        if ($RunStatus -eq 'Interrupted or stopped before completion') {
            Write-Host "$RunStatus"  -ForegroundColor Red
        } else {
            Write-Host "$RunStatus"  -ForegroundColor Green
        }
        Write-Host
		Write-Host "[$($Processed.Count)/$TotalFiles] file(s) processed; $($Skipped.Count) skipped; $FilesWithErrors file(s) with errors; $FilesWithMajorErrors major error(s); runtime $ElapsedText."
        Write-Host
        Write-Host "Log written to: $LogPath" -ForegroundColor Yellow
        Write-Host
    } catch {
        Write-Host "Could not write the log file: $($_.Exception.Message)" -ForegroundColor Red
        $ExitCode = 1
    }
}

exit $ExitCode