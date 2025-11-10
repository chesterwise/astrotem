#!/bin/bash

################################################################################
# АВТОМАТИЧЕСКАЯ УСТАНОВКА FINANCE BOT НА TIMEWEB (БЕЗ CLOUDFLARE)
# Бот работает в режиме long polling - не требует публичного URL
################################################################################

set -e

echo "=========================================="
echo "🚀 Начинаем установку Finance Bot"
echo "=========================================="

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Функции для красивого вывода
print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}ℹ $1${NC}"
}

print_step() {
    echo -e "${BLUE}▶ $1${NC}"
}

# Проверка прав root
if [ "$EUID" -ne 0 ]; then 
    print_error "Пожалуйста, запустите скрипт от root (sudo bash install-simple.sh)"
    exit 1
fi

print_success "Скрипт запущен от root"

# Определяем директорию проекта
PROJECT_DIR="/root/finance-bot"
print_info "Директория проекта: $PROJECT_DIR"

################################################################################
# ШАГ 1: Обновление системы
################################################################################
print_step "Обновление системы..."
apt update -y
apt upgrade -y
print_success "Система обновлена"

################################################################################
# ШАГ 2: Установка Node.js 20
################################################################################
print_step "Установка Node.js 20..."
if ! command -v node &> /dev/null; then
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
    apt install -y nodejs
    print_success "Node.js установлен"
else
    NODE_VERSION=$(node -v)
    print_success "Node.js уже установлен: $NODE_VERSION"
fi

################################################################################
# ШАГ 3: Установка базовых утилит
################################################################################
print_step "Установка базовых утилит..."
apt install -y git curl wget nano
print_success "Утилиты установлены"

