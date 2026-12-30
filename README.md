# start-projects

Tổng hợp script & Docker Compose mẫu để dựng nhanh VM và các service nền tảng.

## 1. Setup VM mới (`setup-vm.sh`)

Hỗ trợ:
- **Ubuntu**: `22.04` (Jammy), `24.04` (Noble), `latest`
- **Debian**: `12` (Bookworm), `13.x` (Trixie)
- **Amazon Linux (AWS)**: `AL2023`, `AL2`

Script tự động thực hiện:
1. Update & upgrade toàn bộ package hiện tại (`apt-get update && apt-get upgrade`).
2. Tạo và **set cứng swapfile** trong `/etc/fstab` + tối ưu `vm.swappiness=10`:
   - RAM `<= 4GB`: swapfile = `x2` RAM
   - RAM `> 4GB`: swapfile = `x1.5` RAM
3. Cài **Docker Engine** + **Docker Compose plugin** (`docker compose`) từ repo chính thức của Docker, bật service và thêm user hiện tại vào group `docker`.

### Cách chạy nhanh

Chạy trực tiếp từ GitHub:

```bash
curl -fsSL https://raw.githubusercontent.com/anhitvn/start-projects/main/setup-vm.sh -o setup-vm.sh
sudo bash setup-vm.sh
```

Hoặc clone repo rồi chạy:

```bash
git clone git@github.com:anhitvn/start-projects.git
cd start-projects
sudo bash setup-vm.sh
```

Tùy chọn tạo lại swapfile nếu đã có `/swapfile` trước đó:

```bash
sudo bash setup-vm.sh --force-swap
```

Sau khi chạy xong, đăng nhập lại SSH (hoặc chạy `newgrp docker`) để dùng `docker` không cần `sudo`.

## 2. Docker Compose mẫu

- [redis-rabbitmq/](redis-rabbitmq/) — Redis & RabbitMQ (kèm cấu hình MQTT plugin)
- [data.mongodb/](data.mongodb/) — MongoDB
