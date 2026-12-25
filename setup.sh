
#!/usr/bin/env bash
set -Eeuo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info() { printf "${GREEN}[INFO]${NC} %s\n" "$*"; }
warn() { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
fail() { printf "${RED}[ERROR]${NC} %s\n" "$*"; exit 1; }

trap 'echo "Setup failed at line $LINENO" >&2' ERR

# Root permissions
SUDO=""
if [[ "$EUID" -ne 0 ]]; then
    SUDO="sudo"
fi

# System detection
info "Detecting operating system..."
cat /etc/os-release
uname -m

# Install dependencies
info "Installing system dependencies..."

$SUDO apt-get update -qq

$SUDO apt-get install -y \
    curl \
    wget \
    ca-certificates \
    zstd \
    pciutils \
    lshw \
    procps \
    jq \
    dialog

# GPU detection
info "Detecting GPUs..."

lspci | grep -Ei 'VGA|3D|Display' || true

if command -v nvidia-smi >/dev/null 2>&1 \
    && nvidia-smi >/dev/null 2>&1; then

    info "NVIDIA GPU detected successfully."

    nvidia-smi --query-gpu=name,memory.total,driver_version \
        --format=csv

else
    warn "Working NVIDIA GPU not detected."
    warn "Check your Colab hardware accelerator."
    warn "Do not replace Colab's managed GPU drivers."
fi

# Install Ollama
info "Installing or updating Ollama..."

curl -fsSL https://ollama.com/install.sh | sh

ollama --version

# Start server
export OLLAMA_HOST="127.0.0.1:11434"

if curl -fsS http://127.0.0.1:11434/api/tags \
    >/dev/null 2>&1; then

    info "Ollama is already running."

else
    info "Starting Ollama server..."

    nohup ollama serve \
        > /tmp/ollama.log 2>&1 \
        < /dev/null &

    echo $! > /tmp/ollama.pid
fi

# Wait for server
READY=0

for i in $(seq 1 60); do
    if curl -fsS http://127.0.0.1:11434/api/tags \
        >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

if [[ "$READY" -ne 1 ]]; then
    cat /tmp/ollama.log 2>/dev/null || true
    fail "Ollama failed to start."
fi

info "Ollama server is ready."

# Optional model selection
MODEL="${1:-}"

if [[ -z "$MODEL" && -t 0 && -t 1 ]]; then

    MODEL=$(dialog \
        --clear \
        --title "Ollama Model Installer" \
        --menu "Select a model using arrow keys:" \
        20 72 10 \
        "skip" "Setup only - no model" \
        "qwen3:8b" "Small general-purpose model" \
        "qwen3:14b" "Medium general-purpose model" \
        "qwen3:32b" "Large general-purpose model" \
        "qwen2.5-coder:7b" "Lightweight coding model" \
        "qwen2.5-coder:32b" "Large coding model" \
        "custom" "Enter any Ollama or HF model" \
        3>&1 1>&2 2>&3) || MODEL="skip"

    clear

    if [[ "$MODEL" == "custom" ]]; then
        read -rp "Enter model name: " MODEL
    fi
fi

# Download selected model
if [[ -n "$MODEL" && "$MODEL" != "skip" ]]; then
    info "Downloading $MODEL..."
    ollama pull "$MODEL"
else
    info "Skipping model installation."
fi

# Final report
echo
info "========== SETUP COMPLETE =========="

ollama --version
ollama list

echo
info "API: http://127.0.0.1:11434"
info "Logs: /tmp/ollama.log"
info "Run a model: ollama run MODEL_NAME"
info "Check loaded models: ollama ps"
info "Monitor GPU: nvidia-smi"