################################################################################
# ШАГ 4: Настройка директории проекта
################################################################################
CURRENT_DIR=$(pwd)
if [ -f "$CURRENT_DIR/package.json" ] && [ -f "$CURRENT_DIR/src/bot-polling.ts" ]; then
    print_info "Обнаружен проект в текущей директории: $CURRENT_DIR"
    if [ "$CURRENT_DIR" != "$PROJECT_DIR" ]; then
        print_step "Копируем проект в $PROJECT_DIR..."
        mkdir -p "$PROJECT_DIR"
        
        # Копируем все файлы и папки (включая скрытые, но безопасно)
        shopt -s dotglob
        for item in "$CURRENT_DIR"/*; do
            # Пропускаем . и ..
            if [ "$(basename "$item")" != "." ] && [ "$(basename "$item")" != ".." ]; then
                cp -r "$item" "$PROJECT_DIR/"
            fi
        done
        shopt -u dotglob
        
        print_success "Проект скопирован"
    else
        print_info "Проект уже находится в целевой директории"
    fi
else
    print_error "Проект не обнаружен в текущей директории"
    print_info "Пожалуйста, скопируйте файлы проекта в $PROJECT_DIR и запустите скрипт снова"
    exit 1
fi

cd "$PROJECT_DIR"
print_success "Перешли в директорию проекта: $PROJECT_DIR"

################################################################################
# ШАГ 5: Настройка переменных окружения
################################################################################
print_step "Настройка переменных окружения..."

if [ ! -f ".env" ]; then
    print_info "Создаём файл .env..."
    cat > .env << 'EOF'
# Telegram Bot Token
TELEGRAM_BOT_TOKEN=

# Environment
NODE_ENV=production

# Database (используется SQLite по умолчанию, можно оставить пустым)
# DATABASE_URL=

# Node.js Memory Limit
NODE_OPTIONS=--max-old-space-size=1024
EOF
    print_success "Создан файл .env"
    
    print_info "============================================"
    print_info "НАСТРОЙКА TELEGRAM BOT TOKEN"
    print_info "============================================"
    echo ""
    print_info "Чтобы получить токен бота:"
    print_info "1. Откройте Telegram и найдите @BotFather"
    print_info "2. Отправьте команду /newbot"
    print_info "3. Следуйте инструкциям и скопируйте токен"
    echo ""
    read -p "Введите TELEGRAM_BOT_TOKEN: " BOT_TOKEN
    
    if [ -z "$BOT_TOKEN" ]; then
        print_error "TELEGRAM_BOT_TOKEN не указан!"
        print_info "Вы можете добавить его позже в файл: nano $PROJECT_DIR/.env"
        print_info "Строка: TELEGRAM_BOT_TOKEN=ваш_токен"
    else
        sed -i "s|TELEGRAM_BOT_TOKEN=|TELEGRAM_BOT_TOKEN=$BOT_TOKEN|" .env
        print_success "TELEGRAM_BOT_TOKEN установлен"
    fi
else
    print_success "Файл .env уже существует"
    
    # Проверяем, установлен ли токен
    if ! grep -q "TELEGRAM_BOT_TOKEN=.\+" .env; then
        print_error "TELEGRAM_BOT_TOKEN не установлен в .env!"
        print_info "Пожалуйста, отредактируйте файл: nano $PROJECT_DIR/.env"
    fi
fi

################################################################################
# ШАГ 6: Установка зависимостей
################################################################################
print_step "Установка npm зависимостей..."
npm install --production
print_success "Зависимости установлены"

################################################################################
# ШАГ 7: Инициализация базы данных
################################################################################
print_step "Инициализация базы данных..."
if [ -f "scripts/create-tables-safe.ts" ]; then
    npx tsx scripts/create-tables-safe.ts || print_info "База данных уже создана"
    print_success "База данных инициализирована"
else
    print_info "Скрипт создания таблиц не найден, пропускаем"
fi

################################################################################
# ШАГ 8: Создание systemd сервиса
################################################################################
print_step "Создание systemd сервиса..."

cat > /etc/systemd/system/finance-bot.service << EOF
[Unit]
Description=Finance Bot (Telegram Polling)
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$PROJECT_DIR
Environment=NODE_ENV=production
ExecStart=/usr/bin/npx tsx src/bot-polling.ts
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

print_success "Создан systemd сервис: finance-bot.service"

################################################################################
# ШАГ 9: Запуск бота
################################################################################
print_step "Запуск бота..."

# Перезагружаем systemd
systemctl daemon-reload

# Включаем автозапуск
systemctl enable finance-bot

# Запускаем бота
systemctl start finance-bot

print_success "Бот запущен!"

################################################################################
# ШАГ 10: Проверка статуса
################################################################################
print_step "Проверка статуса бота..."
sleep 3

if systemctl is-active --quiet finance-bot; then
    print_success "Бот работает!"
    echo ""
    systemctl status finance-bot --no-pager -l | head -20
else
    print_error "Бот не запустился. Проверьте логи:"
    echo ""
    journalctl -u finance-bot -n 50 --no-pager
fi

################################################################################
# ЗАВЕРШЕНИЕ
################################################################################
echo ""
print_success "============================================"
print_success "🎉 УСТАНОВКА ЗАВЕРШЕНА!"
print_success "============================================"
echo ""
print_info "Полезные команды:"
echo ""
echo "📊 Просмотр логов бота:"
echo "   journalctl -u finance-bot -f"
echo ""
echo "🔄 Перезапуск бота:"
echo "   systemctl restart finance-bot"
echo ""
echo "🛑 Остановка бота:"
echo "   systemctl stop finance-bot"
echo ""
echo "▶️  Запуск бота:"
echo "   systemctl start finance-bot"
echo ""
echo "📈 Статус бота:"
echo "   systemctl status finance-bot"
echo ""
echo "📝 Редактирование .env:"
echo "   nano $PROJECT_DIR/.env"
echo "   (после изменений: systemctl restart finance-bot)"
echo ""
echo "🗑️  Удаление бота:"
echo "   systemctl stop finance-bot"
echo "   systemctl disable finance-bot"
echo "   rm /etc/systemd/system/finance-bot.service"
echo "   systemctl daemon-reload"
echo ""
print_info "Бот работает в режиме polling - не требует публичного URL!"
print_info "Cloudflare Tunnel НЕ используется."
echo ""
print_success "Готово! Ваш бот запущен 🚀"
print_info "Откройте Telegram и напишите боту /start"
