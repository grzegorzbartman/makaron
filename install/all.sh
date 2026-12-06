#!/bin/bash

# Mandatory components (always installed)
source "$MAKARON_PATH/install/mandatory.sh"

# System settings and migrations (always run)
source "$MAKARON_PATH/install/macos_settings.sh"

source "$MAKARON_PATH/install/migrations.sh"
