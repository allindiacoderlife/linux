#!/bin/sh

# ========================
# Ubuntu Server Installer
# ========================

# Function to show farewell message
goodbye() {
    echo -e "\e[1;31m[!] Something went wrong. Exiting...\e[0m"
    exit 1
}

# Function to show progress message
progress() {
    echo -e "\e[1;36m[+] $1\e[0m"
}

# Function to show success message
success() {
    echo -e "\e[1;32m[✓] $1\e[0m"
}

# Function to download file
download_file() {
    progress "Downloading file..."
    if [ -e "$1/$2" ]; then
        echo -e "\e[1;33m[!] File already exists: $2"
        echo -e "\e[1;33m[!] Skipping download...\e[0m"
    else
        if command -v curl >/dev/null 2>&1; then
            curl -L -o "$1/$2" "$3"
        else
            wget --no-check-certificate -O "$1/$2" "$3"
        fi
        if [ $? -eq 0 ]; then
            success "File downloaded successfully: $2"
        else
            echo -e "\e[1;31m[!] Error downloading file: $2. Exiting...\e[0m"
            goodbye
        fi
    fi
}

# Function to configure Ubuntu chroot environment
configure_ubuntu_chroot() {
    progress "Configuring Ubuntu chroot environment..."
    UBUNTUPATH="/data/local/tmp/chrootUbuntu"

    if [ ! -d "$UBUNTUPATH" ]; then
        mkdir -p "$UBUNTUPATH"
        success "Created directory: $UBUNTUPATH"
    fi

    busybox mount -o remount,dev,suid /data
    busybox mount --bind /dev $UBUNTUPATH/dev
    busybox mount --bind /sys $UBUNTUPATH/sys
    busybox mount --bind /proc $UBUNTUPATH/proc
    busybox mount -t devpts devpts $UBUNTUPATH/dev/pts

    mkdir -p $UBUNTUPATH/dev/shm
    busybox mount -t tmpfs -o size=256M tmpfs $UBUNTUPATH/dev/shm

    mkdir -p $UBUNTUPATH/sdcard
    busybox mount --bind /sdcard $UBUNTUPATH/sdcard

    # Always fix sources.list for minimal images
    progress "Fixing /etc/apt/sources.list..."
    cat > $UBUNTUPATH/etc/apt/sources.list <<'EOF'
deb http://archive.ubuntu.com/ubuntu jammy main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu jammy-updates main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu jammy-security main restricted universe multiverse
EOF

    # Set up basic networking files
    busybox chroot $UBUNTUPATH /bin/bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf; echo "127.0.0.1 localhost" > /etc/hosts'

    # Update and upgrade with releaseinfo workaround
    progress "Running apt-get update and upgrade..."
    busybox chroot $UBUNTUPATH /bin/bash -c 'apt-get update --allow-releaseinfo-change -y && apt-get upgrade -y'
    if [ $? -ne 0 ]; then
        echo -e "\e[1;31m[!] apt-get update/upgrade failed. Exiting...\e[0m"
        goodbye
    fi

    # Install essential packages
    progress "Installing essential packages..."
    busybox chroot $UBUNTUPATH /bin/bash -c 'apt-get install -y nano vim-tiny net-tools sudo git wget curl'
    if [ $? -ne 0 ]; then
        echo -e "\e[1;33m[!] nano/vim-tiny install failed, trying micro and less...\e[0m"
        busybox chroot $UBUNTUPATH /bin/bash -c 'apt-get install -y micro less'
    fi

    success "Ubuntu chroot environment configured"

    # Setup user
    progress "Setting up user account..."
    echo -n "Enter username for Ubuntu chroot environment: "
    read USERNAME

    busybox chroot $UBUNTUPATH /bin/bash -c "adduser $USERNAME"
    busybox chroot $UBUNTUPATH /bin/bash -c "echo '$USERNAME ALL=(ALL:ALL) ALL' >> /etc/sudoers"

    success "User account created and sudo permissions set"
}

# Function to uninstall chroot
uninstall_chroot() {
    UBUNTUPATH="/data/local/tmp/chrootUbuntu"
    progress "Uninstalling Ubuntu chroot environment..."

    if [ -d "$UBUNTUPATH" ]; then
        # Unmount all bind mounts
        umount -lf $UBUNTUPATH/dev/pts 2>/dev/null
        umount -lf $UBUNTUPATH/dev/shm 2>/dev/null
        umount -lf $UBUNTUPATH/dev 2>/dev/null
        umount -lf $UBUNTUPATH/sys 2>/dev/null
        umount -lf $UBUNTUPATH/proc 2>/dev/null
        umount -lf $UBUNTUPATH/sdcard 2>/dev/null

        # Remove directory
        rm -rf "$UBUNTUPATH"
        success "Ubuntu chroot removed completely"
    else
        echo -e "\e[1;33m[!] No Ubuntu chroot found at $UBUNTUPATH\e[0m"
    fi
}

# Main function
main() {
    if [ "$(whoami)" != "root" ]; then
        echo -e "\e[1;31m[!] This script must be run as root. Exiting...\e[0m"
        goodbye
    fi

    echo "Select an option:"
    echo "1. Install Ubuntu chroot"
    echo "2. Uninstall Ubuntu chroot"
    echo -n "Enter choice (1 or 2): "
    read CHOICE

    case $CHOICE in
        1)
            download_dir="/data/local/tmp/chrootUbuntu"
            mkdir -p "$download_dir"
            success "Created directory: $download_dir"

            # Clean up any old chroot and tarball
            if [ -d "$download_dir" ]; then
                echo -e "\e[1;33m[!] Removing old chroot directory and tarballs...\e[0m"
                rm -rf "$download_dir"/*
            fi

            # Use the correct Ubuntu base rootfs (with apt)
            UBUNTU_TARBALL="ubuntu-base-22.04-base-arm64.tar.gz"
            UBUNTU_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/$UBUNTU_TARBALL"

            download_file "$download_dir" "$UBUNTU_TARBALL" "$UBUNTU_URL"

            progress "Extracting Ubuntu base rootfs..."
            tar xpvf "$download_dir/$UBUNTU_TARBALL" -C "$download_dir" --numeric-owner
            if [ $? -eq 0 ]; then
                success "File extracted successfully: $download_dir/$UBUNTU_TARBALL"
            else
                echo -e "\e[1;31m[!] Error extracting file. Exiting...\e[0m"
                goodbye
            fi

            configure_ubuntu_chroot
            ;;
        2)
            uninstall_chroot
            ;;
        *)
            echo -e "\e[1;31m[!] Invalid choice. Exiting...\e[0m"
            goodbye
            ;;
    esac
}

# Banner
echo -e "\e[32m"
cat << "EOF"
 _   _ _     _       _         
| | | (_)   | |     | |        
| | | |_  __| | __ _| |_ ___   
| | | | |/ _` |/ _` | __/ _ \  
| |_| | | (_| | (_| | || (_) | 
 \___/|_|\__,_|\__,_|\__\___/  

Ubuntu Server Installer for Termux
EOF
echo -e "\e[0m"

main
