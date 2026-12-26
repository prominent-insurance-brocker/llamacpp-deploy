#!/usr/bin/env bash
# Installs llama.cpp, downloads the Lift model, and adds the llama-start / llama-stop shortcuts to ~/.bashrc.
# The model, API key and log all live in the folder you run it from. Safe to run again from the same folder.
# Run it as the user that will run the server (no sudo).
set -euo pipefail

# The shortcuts point at both folders, so run setup again if either moves.
# Paths in models.ini are relative to $dir; llama-start writes a copy with full paths there and uses that.
dir="$PWD"
models_ini="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/models.ini"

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
# <<< llama <<<
BLOCK
} > "$bashrc"

for file in "$models_ini" "$dir/.apikey.txt"; do
  [ -s "$file" ] || echo "Missing: $file (create it before running llama-start)"
done
echo "Done. Run 'source ~/.bashrc', then use llama-start and llama-stop."
