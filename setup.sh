#!/usr/bin/env bash
# Updates the system, installs cloudflared and llama.cpp, downloads the Lift model, and adds the llama-start,
# llama-stop, llama-restart and cloudflared-restart shortcuts to ~/.bashrc, then runs llama-start. For Debian/Ubuntu.
# The model, keys and log all live in the folder you run it from. Safe to run again from the same folder.
# Run it as the user that will run the server, not with sudo; it asks for the password when needed.
set -euo pipefail

# The shortcuts point at both folders, so run setup again if either moves.
# Paths in models.ini are relative to $dir; llama-start writes a copy with full paths there and uses that.
dir="$PWD"
models_ini="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/models.ini"

cloudflared_key="$dir/.cloudflaredkey.txt"

sudo apt update
sudo apt upgrade -y

# Add cloudflare gpg key
sudo mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null

# Add this repo to your apt repositories
echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' | sudo tee /etc/apt/sources.list.d/cloudflared.list

# install cloudflared
sudo apt-get update
sudo apt-get install -y cloudflared

# An existing service is left alone, so running setup again doesn't drop the tunnel. cloudflared-restart applies a new key.
if [ -s "$cloudflared_key" ] && [ ! -e /etc/systemd/system/cloudflared.service ]; then
  sudo cloudflared service install "$(cat "$cloudflared_key")"
fi

curl -LsSf https://llama.app/install.sh | sh

# Files already there are skipped. An interrupted download stays as .part and resumes on the next run.
mkdir -p "$dir/models"
for name in lift.Q8_0.gguf lift.mmproj-f16.gguf; do
  file="$dir/models/$name"
  [ -s "$file" ] && continue
  echo "Downloading $name to $dir/models"
  curl -fL -C - -o "$file.part" "https://huggingface.co/prithivMLmods/lift-GGUF/resolve/main/$name"
  mv "$file.part" "$file"
done

# The restart shortcuts read the key files again. cloudflared keeps its own copy of the key, so it's reinstalled.
# Replace the block from an earlier run, so the shortcuts are never added twice.
bashrc="$HOME/.bashrc"
touch "$bashrc"
cleaned=$(sed '/^# >>> llama >>>$/,/^# <<< llama <<<$/d' "$bashrc")
{
  if [ -n "$cleaned" ]; then printf '%s\n' "$cleaned"; fi
  cat <<BLOCK
# >>> llama >>>
alias llama-start='sed "s|= models/|= $dir/models/|" "$models_ini" > "$dir/.models.ini" && ~/.local/bin/llama service start --models-preset "$dir/.models.ini" --models-max 1 --port 8080 --api-key-file "$dir/.apikey.txt" --log-file "$dir/llama-server.log"'
alias llama-stop='~/.local/bin/llama service stop'
alias llama-restart='if [ -s "$dir/.apikey.txt" ]; then llama-stop; llama-start; else echo "Missing: $dir/.apikey.txt"; fi'
alias cloudflared-restart='if [ -s "$cloudflared_key" ]; then sudo cloudflared service uninstall; sudo cloudflared service install "\$(cat "$cloudflared_key")"; else echo "Missing: $cloudflared_key"; fi'
# <<< llama <<<
BLOCK
} > "$bashrc"

[ -s "$cloudflared_key" ] || echo "Missing: $cloudflared_key (create it, then run cloudflared-restart)"

ready=1
for file in "$models_ini" "$dir/.apikey.txt"; do
  [ -s "$file" ] || { echo "Missing: $file (create it, then run llama-start)"; ready=0; }
done

# Aliases only work in an interactive shell, so -i is needed; it also loads ~/.bashrc.
if [ "$ready" = 1 ]; then
  bash -ic 'llama-start'
fi

echo "Done. To use llama-start, llama-stop, llama-restart and cloudflared-restart in this terminal, run 'source ~/.bashrc' or open a new one."
