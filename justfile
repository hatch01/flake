# Private recipe to list all nixos configurations
_list_servers:
    @nix --extra-experimental-features "nix-command flakes" eval --json .#nixosConfigurations --apply 'builtins.attrNames' --accept-flake-config | nix run nixpkgs#jq -- -r '.[]'

build machine +args="":
    nix run nixpkgs#nix-fast-build -- --flake .#nixosConfigurations.{{ machine }}.config.system.build.toplevel --systems "x86_64-linux aarch64-linux" --option accept-flake-config true --skip-cached {{ args }}

buildall +args="":
    nix run nixpkgs#nix-fast-build -- --systems "x86_64-linux aarch64-linux" --option accept-flake-config true --skip-cached {{ args }}

c1s-image:
    nix build --option accept-flake-config true .#packages.aarch64-linux.c1s-image -o result-c1s

c1s-boot-image:
    nix build --option accept-flake-config true .#packages.aarch64-linux.c1s-boot-image -o result-c1s-boot.img

rebuild:
    # using impure to allow passing the env vars to nixos-rebuild
    NIXOS_LABEL=$(echo "$(git log -1 --pretty=format:%s)---$(git diff --name-only HEAD)" | paste -sd '-' | tr "/" "_" | tr " " "_" | sed 's/[^a-zA-Z0-9:_\.-]//g') nixos-rebuild switch --flake . --impure --sudo

debug:
    # using impure to allow passing the env vars to nixos-rebuild
    NIXOS_LABEL=$(echo "$(git log -1 --pretty=format:%s)---$(git diff --name-only HEAD)" | paste -sd '-' | tr "/" "_" | tr " " "_" | sed 's/[^a-zA-Z0-9:_\.-]//g') nixos-rebuild switch --flake . --sudo --show-trace --verbose

update:
    just update-patches
    just update-input

update-input +inputs="":
    nix flake update --commit-lock-file --accept-flake-config {{ inputs }}

update-patches +args="":
    nix shell nixpkgs#git nixpkgs#python3 --command python3 ./scripts/update-nixpkgs-patches.py update --commit {{ args }}

add-patch +args="":
    nix shell nixpkgs#git nixpkgs#python3 --command python3 ./scripts/update-nixpkgs-patches.py add {{ args }}

history:
    nix profile history --profile /nix/var/nix/profiles/system

gc:
    # remove all generations older than 7 days
    sudo nix profile wipe-history --profile /nix/var/nix/profiles/system  --older-than 7d

    # garbage collect all unused nix store entries
    sudo nix store gc --debug

format machine:
    sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko -- --mode disko systems/{{ machine }}/disk.nix

mount machine:
    sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko -- --mode mount systems/{{ machine }}/disk.nix

install machine:
    sudo nixos-install --flake .#{{ machine }}

analyze:
    find -name "*.nix" | xargs -I{} nil diagnostics {}

forecast machine:
    #!/usr/bin/env bash
    substituters=$(nix eval --impure --raw --expr 'let flake = import ./flake.nix; caches = flake.nixConfig.substituters; in builtins.concatStringsSep " " (map (c: "-b " + c) caches)')
    nix-forecast -s -c ".#nixosConfigurations.{{ machine }}" $substituters

sd machine:
    nix run nixpkgs#nixos-generators -- -f sd-aarch64 --flake .#{{ machine }} --system aarch64-linux -o ./{{ machine }}-sd-aarch64
    echo image in ./{{ machine }}-sd-aarch64/sd-image/

remote-install machine ip:
    nix run --extra-experimental-features 'nix-command flakes' github:nix-community/nixos-anywhere -- --flake .#{{ machine }} --target-host root@{{ ip }}

deploy machine="" ip="":
    #!/usr/bin/env bash
    if [ -z "{{ machine }}" ]; then
        echo "No machine specified, deploying to all configurations..."
        for config in $(just _list_servers); do
            echo "Deploying to $config..."
            nixos-rebuild switch --flake .#${config} --target-host root@${config} || echo "Failed to deploy to $config"
        done
    else
        target_ip="{{ ip }}"
        if [ -z "$target_ip" ]; then
            target_ip="{{ machine }}"
        fi
        nixos-rebuild switch --flake .#{{ machine }} --target-host root@${target_ip}
    fi

# Flash the c1s boot image (kernel + initrd) if it changed; reboot to use it.
# lk3rd sits at the start of the boot partition, the Android boot image at 2 MiB.
c1s-flash-boot target="lavande":
    #!/usr/bin/env bash
    set -euo pipefail
    img=$(nix build --option accept-flake-config true --no-link --print-out-paths .#packages.aarch64-linux.c1s-boot-image)
    size=$(stat -c%s "$img")
    want=$(sha256sum "$img" | cut -d' ' -f1)
    have=$(ssh "root@{{ target }}" "dd if=/dev/disk/by-partlabel/boot bs=1M skip=2 count=$(( size / 1048576 + 1 )) 2>/dev/null | head -c $size | sha256sum | cut -d' ' -f1")
    if [ "$have" = "$want" ]; then
        echo "boot image already up to date"
        exit 0
    fi
    scp -q "$img" "root@{{ target }}:/tmp/new-boot.img"
    ssh "root@{{ target }}" "set -e
        boot=/dev/disk/by-partlabel/boot
        [ \"\$(sha256sum /tmp/new-boot.img | cut -d' ' -f1)\" = $want ]
        dd if=\$boot of=/root/boot-backup-\$(date +%Y%m%d-%H%M).img bs=1M skip=2 2>/dev/null
        dd if=/tmp/new-boot.img of=\$boot bs=1M seek=2 conv=fsync 2>/dev/null
        sync; echo 3 > /proc/sys/vm/drop_caches
        [ \"\$(dd if=\$boot bs=1M skip=2 count=$(( size / 1048576 + 1 )) iflag=direct 2>/dev/null | head -c $size | sha256sum | cut -d' ' -f1)\" = $want ]
        rm -f /tmp/new-boot.img"
    echo "boot image flashed and verified: reboot lavande to use the new kernel"

reset_comin:
    #!/usr/bin/env bash
    echo "Resetting comin on all servers..."
    for config in $(just _list_servers); do
        echo "Resetting comin on $config..."
        ssh root@${config} "rm -rf /var/lib/comin && systemctl restart comin" || echo "Failed to reset comin on $config"
    done
