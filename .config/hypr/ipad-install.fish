#!/usr/bin/env fish
# AlchemOS iPad screen: the system half (packages, root helper, sudoers, NetworkManager, firewall).
#   fish ~/.config/hypr/ipad-install.fish            install (safe to re-run)
#   fish ~/.config/hypr/ipad-install.fish uninstall  remove all of it again
# Nothing here is enabled at boot: Sunshine, the hotspot and tailscaled run only while the iPad
# screen is on (alchemos-ipad on|off). The user half is in ~/.config/alchemos-ipad.
set -l sys ~/.config/hypr/system
set -l tcp 47984,47989,48010
set -l udp 47998:48000,48002,48010

if test "$argv[1]" = uninstall
    alchemos-ipad off 2>/dev/null
    echo ":: removing the firewall rules"
    for dev in ap0 tailscale0
        sudo ufw delete allow in on $dev proto tcp to any port $tcp
        sudo ufw delete allow in on $dev proto udp to any port $udp
    end
    sudo ufw delete allow in on ap0 proto udp to any port 67
    echo ":: removing the helper, sudoers rule, NetworkManager files and secrets"
    sudo rm -f /usr/local/bin/alchemos-ipad-net /etc/sudoers.d/alchemos-ipad \
        /etc/NetworkManager/conf.d/alchemos-ap0.conf /etc/NetworkManager/dispatcher.d/90-alchemos-ipad-lan \
        /etc/alchemos/ipad-link.psk /etc/alchemos/ipad-home.conf
    sudo rmdir /etc/alchemos 2>/dev/null
    sudo nmcli general reload conf
    echo ":: done. Packages are left installed; to remove them too:"
    echo "   sudo pacman -Rns sunshine hostapd tailscale   (and rm -rf ~/.local/state/alchemos-ipad for the pairing)"
    exit 0
end

echo ":: packages: sunshine (cachyos repo), hostapd, tailscale"
sudo pacman -S --needed sunshine hostapd tailscale; or exit 1

echo ":: root helper /usr/local/bin/alchemos-ipad-net (a root-owned copy, not a link)"
sudo install -o root -g root -m 0755 $sys/alchemos-ipad-net /usr/local/bin/alchemos-ipad-net; or exit 1
echo ":: sudoers: exactly its subcommands, no arguments"
set -l rule (mktemp)
sed "s/@USER@/$USER/" $sys/alchemos-ipad.sudoers > $rule; or exit 1     # the repo copy names no user
sudo install -o root -g root -m 0440 $rule /etc/sudoers.d/alchemos-ipad; or begin; rm -f $rule; exit 1; end
rm -f $rule
if not sudo visudo -c
    sudo rm -f /etc/sudoers.d/alchemos-ipad
    echo "!! visudo -c failed: removed the rule again"; exit 1
end

echo ":: NetworkManager: leave ap0 alone (wlan0 stays managed); LAN-port guard on network changes"
sudo install -o root -g root -m 0644 $sys/NetworkManager-alchemos-ap0.conf /etc/NetworkManager/conf.d/alchemos-ap0.conf; or exit 1
sudo install -o root -g root -m 0755 $sys/90-alchemos-ipad-lan /etc/NetworkManager/dispatcher.d/90-alchemos-ipad-lan; or exit 1
sudo nmcli general reload conf

echo ":: /etc/alchemos: the home routers (from the Govee gate) and the hotspot passphrase (root only)"
sudo install -d -o root -g root -m 0755 /etc/alchemos; or exit 1
jq -r '.home_gateways[]?' ~/.config/govee/config.json | sudo tee /etc/alchemos/ipad-home.conf >/dev/null; or exit 1
sudo chmod 0644 /etc/alchemos/ipad-home.conf
sudo sh -c 'umask 077; [ -s /etc/alchemos/ipad-link.psk ] || head -c 15 /dev/urandom | base64 | tr "/+" "._" | tr -d "=\n" > /etc/alchemos/ipad-link.psk'; or exit 1

echo ":: firewall: Sunshine's ports on the hotspot (ap0) and tailscale0 only, plus DHCP on ap0"
echo "   (the home LAN is opened at runtime by the helper, only while the iPad screen is on)"
for dev in ap0 tailscale0
    sudo ufw allow in on $dev proto tcp to any port $tcp comment 'alchemos-ipad'
    sudo ufw allow in on $dev proto udp to any port $udp comment 'alchemos-ipad'
end
sudo ufw allow in on ap0 proto udp to any port 67 comment 'alchemos-ipad dhcp'

echo ":: Tailscale: you may run 'tailscale up/down' without sudo; tailscaled stays off until needed"
sudo systemctl start tailscaled; and sudo tailscale set --operator=$USER
sudo systemctl stop tailscaled
sudo systemctl disable --quiet tailscaled 2>/dev/null

echo ":: check"
sudo -n /usr/local/bin/alchemos-ipad-net status; and echo "   helper OK (sudo -n works)"
echo
echo "Hotspot ALCHEMOS-LINK passphrase (type it on the iPad once; it stays in /etc/alchemos):"
sudo cat /etc/alchemos/ipad-link.psk; echo
