#!/usr/bin/env bash

NAME=hk_dev_env

DROPBOX_PATH=$HOME/Library/CloudStorage/Dropbox

mkdir -p "$DROPBOX_PATH/${NAME}_container_in_out"
mkdir -p "$HOME/${NAME}_container_in_out"

docker stop "$NAME"
docker rm "$NAME"

docker run --hostname "$NAME" --volume="$HOME/${NAME}_container_in_out:/home/$USER" --volume="$DROPBOX_PATH/${NAME}_container_in_out:/home/$USER/Dropbox/${NAME}_container_in_out" -p 8888:8888 -ti --name="$NAME" "$NAME"
