#!/usr/bin/env bash

seconds_left=120

while [ "$seconds_left" -gt 0 ]; do
  echo "$seconds_left"
  sleep 1
  ((seconds_left--))
done

echo "Time's up!"
