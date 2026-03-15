#!/usr/bin/env nix-shell
#!nix-shell -i bash -p git 

# Check for root
if [ "$EUID" -ne 0 ]
then echo "This script must run as root."
    exit
fi

# Set subvolume name
SNAME="nixos"_$(date +"%Y%m%d_%H%M")
# 1. Fetch Boot UUID and abort if empty
BOOT_UUID=$(findmnt -no UUID -T /boot 2>/dev/null); [ -z "$BOOT_UUID" ] && { echo "No boot UUID found, set manually"; exit 1; }
echo "Found boot UUID $BOOT_UUID"
# 2. Fetch Root UUID (trying /nix, then /) and abort if empty
ROOT_UUID=$(findmnt -no UUID -T /nix 2>/dev/null); [ -z "$ROOT_UUID" ] && ROOT_UUID=$(findmnt -no UUID -T / 2>/dev/null); [ -z "$ROOT_UUID" ] && { echo "No root UUID found, set manually"; exit 1; }
echo "Found root UUID $ROOT_UUID"

# Set boot and root volumes
BVOL="/dev/disk/by-uuid/$BOOT_UUID"
RVOL="/dev/disk/by-uuid/$ROOT_UUID"

# Change subvolume name and UUIDS in hardware-configuration.nix
sed -i -E \
       -e "s|/dev/disk/by-uuid/[a-fA-F0-9]{4}-[a-fA-F0-9]{4}|$BVOL|" \
       -e "s|/dev/disk/by-uuid/[a-fA-F0-9]{8}-([a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}|$RVOL|" \
       -e "s|subvol=nixos[^\"]*|subvol=$SNAME|" \
       ./hardware-configuration.nix

# Create Mount directory and mount disk on it
mkdir -p Mount
mount "$RVOL" Mount
btrfs subvolume create Mount/"$SNAME"
umount -Rl Mount

# Create mnt directory if it doesn't exist
mkdir -p /mnt

# Mount your root file system
mount -t tmpfs none /mnt

# Create directories
mkdir -p /mnt/{boot,nix,home/damiano,etc/NetworkManager/system-connections}

# Mount /boot and /nix
mount "$BVOL" /mnt/boot
mount "$RVOL" -osubvol="$SNAME" /mnt/nix

# Create a directory for persistent directories
mkdir -p /mnt/nix/persist/{home/damiano,etc/NetworkManager/system-connections}

# Change ownership of home folder
chown damiano:users /mnt/nix/persist/home/damiano

# Bind mount the persistent configuration / logs
mount -o bind /mnt/nix/persist/home/damiano /mnt/home/damiano
mount -o bind /mnt/nix/persist/etc/NetworkManager/system-connections /mnt/etc/NetworkManager/system-connections

# Fix /mnt permission so it's not world-writeable
sudo chmod 755 /mnt
# Fix the PATH on non-NixOS-systems
export PATH="$PATH:/nix/var/nix/profiles/system/sw/bin"

# Install system
nixos-install --flake .#nixos --no-root-password
umount -Rl /mnt
