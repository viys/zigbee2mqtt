#!/usr/bin/env bash
set -e

echo "==== Docker Installer ===="

if command -v docker >/dev/null 2>&1; then
    echo "Docker already installed:"
    docker --version

    if systemctl is-active --quiet docker; then
        echo "Docker service is running."
    else
        echo "Docker installed but service not running. Starting..."
        sudo systemctl start docker
    fi

    exit 0
fi

echo "Docker not found. Installing..."

sudo apt remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true

sudo apt update
sudo apt install -y ca-certificates curl gnupg

sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
 | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

sudo chmod a+r /etc/apt/keyrings/docker.gpg

echo \
"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu \
$(. /etc/os-release && echo $VERSION_CODENAME) stable" \
| sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

sudo systemctl enable docker
sudo systemctl start docker

sudo usermod -aG docker $USER

echo ""
echo "==== Docker Installed Successfully ===="
docker --version
echo "Please logout/login to use docker without sudo."
