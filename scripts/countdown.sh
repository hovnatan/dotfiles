#!/usr/bin/env bash

countdown=120

while [ "$countdown" -gt 0 ]; do
  echo "$countdown"
  sleep 1
  ((countdown--))
done

echo "Time's up!"
