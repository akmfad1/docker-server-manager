<div dir="rtl">

# 🐳 Docker Server Manager

یک منوی تعاملی قدرتمند به زبان Bash برای مدیریت سرویس‌های Docker، امنیت، بکاپ، مانیتورینگ، شبکه، SSH، کرون‌جاب و بیشتر — همه از یک رابط ترمینالی.

> **طراحی‌شده برای سرورهای Ubuntu/Debian با Docker Compose**

---

## ✨ امکانات

| دسته‌بندی | قابلیت‌ها |
|-----------|-----------|
| 🐳 **پروژه‌های Docker** | Up / Down / Restart / Logs / Exec / Pull / Auto-Update برای هر پروژه |
| 📊 **مانیتورینگ** | htop، حافظه، پورت‌ها، رویدادهای Docker، Health Check کانتینرها، منابع CPU/MEM |
| 🔒 **امنیت** | Firewall (UFW)، SSH Config، Fail2Ban، CrowdSec، آدیت امنیتی، ArvanCloud Whitelist |
| 💾 **بکاپ و بازیابی** | فایل‌های پیکربندی پروژه‌ها، Docker Volumes، دیتابیس (PostgreSQL / MySQL / MariaDB / MongoDB)، بکاپ خودکار روزانه |
| 🌐 **شبکه** | شبکه‌های Docker، iptables، مسیرها، DNS، تست سرعت و اتصال |
| 🖥️ **سیستم** | دیسک، apt update، سرویس‌های خراب، Crontab، نصب بسته |
| ⚙️ **تنظیمات** | منطقه زمانی، hostname |
| 🔄 **بروزرسانی** | آپدیت مستقیم از GitHub با میانبر `u` |

---

## 📦 نصب

### نصب یک‌خطی (پیشنهادی)

</div>

```bash
curl -fsSL https://raw.githubusercontent.com/akmfad1/docker-server-manager/main/install.sh | bash
```

<div dir="rtl">

### نصب دستی

</div>

```bash
curl -fsSL https://raw.githubusercontent.com/akmfad1/docker-server-manager/main/dockermenu.sh \
  -o /usr/local/bin/dockermenu
chmod +x /usr/local/bin/dockermenu
```

<div dir="rtl">

---

## 🚀 اولین اجرا

در اولین راه‌اندازی، یک ویزارد از شما مسیر پروژه‌های Docker را می‌پرسد:

</div>

```
=====================================
  Docker Server Manager - First Run
=====================================

Enter your Docker projects base directory [/root/docker-services]:
```

<div dir="rtl">

پیکربندی در مسیر `~/.config/dockermenu/config` ذخیره می‌شود.

---

## 📁 ساختار دایرکتوری

مسیر `BASE_DIR` باید برای هر پروژه یک پوشه با فایل Compose داشته باشد. نام‌های `docker-compose.yml`، `docker-compose.yaml`، `compose.yml` و `compose.yaml` شناخته می‌شوند:

</div>

```
/root/docker-services/
├── nginx-proxy/
│   └── docker-compose.yml
├── nextjs-app/
│   └── compose.yaml
├── monitoring/
│   └── docker-compose.yml
└── backups/                 (ساخته‌شده توسط برنامه)
    ├── compose/
    ├── db/
    └── volumes/
```

<div dir="rtl">

---

## 🗂️ ساختار منو

</div>

```
Docker Server Manager
---------------------------------
Version: 1.2.0

System Information:
  OS:        Ubuntu 24.04 LTS
  IP:        x.x.x.x
  Firewall:  Status: active
  Docker:    ✓ Installed & Running
  CrowdSec:  ✓ Installed

1) nextjs-app
2) nginx-proxy
3) Monitoring
4) Docker Management
5) Backup & Restore
6) Network
7) Security
8) System
9) Settings
10) Update dockermenu
11) Exit
```

<div dir="rtl">

### 🐳 منوی پروژه

</div>

```
1)  Up (no build)
2)  Up (with build)
3)  Down
4)  Restart all services
5)  Restart single service
6)  Logs (select service)
7)  Logs all services (tail 100)
8)  Exec bash (select service)
9)  Env variables (select service)
10) Status
11) Pull
12) Validate config
13) Auto Update Stack (Pull + Up + Prune)
14) Back
```

<div dir="rtl">

### 📊 منوی Monitoring

</div>

