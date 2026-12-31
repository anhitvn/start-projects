
    #!/usr/bin/env bash
    # Cài đặt và cấu hình zram (mặc định: thuật toán lz4, 25% RAM; VM 2GB có thể truyền ZRAM_PERCENT=50).
    # Cách dùng: sudo ZRAM_PERCENT=25 bash setup-zram.sh
    set -euo pipefail

    [ "$(id -u)" -eq 0 ] || { echo "❌ Cần chạy bằng root hoặc sudo."; exit 1; }
    command -v apt-get >/dev/null || { echo "❌ Script chỉ hỗ trợ Ubuntu/Debian (apt-get)."; exit 1; }

    ZRAM_PERCENT="${ZRAM_PERCENT:-25}"
    ZRAM_ALGO="${ZRAM_ALGO:-lz4}"
    KVER="$(uname -r)"

    echo "🔧 Kiểm tra module zram cho kernel $KVER..."
    apt-get update -qq

    if ! modinfo zram >/dev/null 2>&1; then
      EXTRA_PKG="linux-modules-extra-${KVER}"
      if apt-cache show "$EXTRA_PKG" >/dev/null 2>&1; then
        echo "📦 Cài $EXTRA_PKG..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y "$EXTRA_PKG"
      else
        echo "❌ Kernel $KVER không có gói $EXTRA_PKG (có thể VPS bị khóa module zram)."
        exit 1
      fi
    fi

    echo "📦 Cài zram-tools..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y zram-tools
    modprobe zram

    echo "⚙️  Cấu hình /etc/default/zramswap (ALGO=${ZRAM_ALGO}, PERCENT=${ZRAM_PERCENT}%)..."
    cat > /etc/default/zramswap <<EOF
    ALGO=${ZRAM_ALGO}
    PERCENT=${ZRAM_PERCENT}
    PRIORITY=100
    EOF

    echo "⚙️  Đặt vm.swappiness=10, vm.vfs_cache_pressure=50..."
    cat > /etc/sysctl.d/99-zram-swap.conf <<EOF
    vm.swappiness=10
    vm.vfs_cache_pressure=50
    EOF
    sysctl --system >/dev/null

    systemctl enable zramswap >/dev/null 2>&1 || true
    systemctl restart zramswap

    echo "✅ Hoàn tất. Trạng thái hiện tại:"
    swapon --show
    zramctl
