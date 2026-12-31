#!/bin/zsh
# Скрипт для быстрой выгрузки лайков / плейлиста SoundCloud с обложками в папку (напр. iCloud Drive)
# Требует: brew install yt-dlp ffmpeg

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Использование: ./sync_sc.sh <ссылка_на_плейлист_или_лайки_SoundCloud> [папка_назначения]"
  echo "Пример: ./sync_sc.sh 'https://soundcloud.com/USERNAME/likes' ~/Library/Mobile\\ Documents/com~apple~CloudDocs/SoundOffline"
  exit 1
fi

SC_URL="$1"
OUT_DIR="${2:-$HOME/Desktop/SoundCloudOffline}"

mkdir -p "$OUT_DIR"

yt-dlp \
  --extract-audio \
  --audio-format mp3 \
  --audio-quality 0 \
  --embed-metadata \
  --embed-thumbnail \
  --download-archive "$OUT_DIR/.downloaded.txt" \
  -o "$OUT_DIR/%(uploader)s - %(title)s.%(ext)s" \
  "$SC_URL"

echo "Готово! Треки сохранены в: $OUT_DIR"