```
1)  htop
2)  uptime
3)  Memory (free -h)
4)  Open ports (ss -tulpn)
5)  Docker journal (live)
6)  Docker events (last 1h)
7)  Top memory processes
8)  Disk I/O (iostat)
9)  Last logins
10) Health check all services
11) Resource limits & usage
12) Back
```

<div dir="rtl">

### 🧰 منوی Docker Management

</div>

```
1) Docker stats (live)
2) Docker stats (snapshot)
3) Docker system df
4) Restart Docker service
5) Prune stopped containers
6) Prune unused volumes
7) Prune unused networks
8) Full Docker system prune
9) Manage Docker logs
10) Back
```

<div dir="rtl">

همه گزینه‌های Prune پیش از پاک‌سازی تأیید می‌گیرند.

### 💾 منوی Backup & Restore

</div>

```
1) Backup compose files (all projects)
2) Backup Docker volumes
3) Database backup (pg/mysql/mongo)
4) Restore compose files
5) Restore a Docker volume
6) Restore a database
7) Schedule a daily backup
8) Upload backups to S3
9) Back
```

<div dir="rtl">

- بکاپ‌ها در `BASE_DIR/backups` ذخیره می‌شوند و فقط برای مالک خواندنی‌اند، چون رمزها و فایل‌های `.env` را در خود دارند.
- **بکاپ compose** فقط فایل‌های پیکربندی را می‌گیرد: فایل‌های تا ۱ مگابایت و تا سه پوشه عمق. پوشه‌های داده را شامل نمی‌شود.
- **بکاپ دیتابیس** رمز را از متغیرهای همان کانتینر می‌خواند. اگر dump شکست بخورد، خطا نشان داده می‌شود و فایل ناقص باقی نمی‌ماند.

**بازیابی:**
- پیش از شروع، سالم بودن فایل بررسی می‌شود، چیزهایی که بازنویسی می‌شوند نمایش داده می‌شوند و باید کلمه `restore` را تایپ کنید.
- **دیتابیس** در کانتینری با همان نام بازیابی می‌شود و آن کانتینر باید روشن باشد. کاربرها و رمزهای دیتابیس هم به زمان بکاپ برمی‌گردند. پیش از بازیابی، برنامه‌های وصل به دیتابیس را متوقف کنید.
  - PostgreSQL (نسخه 13 به بالا): دیتابیس‌های داخل بکاپ حذف و از نو ساخته می‌شوند. TimescaleDB پشتیبانی نمی‌شود.
  - MySQL / MariaDB / MongoDB: جدول‌ها و collectionهای داخل بکاپ جایگزین می‌شوند و آن‌هایی که بعد از بکاپ ساخته شده‌اند می‌مانند.
- **Volume** کامل پاک و جایگزین می‌شود و نباید کانتینر روشنی از آن استفاده کند.
- **فایل‌های compose** روی فایل‌های فعلی نوشته می‌شوند و فایل‌های دیگر دست نمی‌خورند.

**بکاپ خودکار روزانه** (گزینه 7) ساعت را می‌پرسد و یک خط به crontab اضافه می‌کند. از هر دیتابیس، هر volume و فایل‌های compose، ۷ نسخه آخر نگه داشته می‌شود. نتیجه آخرین اجرا در `BASE_DIR/backups/last-run.log` است. بکاپ‌ها روی همین سرور می‌مانند، مگر آپلود به S3 را روشن کنید.

**آپلود به فضای S3** (گزینه 8) مثل آروان: آدرس endpoint، نام باکت و پوشه همین سرور، کلید دسترسی و رمز رمزنگاری را می‌پرسد و پیش از ذخیره، اتصال را امتحان می‌کند. باکت را از پیش بسازید و برای هر سرور پوشه جدا بدهید (مثل `my-bucket/server1`).
- از آن پس هر بکاپ روزانه و هر `dockermenu backup --all`، پوشه `BASE_DIR/backups` را هم می‌فرستد. بکاپ‌های تکی منو با اجرای بعدی فرستاده می‌شوند.
- فایل‌ها و نامشان پیش از ارسال رمزنگاری می‌شوند. **رمز را بیرون از سرور نگه دارید؛ بدون آن بکاپ‌های آپلودشده باز نمی‌شوند.**
- از هر مورد ۳۰ نسخه آخر در S3 می‌ماند، جدا از `--keep` که فقط برای خود سرور است. پاک شدن فایل‌های سرور، نسخه‌های S3 را پاک نمی‌کند.
- اگر آپلود شکست بخورد، کد خروج غیر صفر است و بکاپ‌ها روی سرور می‌مانند.
- تنظیم‌ها و کلیدها در `~/.config/dockermenu/rclone.conf` هستند که فقط برای مالک خواندنی است.

