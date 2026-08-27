# Zigbee2MQTT Docker 部署

基于 Docker 的 Zigbee2MQTT 部署方案，参考 `home-assistant` 项目的轻量结构整理，默认包含：

- `Zigbee2MQTT`
- `Mosquitto MQTT Broker`
- Windows PowerShell / Linux 管理脚本
- WSL2 / USBIPD 使用说明

按照本项目完成部署后，你将得到一套可以独立运行的本地 Zigbee2MQTT 环境，适合配合单独的 Home Assistant 项目使用。

## 项目结构

```text
z2m/
├── .env.example                # 环境变量模板
├── .gitattributes
├── .gitignore
├── docker-compose.yml          # Docker 服务配置
├── install_docker.sh           # Docker 一键安装脚本（Ubuntu/WSL2）
├── z2m.sh                      # Linux/WSL 管理脚本
├── z2m.ps1                     # Windows PowerShell 管理脚本
├── data/
│   ├── configuration.yaml      # Zigbee2MQTT 主配置
│   ├── external_converters/    # 自定义 z2m 设备脚本目录（*.js / *.mjs）
│   └── log/
├── mosquitto/
│   ├── config/
│   │   └── mosquitto.conf      # MQTT Broker 配置
│   ├── data/
│   └── log/
└── docs/
    ├── HomeAssistant接入指南.md
    └── USBIPD使用指南.md
```

## 前置要求

- Docker & Docker Compose
- Windows 环境建议使用 WSL2
- Windows 直通 USB 时需要 `USBIPD-WIN`
- Zigbee USB Dongle 一只

## 快速开始

### 1. 准备环境变量

Linux / WSL2：

```bash
cp .env.example .env
```

Windows PowerShell：

```powershell
Copy-Item .env.example .env
```

Windows PowerShell 也可以直接用脚本自动识别 Dongle 并生成 `.env`：

```powershell
.\z2m.ps1 adapter
```

默认内容如下：

```dotenv
TZ=Asia/Hong_Kong
ZIGBEE_ADAPTER_HOST=/dev/serial/by-id/your-adapter
ZIGBEE_ADAPTER=/dev/ttyUSB0
ZIGBEE_ADAPTER_TYPE=zstack
```

其中：

- `ZIGBEE_ADAPTER_HOST`：宿主机上的真实设备路径，建议使用官方推荐的 `/dev/serial/by-id/...`
- `ZIGBEE_ADAPTER`：容器内给 Zigbee2MQTT 使用的设备路径，通常保留 `/dev/ttyUSB0`

如果你的设备不是 `zstack`，请改成对应适配器类型，例如 `ember`。

### 2. 安装 Docker

Ubuntu / WSL2：

```bash
chmod +x install_docker.sh
./install_docker.sh
```

Windows：

安装 Docker Desktop，并启用 **Use WSL 2 based engine**。

### 3. 连接 Zigbee USB 设备

Windows 用户可参考 `docs/USBIPD使用指南.md` 完成 USB 透传。

透传完成后，在 WSL 中确认设备路径，例如：

```bash
ls /dev/ttyUSB*
```

串口和适配器类型由 `adapter` 命令写入 `.env`，不需要反复修改 `data/configuration.yaml`。

建议优先填写 `.env` 里的 `ZIGBEE_ADAPTER_HOST=/dev/serial/by-id/...`，避免 USB 设备重连后 `/dev/ttyUSB0` 编号变化。

如果你是在 Windows PowerShell 中使用管理脚本，推荐直接执行：

```powershell
.\z2m.ps1 adapter
```

该命令会：

- 优先从 Docker Desktop Linux 引擎中识别 `/dev/serial/by-id` 和 `/dev/ttyUSB*` `/dev/ttyACM*`
- 自动生成 `.env`
- 根据 Dongle 标识尽量推断 `ZIGBEE_ADAPTER_TYPE`
- 如果检测到多个候选设备，会提示你选择

也可以直接指定设备，例如：

```powershell
.\z2m.ps1 adapter /dev/ttyUSB1
```

该命令会更新 `.env`，并自动重新创建 Zigbee2MQTT 容器。旧的 `.\z2m.ps1 dongle` 命令仍作为兼容别名保留。

如果需要手工核对，也可以直接查询 Docker Desktop Linux 引擎里实际可见的设备路径：

```powershell
wsl -d docker-desktop -e sh -lc "ls -l /dev/serial/by-id"
```

输出示例：

```text
usb-xxxx-if00-port0 -> ../../ttyUSB0
```

此时应把 `.env` 中的 `ZIGBEE_ADAPTER_HOST` 更新为：

```dotenv
ZIGBEE_ADAPTER_HOST=/dev/serial/by-id/usb-xxxx-if00-port0
```

说明：

- `usbipd list` 只用于确认 Windows 侧 USB 设备是否已经 `Attached`
- `wsl -d docker-desktop -e sh -lc "ls -l /dev/serial/by-id"` 才是获取 `ZIGBEE_ADAPTER_HOST` 的直接依据
- 更换 Dongle 后，`by-id` 很可能变化，需要同步更新 `.env`
- Windows 的 `COM28` 这类端口名不能直接填到当前 Docker 配置中

### 4. 启动服务

Linux / WSL2：

```bash
./z2m.sh start
```

Windows PowerShell：

```powershell
.\z2m.ps1 start
```

说明：

