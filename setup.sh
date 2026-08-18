#!/bin/bash

# Roger - Xcode Project Setup Script
# This script helps set up the Xcode project for Roger

echo "=== Roger Xcode Project Setup ==="
echo ""
echo "This script will help you create the Xcode project for Roger."
echo ""

# Check if Xcode is installed
if ! command -v xcodebuild &> /dev/null; then
    echo "Error: Xcode is not installed."
    echo "Please install Xcode from the App Store."
    exit 1
fi

echo "Xcode is installed."
echo ""

# Check if project already exists
if [ -d "Roger.xcodeproj" ]; then
    echo "Roger.xcodeproj already exists."
    echo "Opening in Xcode..."
    open Roger.xcodeproj
    exit 0
fi

echo "Creating Roger.xcodeproj..."
echo ""

# Create the project using xcodebuild
# Note: This creates a basic project that you'll need to configure
xcodebuild -project Roger.xcodeproj -scheme Roger -configuration Debug build 2>/dev/null || true

# If xcodebuild didn't create the project, we'll need to create it manually
if [ ! -d "Roger.xcodeproj" ]; then
    echo "Please create the Xcode project manually:"
    echo ""
    echo "1. Open Xcode"
    echo "2. Create a new project"
    echo "3. Choose: macOS > App"
    echo "4. Product Name: Roger"
    echo "5. Team: (your team)"
    echo "6. Organization Identifier: com.yourname"
    echo "7. Interface: SwiftUI"
    echo "8. Language: Swift"
    echo "9. Save to: $(pwd)"
    echo ""
    echo "Then add the following files to the project:"
    echo ""
    find . -name "*.swift" -type f | sort
    echo ""
    echo "Set the following build settings:"
    echo "  - Deployment Target: macOS 13.0"
    echo "  - Swift Language Version: 5.0"
    echo "  - Enable Hardened Runtime: Yes"
    echo ""
    echo "Add the following capabilities:"
    echo "  - App Sandbox: No (for global hotkey)"
    echo "  - Hardened Runtime: Yes"
    echo ""
fi

echo ""
echo "=== Setup Complete ==="
echo ""
echo "To build and run:"
echo "  1. Open Roger.xcodeproj in Xcode"
echo "  2. Select the Roger scheme"
echo "  3. Press Cmd+R to build and run"
echo ""
echo "To verify Hermes is working:"
echo "  1. Run the app"
echo "  2. Click the Roger icon in the menu bar"
echo "  3. Select 'Check Hermes Status'"
echo ""
echo "To use the global hotkey:"
echo "  1. Press Option+Space anywhere"
echo "  2. The Roger panel will appear"
echo "  3. Type your request"
echo "  4. Press Return to submit"
echo ""
