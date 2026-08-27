param(
    [Parameter(Position = 0)]
    [ValidateSet("start", "stop", "restart", "logs", "shell", "open", "status", "adapter", "dongle", "help")]
    [string]$Action = "help",

    [Parameter(Position = 1)]
    [string]$AdapterPath = ""
)

$ProjectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WebUrl = "http://localhost:8080"
$DefaultTimezone = "Asia/Hong_Kong"
$DefaultAdapterType = "zstack"

function Show-Help {
    Write-Host ""
    Write-Host "Zigbee2MQTT Docker Helper" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Usage:"
    Write-Host "  .\\z2m.ps1 start      启动 Zigbee2MQTT + Mosquitto"
    Write-Host "  .\\z2m.ps1 stop       停止所有服务"
    Write-Host "  .\\z2m.ps1 restart    重启所有服务"
    Write-Host "  .\\z2m.ps1 logs       查看日志（实时）"
    Write-Host "  .\\z2m.ps1 shell      进入 Zigbee2MQTT 容器"
    Write-Host "  .\\z2m.ps1 open       打开 Web 页面"
    Write-Host "  .\\z2m.ps1 status     查看容器状态"
    Write-Host "  .\\z2m.ps1 adapter    选择或切换 Zigbee2MQTT 使用的 Dongle"
    Write-Host "  .\\z2m.ps1 adapter /dev/ttyUSB1"
    Write-Host "  .\\z2m.ps1 dongle     兼容别名，等同于 adapter"
    Write-Host ""
}

function Go-ProjectDir {
    Set-Location $ProjectDir
}

#
# 读取 .env 中指定键的值；文件不存在或未配置时返回空字符串。
#
function Get-EnvValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $envFile = Join-Path $ProjectDir ".env"
    if (-not (Test-Path $envFile)) {
        return ""
    }

    foreach ($line in Get-Content $envFile) {
        if ($line -match ('^\s*' + [Regex]::Escape($Name) + '\s*=\s*(.*?)\s*$')) {
            return $Matches[1].Trim()
        }
    }

    return ""
}

#
# 检测 Docker Desktop Linux 引擎中的 Zigbee 串口候选，优先返回 by-id 稳定路径。
#
function Get-DockerDesktopSerialCandidates {
    $candidates = @()

    try {
        $serialById = & wsl.exe -d docker-desktop -e sh -lc 'ls -1 /dev/serial/by-id 2>/dev/null'
        if ($LASTEXITCODE -eq 0) {
            foreach ($entry in $serialById) {
                if (-not [string]::IsNullOrWhiteSpace($entry)) {
                    $candidates += [PSCustomObject]@{
                        HostPath      = "/dev/serial/by-id/$($entry.Trim())"
                        ContainerPath = "/dev/ttyUSB0"
                        Source        = "docker-desktop:/dev/serial/by-id"
                    }
                }
            }
        }

        # by-id 是稳定路径；仅在不存在 by-id 时列出 tty，避免同一个 Dongle 显示两次。
        $ttyDevices = & wsl.exe -d docker-desktop -e sh -lc 'ls -1 /dev/ttyUSB* /dev/ttyACM* 2>/dev/null'
        if ($candidates.Count -eq 0 -and $LASTEXITCODE -eq 0) {
            foreach ($entry in $ttyDevices) {
                if (-not [string]::IsNullOrWhiteSpace($entry)) {
                    $devicePath = $entry.Trim()
                    if (-not ($candidates | Where-Object { $_.HostPath -eq $devicePath })) {
                        $candidates += [PSCustomObject]@{
                            HostPath      = $devicePath
                            ContainerPath = "/dev/ttyUSB0"
                            Source        = "docker-desktop:/dev/tty*"
                        }
                    }
                }
            }
        }
    } catch {
    }

    return $candidates
}

#
# 检测 Windows 当前串口设备，用于提示用户先做 USBIPD 挂载或手工选择。
#
function Get-WindowsSerialCandidates {
    $candidates = @()

    try {
        $ports = Get-CimInstance Win32_PnPEntity |
            Where-Object { $_.Name -match '\((COM\d+)\)' } |
            Sort-Object Name

        foreach ($port in $ports) {
            $comPort = [Regex]::Match($port.Name, '\((COM\d+)\)').Groups[1].Value
            if (-not [string]::IsNullOrWhiteSpace($comPort)) {
                $candidates += [PSCustomObject]@{
                    HostPath      = $comPort
                    ContainerPath = ""
                    Source        = "windows:$($port.Name)"
                }
            }
        }
    } catch {
    }

    return $candidates
}

