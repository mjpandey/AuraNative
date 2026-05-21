#!/bin/bash

# Aura App Watchdog / Launcher
# This script will automatically restart Aura if it crashes.
# To exit properly, use 'Quit Aura' from the menu bar.

APP_PATH="./AuraApp.app"

if [ ! -d "$APP_PATH" ]; then
    echo "Error: $APP_PATH not found. Please build the app first with ./build.sh"
    exit 1
fi

echo "Starting Aura Watchdog..."
echo "Log file: ~/Documents/AuraApp_Debug.log"

while true; do
    # Launch the app binary directly to monitor exit status
    ./AuraApp.app/Contents/MacOS/AuraNative
    
    EXIT_CODE=$?
    
    if [ $EXIT_CODE -eq 0 ]; then
        echo "Aura exited normally. Goodbye!"
        break
    else
        echo "Aura crashed or exited with code $EXIT_CODE. Restarting in 2 seconds..."
        sleep 2
    fi
done