- 如果 `.env` 里的 `ZIGBEE_ADAPTER_HOST` 配置为 `/dev/...`，该路径必须已经在 Docker Desktop 可见的 Linux 环境中存在
- 如果 `.env` 不存在，或者 `ZIGBEE_ADAPTER_HOST` 未配置，`.\z2m.ps1 start` 会先提示你执行 `.\z2m.ps1 adapter`
- Windows PowerShell 下可以直接运行 `.\z2m.ps1 start`，不需要因为 USB 透传而改成手动进入 WSL
- 若提示找不到 `/dev/...`，优先检查 `usbipd` 挂载状态，以及 `docker-desktop` 中看到的 `by-id` 是否已经变化

### 5. 打开前端

浏览器访问：

<http://localhost:8080>

首次启动后可在前端查看日志、设备、网络状态和配对情况。

## 接入 Home Assistant

Zigbee2MQTT 的设备通过 MQTT 接入 Home Assistant，不需要也不能添加到 ZHA 集成中。

当前项目和 Home Assistant 项目是两个独立的 Docker Compose 项目。由于两个项目不在同一个 Docker 网络中，在 Home Assistant 的 MQTT 集成中填写：

```text
Broker: host.docker.internal
Port: 1883
Username: 留空
Password: 留空
```

`host.docker.internal` 用于让 Home Assistant 容器访问宿主机上的 Mosquitto。当前项目已通过 `1883:1883` 将 MQTT 服务暴露到宿主机，因此不要填写 `mosquitto`；该容器名只在本项目的 Docker 网络中有效。

如果 `host.docker.internal` 无法连接，可以改填运行 Docker Desktop 电脑的局域网 IP，例如 `192.168.1.100`。

确认 z2m 配置中启用了 MQTT Discovery：

```yaml
mqtt:
  server: mqtt://mosquitto:1883

homeassistant:
  enabled: true
```

添加 MQTT 集成后，Zigbee2MQTT 的设备会自动出现在 Home Assistant 的 MQTT 集成下。两个协调器的关系如下：

```text
Dongle1 (/dev/ttyUSB0) → ZHA → Home Assistant
Dongle2 (/dev/ttyUSB0) → Zigbee2MQTT → Mosquitto → Home Assistant
```

当前 Mosquitto 配置启用了匿名访问，因此用户名和密码可以留空。生产环境建议配置 MQTT 用户名和密码。

## 管理脚本

| 命令 | 说明 |
| --- | --- |
| `start` | 启动 Zigbee2MQTT + Mosquitto |
| `stop` | 停止所有服务 |
| `restart` | 重启所有服务 |
| `logs` | 查看实时日志 |
| `shell` | 进入 Zigbee2MQTT 容器 |
| `open` | 探测前端状态，成功则打开页面，否则输出日志 |
| `status` | 查看容器状态 |
| `adapter` | 选择/切换 Dongle、更新 `.env` 并重建 z2m |
| `dongle` | `adapter` 的兼容别名 |
| `help` | 显示帮助信息 |

示例：

```bash
./z2m.sh logs
./z2m.sh status
./z2m.sh shell
```

```powershell
.\z2m.ps1 dongle
.\z2m.ps1 start
.\z2m.ps1 open
```

`open` 命令的行为：

- Windows PowerShell：检测前端可访问后自动打开浏览器；如果前端未就绪，则显示容器状态和最近日志
- Linux / WSL2：检测前端可访问后优先使用 `xdg-open` 自动打开；若系统没有 `xdg-open`，则回显访问地址；如果前端未就绪，则显示容器状态和最近日志

## 默认端口

- `8080`：Zigbee2MQTT Frontend
- `1883`：MQTT Broker
- `9001`：MQTT WebSocket

## 关键配置

`data/configuration.yaml` 默认启用了：

```yaml
homeassistant:
  enabled: true

frontend:
  enabled: true
  port: 8080

mqtt:
  server: mqtt://mosquitto:1883
```

这意味着：

- Zigbee2MQTT 前端默认开启
- Home Assistant MQTT Discovery 默认开启
- MQTT 默认连到项目内置的 Mosquitto

如果你要添加 Zigbee2MQTT 的自定义设备脚本，请放到：

```text
data/external_converters/
```

例如：

```text
data/external_converters/my_device.mjs
```

然后在 `data/configuration.yaml` 中增加对应引用：

```yaml
external_converters:
  - external_converters/my_device.mjs
```

说明：

- 这里填写的是相对 `data/` 目录的路径，不要写宿主机绝对路径
- 新增或修改脚本后，执行 `./z2m.sh restart` 或 `.\z2m.ps1 restart` 让 Zigbee2MQTT 重新加载配置

## 常见适配器类型

| 适配器类型 | 常见设备 |
| --- | --- |
| `zstack` | CC2531、CC2652、常见 TI 系列协调器 |
| `ember` | EFR32 系列协调器 |
| `deconz` | ConBee、RaspBee |

## 与 Home Assistant 配合

详细配置请参考上面的[接入 Home Assistant](#接入-home-assistant)章节。当前项目通过 MQTT 端口 `1883` 向 Home Assistant 提供 Zigbee2MQTT 设备。

## 重置运行数据

先停止容器：

```powershell
.\z2m.ps1 stop
```

预览将删除的未追踪文件：

```powershell
git clean -xfdn
```

确认后执行清理：

```powershell
git clean -xfd
```

## 参考说明

项目结构参考了 Zigbee2MQTT 官方 Docker 安装方式：

- Zigbee2MQTT Docker 安装文档：<https://www.zigbee2mqtt.io/guide/installation/02_docker.html>
- Zigbee2MQTT 配置文档：<https://www.zigbee2mqtt.io/guide/configuration/>