#
# 根据 Dongle 标识推断 Zigbee2MQTT 的适配器类型；无法识别时返回空字符串。
#
function Get-ZigbeeAdapterType {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Identifier
    )

    $value = $Identifier.ToLowerInvariant()
    if ($value -match 'conbee|raspbee|deconz') {
        return "deconz"
    }

    if ($value -match 'efr32|mg21|mg24|ember|sonoff.*dongle.*e|dongle.*e') {
        return "ember"
    }

    if ($value -match 'cc253|cc26|cc2652|cc1352|zstack|sonoff.*dongle.*p|dongle.*p') {
        return "zstack"
    }

    return ""
}

#
# 交互式选择 Dongle 候选；仅在存在多个候选时要求用户输入编号。
#
function Select-DongleCandidate {
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Candidates
    )

    if ($Candidates.Count -eq 0) {
        return $null
    }

    if ($Candidates.Count -eq 1) {
        return $Candidates[0]
    }

    Write-Host "==> 检测到多个 Dongle 候选，请选择：" -ForegroundColor Cyan
    for ($index = 0; $index -lt $Candidates.Count; $index++) {
        $candidate = $Candidates[$index]
        Write-Host ("  [{0}] {1} -> {2} ({3})" -f ($index + 1), $candidate.HostPath, $candidate.ContainerPath, $candidate.Source)
    }

    while ($true) {
        $inputValue = Read-Host "请输入编号"
        $selectedIndex = 0
        if ([int]::TryParse($inputValue, [ref]$selectedIndex) -and $selectedIndex -ge 1 -and $selectedIndex -le $Candidates.Count) {
            return $Candidates[$selectedIndex - 1]
        }
        Write-Host "==> 输入无效，请重新输入有效编号。" -ForegroundColor Yellow
    }
}

#
# 更新 .env 中指定的键，同时保留其它配置。
#
function Set-EnvValues {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Values
    )

    $envFile = Join-Path $ProjectDir ".env"
    $lines = @()
    if (Test-Path -LiteralPath $envFile) {
        $lines = @(Get-Content -LiteralPath $envFile)
    }

    $output = @()
    $seen = @{}
    foreach ($line in $lines) {
        $replaced = $false
        foreach ($key in $Values.Keys) {
            if ($line -match "^\s*$([Regex]::Escape($key))\s*=") {
                $output += "$key=$($Values[$key])"
                $seen[$key] = $true
                $replaced = $true
                break
            }
        }
        if (-not $replaced) {
            $output += $line
        }
    }

    foreach ($key in $Values.Keys) {
        if (-not $seen.ContainsKey($key)) {
            $output += "$key=$($Values[$key])"
        }
    }

    Set-Content -LiteralPath $envFile -Value $output -Encoding ascii
}

