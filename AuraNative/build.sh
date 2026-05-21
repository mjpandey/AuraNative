#!/bin/bash

# Build Script for AuraNative
# This script compiles the Swift source files into a macOS app bundle.

echo "Building AuraNative binary..."

# Detect Architecture
ARCH=$(uname -m)
TARGET="$ARCH-apple-macos14.0"

# Compile all swift files
# Note: we use -O for optimization and -target to ensure compatibility
swiftc -o AuraNative \
    -target $TARGET \
    -O \
    AudioTranscriber.swift \
    AuraApp.swift \
    ContentView.swift \
    InterviewPatterns.swift \
    Logger.swift \
    ScreenAnalyzer.swift \
    SettingsView.swift

if [ $? -eq 0 ]; then
    echo "Compilation successful. Updating app bundle..."
    # Ensure the directory structure exists
    mkdir -p ../AuraApp.app/Contents/MacOS
    
    # Copy the binary
    mv AuraNative ../AuraApp.app/Contents/MacOS/AuraNative
    
    # Ensure Info.plist is synced (optional)
    cp Info.plist ../AuraApp.app/Contents/Info.plist
    
    echo "Build complete! App updated at: AuraApp.app"
else
    echo "Build failed."
    exit 1
fi
