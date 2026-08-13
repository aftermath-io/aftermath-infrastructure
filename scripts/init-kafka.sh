#!/bin/bash

docker exec aftermath-kafka \
  /opt/kafka/bin/kafka-topics.sh \
  --create \
  --if-not-exists \
  --topic aftermath-events \
  --bootstrap-server localhost:9092 \
  --partitions 3 \
  --replication-factor 1