# 选择/切换 Zigbee2MQTT 使用的 Dongle，并重新创建容器使设备映射生效。
#
function Configure-Adapter {
    param(
        [string]$RequestedPath = ""
    )

    Go-ProjectDir

    $selectedDongle = $null
    if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
        if ($RequestedPath -notmatch '^/dev/(ttyUSB|ttyACM)\d+$' -and $RequestedPath -notmatch '^/dev/serial/by-id/[^/]+$') {
            Write-Host "==> 不支持的设备路径：$RequestedPath" -ForegroundColor Red
            Write-Host "==> 示例：/dev/ttyUSB1 或 /dev/serial/by-id/usb-..." -ForegroundColor Yellow
            return
        }

        & wsl.exe -d docker-desktop -e sh -lc "test -e '$RequestedPath'"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "==> Docker Desktop Linux 引擎中不存在设备：$RequestedPath" -ForegroundColor Red
            return
        }

        $selectedDongle = [PSCustomObject]@{
            HostPath      = $RequestedPath
            ContainerPath = "/dev/ttyUSB0"
            Source        = "命令行指定"
        }
    } else {
        $detectedCandidates = Get-DockerDesktopSerialCandidates
        if ($detectedCandidates.Count -gt 0) {
            $selectedDongle = Select-DongleCandidate -Candidates $detectedCandidates
        }
    }

    if ($null -eq $selectedDongle) {
        Write-Host "==> 未在 Docker Desktop Linux 引擎中检测到 Zigbee 串口。" -ForegroundColor Yellow
        Write-Host "==> 这通常表示 USBIPD 尚未附加到 WSL / Docker Desktop。" -ForegroundColor Yellow

        $windowsCandidates = Get-WindowsSerialCandidates
        if ($windowsCandidates.Count -gt 0) {
            Write-Host "==> 当前 Windows 可见串口如下，仅供核对：" -ForegroundColor Cyan
            foreach ($candidate in $windowsCandidates) {
                Write-Host ("  - {0}" -f $candidate.Source)
            }
        }

        Write-Host '==> 请先参考 docs/USBIPD使用指南.md 接入 dongle' -ForegroundColor Cyan
        Write-Host '==> 完成后重新运行：.\z2m.ps1 adapter' -ForegroundColor Cyan
        return
    }

    if ($null -eq $selectedDongle) {
        Write-Host "==> 未选择有效 Dongle，操作已取消。" -ForegroundColor Yellow
        return
    }

    $existingTimezone = Get-EnvValue -Name "TZ"
    $existingAdapterType = Get-EnvValue -Name "ZIGBEE_ADAPTER_TYPE"
    $timezone = $existingTimezone
    $adapterType = Get-ZigbeeAdapterType -Identifier $selectedDongle.HostPath
    if ([string]::IsNullOrWhiteSpace($adapterType)) {
        $adapterType = Get-ZigbeeAdapterType -Identifier $selectedDongle.Source
    }
    if ([string]::IsNullOrWhiteSpace($adapterType)) {
        $adapterType = $existingAdapterType
    }

    if ([string]::IsNullOrWhiteSpace($timezone)) {
        $timezone = $DefaultTimezone
    }
    if ([string]::IsNullOrWhiteSpace($adapterType)) {
        $adapterType = $DefaultAdapterType
    }

    Set-EnvValues -Values @{
        TZ = $timezone
        ZIGBEE_ADAPTER_HOST = $selectedDongle.HostPath
        ZIGBEE_ADAPTER = "/dev/ttyUSB0"
        ZIGBEE_ADAPTER_TYPE = $adapterType
    }

    Write-Host "==> 已将 Zigbee2MQTT 切换到：$($selectedDongle.HostPath)" -ForegroundColor Green
    Write-Host "==> 容器内设备路径：/dev/ttyUSB0" -ForegroundColor Green
    Write-Host "==> 适配器类型：$adapterType" -ForegroundColor Green
    Write-Host ""
    Write-Host "==> 正在重新创建 Zigbee2MQTT 容器以应用设备映射..." -ForegroundColor Cyan
    docker compose up -d --force-recreate zigbee2mqtt
    if ($LASTEXITCODE -eq 0) {
        Write-Host "==> 切换完成，最近日志如下：" -ForegroundColor Green
        docker compose logs --tail=20 zigbee2mqtt
    }
}