برای برگرداندن بکاپ‌ها، مثلاً روی سرور تازه، همین گزینه را با همان باکت، پوشه و رمز تنظیم کنید، فایل‌ها را با دستور زیر بگیرید و از منو بازیابی کنید. اگر پوشه خالی ماند، رمز یا نام پوشه اشتباه است.

</div>

```bash
rclone --config ~/.config/dockermenu/rclone.conf copy dockermenu: /root/docker-services/backups
```

<div dir="rtl">

**بدون منو** (برای cron و اسکریپت‌ها):

</div>

```bash
dockermenu backup --all            # بکاپ از همه‌چیز
dockermenu backup --all --keep 7   # و نگه داشتن فقط ۷ نسخه آخر از هر کدام
```

<div dir="rtl">

- چیزی نمی‌پرسد و اگر هر بخشی شکست بخورد، کد خروج غیر صفر برمی‌گرداند.
- volumeهای کانتینرهای دیتابیس روشن کپی نمی‌شوند، چون dump جای آن‌ها را می‌گیرد. volumeهای بی‌نام و بی‌استفاده هم کنار گذاشته می‌شوند.
- اگر رمز root دیتابیس MySQL در متغیرهای کانتینر نباشد، بکاپ آن شکست‌خورده گزارش می‌شود.

### 🌐 منوی Network

</div>

```
1) List Docker networks
2) Inspect a network
3) List containers in a network
4) Remove unused networks
5) Show host routes
6) Show iptables rules
7) DNS Management
8) Network Testing
9) Back
```

<div dir="rtl">

**DNS Management** (نیازمند `systemd-resolved`):

</div>

```
1) Custom DNS
2) Public DNS       8.8.8.8 / 1.1.1.1
3) Shecan           178.22.122.100 / 185.51.200.2
4) Infrastructure   217.218.127.127 / 217.218.155.155
5) Reset to Default (DHCP)
6) Back
```

<div dir="rtl">

**Network Testing:**

</div>

```
1) Ping google.com (4 packets)
2) DNS Lookup google.com
3) DNS Lookup (current resolver)
4) Network interface info (ip addr)
5) Network routes
6) Speed test (download test)
7) Speedtest CLI (Ookla Speedtest)
8) DNS servers being used (systemd-resolved)
9) Back
```

<div dir="rtl">

### 🔒 منوی Security

</div>

```
1) Firewall (UFW)
2) SSH Configuration
3) Fail2Ban Management
4) CrowdSec metrics
5) CrowdSec decisions
6) CrowdSec - Apply ArvanCloud Whitelist
7) Failed SSH logins (today)
8) Security audit (containers)
9) Back
```

<div dir="rtl">

**ویزارد SSH:**
- مقدارهای مؤثر را نشان می‌دهد، از جمله تنظیمات `sshd_config.d`.
- پیش از تغییر بکاپ می‌گیرد و پیش از ری‌استارت، تنظیمات را با `sshd -t` بررسی می‌کند.
- اگر UFW فعال باشد، پورت تازه را باز می‌کند.
- منتظر تأیید ورود از ترمینال دوم می‌ماند. اگر تا ۳ دقیقه تأیید نشود یا اتصال قطع شود، تنظیمات قبلی خودکار برمی‌گردد.

**ArvanCloud Whitelist** فهرست IP را از سایت رسمی آروان می‌گیرد و اگر در دسترس نبود، از نسخه داخلی استفاده می‌کند.

### 🖥️ منوی System

</div>

```
1) Disk usage (df -h)
2) Update system (apt)
3) Failed systemd services
4) Cron jobs
5) Package installer
6) Reboot system
7) Back
```

<div dir="rtl">

### ⚙️ منوی Settings

</div>

```
1) Set timezone to Asia/Tehran
2) Set custom timezone
3) Change hostname
4) Show full system info
5) Back
```

<div dir="rtl">

---

## ⌨️ میانبرهای صفحه‌کلید

| کلید | عملکرد |
|------|--------|
| `u` | بروزرسانی dockermenu (در منوی اصلی) |
| `b` | برگشت به منوی قبلی |
| `e` | خروج از برنامه |
| `Ctrl+C` | در نمایش زنده (لاگ، stats) برگشت به منو؛ هنگام انتخاب گزینه، خروج از برنامه |

---

## 🔄 بروزرسانی

