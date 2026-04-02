# USBIPD 使用指南

适用于 Windows + WSL2 场景，把 Zigbee USB Dongle 透传到 Linux 环境后再交给 Docker 中的 Zigbee2MQTT 使用。

## 1. 查看 USB 设备

在 Windows PowerShell 中执行：

```powershell
usbipd list
```

记下 Zigbee Dongle 对应的 `BUSID`。

## 2. 常用命令说明

### 查看所有 USB 设备

```powershell
usbipd list
```

作用：显示当前连接到电脑的 USB 设备列表，包括已共享和未共享的设备。

### 首次绑定设备

```powershell
usbipd bind --busid <BUSID>
```

作用：允许该设备被共享给 WSL2。首次使用时需要管理员权限。

### 挂载到 WSL2

```powershell
usbipd attach --wsl --busid <BUSID>
```

作用：把设备连接到 WSL2，供 Linux 环境使用。

### 分离设备

```powershell
usbipd detach --busid <BUSID>
```

作用：断开 WSL 与设备的连接，设备回到 Windows。

### 解除绑定

```powershell
usbipd unbind --busid <BUSID>
```

作用：取消设备的共享权限。

## 3. 首次绑定设备

管理员 PowerShell：

```powershell
usbipd bind --busid <BUSID>
```

## 4. 挂载到 WSL2

普通 PowerShell：

```powershell
usbipd attach --wsl --busid <BUSID>
```

如果电脑重启、设备重插或 WSL 重启，通常需要重新执行一次 `attach`。

## 5. 在 WSL 中确认串口

进入 WSL 或 Linux 终端执行：

```bash
ls /dev/ttyUSB* /dev/ttyACM* 2>/dev/null
ls /dev/serial/by-id 2>/dev/null
```

如果能看到设备，说明透传成功。

## 6. 确认 Docker Desktop 中的串口

如果你是在 Windows PowerShell 中通过 `.\z2m.ps1 start` 启动本项目，推荐直接检查 Docker Desktop Linux 引擎里能看到的设备：

```powershell
wsl -d docker-desktop -e sh -lc "ls -l /dev/serial/by-id 2>/dev/null; echo '---'; ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null"
```

输出示例：

```text
usb-SONOFF_SONOFF_Dongle_Plus_MG24_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx-if00-port0 -> ../../ttyUSB0
---
/dev/ttyUSB0
```

如果能看到设备，说明 Docker Desktop 这条启动链路已经可以使用该 Dongle。

注意：

- 对当前项目的 Windows 启动方式来说，优先以 `docker-desktop` 中看到的设备为准
- 若在 Windows PowerShell 里直接运行 `.\z2m.ps1 start`，但 `.env` 仍配置为旧的 `/dev/serial/by-id/...`，Docker 可能会报 `no such file or directory`

## 7. 更新项目配置

建议先复制环境变量模板：

```bash
cp .env.example .env
```

先根据 `docker-desktop` 中看到的结果，更新 `.env` 中的 `ZIGBEE_ADAPTER_HOST`，例如：

```dotenv
ZIGBEE_ADAPTER_HOST=/dev/serial/by-id/usb-SONOFF_SONOFF_Dongle_Plus_MG24_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx-if00-port0
```

再确认 `.env` 中容器内部串口路径和适配器类型，例如：

```dotenv
ZIGBEE_ADAPTER=/dev/ttyUSB0
ZIGBEE_ADAPTER_TYPE=ember
```

说明：

- `ZIGBEE_ADAPTER_HOST` 是宿主机映射进容器的真实 Linux 设备路径
- `ZIGBEE_ADAPTER` 是容器内给 Zigbee2MQTT 使用的路径，通常保留 `/dev/ttyUSB0`
- 更换 Dongle 后，通常只需要更新 `ZIGBEE_ADAPTER_HOST`
- 现在可以直接运行 `.\z2m.ps1 dongle`，脚本会优先自动识别 `ZIGBEE_ADAPTER_HOST` 和 `ZIGBEE_ADAPTER_TYPE`
- 如果自动识别失败，脚本会提示你先参考本文完成 USBIPD 接入，再重新运行 `dongle`

常见适配器类型：

- `zstack`：多数 TI 系列协调器
- `ember`：多数 EFR32 系列协调器
- `deconz`：ConBee 系列

如果你同时修改了 `.env`，建议也同步更新 `data/configuration.yaml`，这样前后更一致。

## 8. 常见问题

**Q: 每次重启都要重新操作吗？**
- `bind` 一般只需要做一次
- `attach` 通常每次 WSL 重启、设备重插后都要重新执行

**Q: 提示权限不够怎么办？**
- `bind` 需要管理员权限，右键 PowerShell 选择“以管理员身份运行”

**Q: WSL 中看不到设备？**
- 先执行 `usbipd attach --wsl --busid <BUSID>`
- 再在 WSL 中用 `dmesg | tail` 查看识别情况

**Q: 设备一直显示未共享？**
- 先执行 `usbipd bind --busid <BUSID>`
- 再执行 `usbipd attach --wsl --busid <BUSID>`

**Q: 如何自动附加设备？**
- 可以通过 Windows 计划任务或启动脚本自动执行 `usbipd attach`

## 9. 自动化脚本示例

### PowerShell 自动附加脚本

创建文件 `attach-usb.ps1`：

```powershell
# 自动附加 USB 设备到 WSL
$BUSID = "1-4"  # 修改为你的设备 BUSID

Write-Host "正在附加设备 $BUSID 到 WSL..."
usbipd attach --wsl --busid $BUSID

if ($LASTEXITCODE -eq 0) {
    Write-Host "设备附加成功！" -ForegroundColor Green
} else {
    Write-Host "设备附加失败，请检查设备是否已绑定或被占用。" -ForegroundColor Red
}
```

运行脚本：

```powershell
.\attach-usb.ps1
```

## 10. 快速参考

| 操作 | 命令 | 权限 | 频率 |
|------|------|------|------|
| 查看设备 | `usbipd list` | 普通 | 随时 |
| 绑定设备 | `usbipd bind --busid X-X` | 管理员 | 仅一次 |
| 连接到 WSL | `usbipd attach --wsl --busid X-X` | 普通 | 每次重启后 |
| 断开连接 | `usbipd detach --busid X-X` | 普通 | 需要时 |
| 解除绑定 | `usbipd unbind --busid X-X` | 管理员 | 需要时 |

## 11. 故障排除

### 问题：attach 后 WSL 中找不到设备
**解决方案**：
1. 检查 WSL 内核是否支持 USB：`uname -r`
2. 更新 WSL：`wsl --update`
3. 重启 WSL：`wsl --shutdown`，然后重新打开

### 问题：提示 "Access is denied"
**解决方案**：
- 以管理员身份运行 PowerShell
- 检查是否安装了 USBIPD 服务

### 问题：设备被占用
**解决方案**：
- 先关闭占用该设备的程序
- 或者在设备管理器中禁用该设备后再重新 attach
