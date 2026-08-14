cd "$(dirname "$0")/.."

if [ ! -L "portal" ]; then
  ln -s ../aftermath portal
  else
    echo "portal symlink already exists"
fi
if [ ! -L "ingestion" ]; then
  ln -s ../aftermath-ingestion-api ingestion
  else
    echo "ingestion symlink already exists"
fi