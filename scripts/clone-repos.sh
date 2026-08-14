cd "$(dirname "$0")/../.."

if [ ! -d "aftermath" ]; then
  git clone git@github.com:Dakoni4400/aftermath.git
  else
    echo "aftermath already exists"
fi

if [ ! -d "aftermath-ingestion-api" ]; then
  git clone git@github.com:Dakoni4400/aftermath-ingestion-api.git
  else
    echo "aftermath-ingestion-api already exists"
fi