#
# 检查当前串口配置是否满足 Docker 启动条件，避免直接触发底层设备映射错误。
#
function Test-ZigbeeAdapterConfig {
    Go-ProjectDir

    $envFile = Join-Path $ProjectDir ".env"
    if (-not (Test-Path $envFile)) {
        Write-Host "==> 缺少 .env，请先执行 .\\z2m.ps1 adapter 生成串口配置。" -ForegroundColor Yellow
        return $false
    }

    $adapterHost = Get-EnvValue -Name "ZIGBEE_ADAPTER_HOST"
    $adapterLeaf = Split-Path -Leaf $adapterHost
    $dockerDesktopSerialList = ""

    if ([string]::IsNullOrWhiteSpace($adapterHost)) {
        Write-Host "==> .env 中未配置 ZIGBEE_ADAPTER_HOST，请先执行 .\\z2m.ps1 adapter。" -ForegroundColor Yellow
        return $false
    }

    if ($adapterHost.StartsWith("/dev/") -and -not (Test-Path -LiteralPath $adapterHost)) {
        $dockerDesktopPathExists = $false
        try {
            & wsl.exe -d docker-desktop -e sh -lc "test -e '$adapterHost'"
            if ($LASTEXITCODE -eq 0) {
                $dockerDesktopPathExists = $true
            }

            $dockerDesktopSerialList = (& wsl.exe -d docker-desktop -e sh -lc 'ls -1 /dev/serial/by-id 2>/dev/null') -join [Environment]::NewLine
        } catch {
        }

        if ($dockerDesktopPathExists -or ($adapterHost.StartsWith("/dev/serial/by-id/") -and $dockerDesktopSerialList -match [Regex]::Escape($adapterLeaf))) {
            Write-Host "==> 检测到 Zigbee 串口已在 Docker Desktop Linux 引擎中可见，继续启动..." -ForegroundColor Cyan
            return $true
        }

        Write-Host "==> Zigbee 串口设备不存在：$adapterHost" -ForegroundColor Red
        Write-Host "==> 当前是在 Windows PowerShell 中启动，但配置的是 Linux 设备路径。" -ForegroundColor Yellow
        if (-not [string]::IsNullOrWhiteSpace($dockerDesktopSerialList)) {
            Write-Host "==> Docker Desktop Linux 引擎中当前可见的串口设备如下，请核对 .env 配置：" -ForegroundColor Yellow
            Write-Host $dockerDesktopSerialList
        }
        Write-Host "==> 请先确认该设备是否已出现在 Docker Desktop 的 /dev/serial/by-id 列表中。" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "建议检查：" -ForegroundColor Cyan
        Write-Host '  1. PowerShell 执行：usbipd list'
        Write-Host '  2. PowerShell 执行：wsl -d docker-desktop -e sh -lc "ls /dev/serial/by-id /dev/ttyUSB* /dev/ttyACM* 2>/dev/null"'
        Write-Host '  3. 如果能看到同名 by-id 设备，说明可以直接启动；若 by-id 变化，请更新 .env 里的 ZIGBEE_ADAPTER_HOST'
        return $false
    }

    return $true
}

function Start-Z2M {
    Go-ProjectDir
    if (-not (Test-ZigbeeAdapterConfig)) {
        return
    }
    Write-Host "==> 启动 Zigbee2MQTT + Mosquitto..." -ForegroundColor Green
    docker compose up -d
}

function Stop-Z2M {
    Go-ProjectDir
    Write-Host "==> 停止 Zigbee2MQTT + Mosquitto..." -ForegroundColor Yellow
    docker compose down
}

function Restart-Z2M {
    Go-ProjectDir
    Write-Host "==> 重启 Zigbee2MQTT + Mosquitto..." -ForegroundColor Yellow
    docker compose restart
}

function Show-Logs {
    Go-ProjectDir
    Write-Host "==> 查看日志（Ctrl+C 退出）" -ForegroundColor Cyan
    docker compose logs -f
}

function Enter-Shell {
    Go-ProjectDir
    Write-Host "==> 进入 Zigbee2MQTT 容器" -ForegroundColor Cyan
    docker compose exec zigbee2mqtt sh
}

function Open-Web {
    Go-ProjectDir
    Write-Host "==> 打开 Zigbee2MQTT Web 页面" -ForegroundColor Cyan
    try {
        curl.exe -I -sS --max-time 2 $WebUrl | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Frontend not ready"
        }
        Start-Process $WebUrl
        return
    } catch {
        Write-Host "==> Web 前端暂时未就绪，先检查 Zigbee2MQTT 日志：" -ForegroundColor Yellow
        docker compose ps
        Write-Host ""
        docker compose logs --tail=30 zigbee2mqtt
    }
}

function Show-Status {
    Go-ProjectDir
    docker compose ps
}

switch ($Action) {
    "start"   { Start-Z2M }
    "stop"    { Stop-Z2M }
    "restart" { Restart-Z2M }
    "logs"    { Show-Logs }
    "shell"   { Enter-Shell }
    "open"    { Open-Web }
    "status"  { Show-Status }
    "adapter" { Configure-Adapter -RequestedPath $AdapterPath }
    "dongle"  { Configure-Adapter -RequestedPath $AdapterPath }
    "help"    { Show-Help }
    default   { Show-Help }
}