در هر اجرا، نسخه تازه در پس‌زمینه از GitHub بررسی می‌شود. اگر نسخه تازه‌ای باشد، بنر آن بالای منو نمایش داده می‌شود و با `u` می‌توانید بروزرسانی کنید.

---

## 📋 پیش‌نیازها

| مورد | توضیح |
|------|-------|
| سیستم‌عامل | Ubuntu 20.04+ / Debian 11+ |
| Bash | نسخه 4.4+ |
| Docker | در صورت نبود، نصب خودکار پیشنهاد می‌شود |
| Docker Compose | نسخه V2 (دستور `docker compose`) |
| sudo | برای عملیات سیستمی |
| curl | برای بروزرسانی |
| rclone | فقط برای آپلود به S3؛ منو آن را نصب می‌کند |

**اختیاری:** `htop`، `ufw`، `fail2ban`، `crowdsec`، `sysstat`، `trivy`، `speedtest`

---

## 🔧 پیکربندی

فایل: `~/.config/dockermenu/config`

</div>

```bash
BASE_DIR="/root/docker-services"
```

<div dir="rtl">

---

## 📝 لاگ‌ها

عملیات انجام‌شده در `/var/log/dockermenu.log` ثبت می‌شود.

---

## 🆕 تاریخچه نسخه‌ها

### 1.2.0
- **آپلود بکاپ‌ها به فضای S3** (مثل آروان) با rclone، رمزنگاری‌شده، پس از هر `backup --all` و بکاپ روزانه، با نگه‌داری ۳۰ نسخه آخر در S3

### 1.1.0
- **بازیابی** فایل‌های compose، Docker Volumes و دیتابیس از منوی Backup & Restore، با نمایش آنچه بازنویسی می‌شود و تأیید صریح
- **اجرای بدون منو:** `dockermenu backup --all` با کد خروج غیر صفر در صورت شکست
- **بکاپ خودکار روزانه** با cron و نگه‌داری ۷ نسخه آخر

### 1.0.6
- **بکاپ دیتابیس:** dump ناموفق دیگر موفق گزارش نمی‌شود؛ پشتیبانی از `mariadb-dump`، رمزهای `MARIADB_ROOT_PASSWORD` و فایلی، و MongoDB دارای رمز؛ رمز MySQL دیگر در فهرست پروسس‌ها دیده نمی‌شود
- **بکاپ compose:** به‌جای `/tmp` در `BASE_DIR/backups/compose` و بدون داده‌ها و بکاپ‌های قبلی
- **ویزارد SSH:** بررسی پیش از ری‌استارت، پشتیبانی از `sshd_config.d`، باز کردن پورت در UFW و برگشت خودکار
- **رفع پیام‌های موفقیت نادرست:** DNS دلخواه، پاک‌سازی journal و نصب بسته‌ها
- **منوها:** `Ctrl+C` در نمایش زنده به منو برمی‌گردد؛ منوی منابع در دسترس است؛ Prune تأیید می‌گیرد؛ همه نام‌های فایل Compose شناخته می‌شوند
- فهرست IP آروان از منبع رسمی، تست سرعت واقعی و نصب Speedtest روی ARM

### 1.0.5
- **منوی Security:** یکپارچه‌سازی Firewall، SSH، Fail2Ban، CrowdSec، ArvanCloud و آدیت
- **منوی Backup & Restore:** بکاپ compose، volumes و دیتابیس در یک منو
- **منوی Network:** افزودن DNS Management و Network Testing
- میانبر `u` برای بروزرسانی

### 1.0.4
- روش جایگزین برای نصب Speedtest

### 1.0.3
- Health Check کانتینرها، مدیریت منابع، بکاپ دیتابیس و آدیت امنیتی

### 1.0.2
- بکاپ Docker Volumes، مدیریت لاگ Docker و Fail2Ban

### 1.0.1
- منوی Docker Management و Package Installer، مدیریت DNS و تست شبکه

### 1.0.0
- انتشار اولیه

---

## 🤝 توسعه و مشارکت

</div>

```bash
git clone https://github.com/akmfad1/docker-server-manager.git
cd docker-server-manager
chmod +x dockermenu.sh install.sh
./dockermenu.sh
```

<div dir="rtl">

---

## 📄 لایسنس

[MIT](LICENSE) — استفاده و تغییر آزاد است.

---

<p align="center">
ساخته‌شده با ❤️ برای مدیریت آسان سرورهای لینوکس
<br><br>
<a href="https://github.com/akmfad1/docker-server-manager">github.com/akmfad1/docker-server-manager</a>
</p>

</div>
