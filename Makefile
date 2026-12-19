.PHONY: build test app run dmg icon clean

build:
	swift build

test:
	cd Packages/ClipboardKit && swift test
	cd Packages/HotkeyKit && swift test

app:
	./scripts/build-app.sh

run: app
	-pkill -x Clasp
	open build/Clasp.app

dmg: app
	./scripts/make-dmg.sh

icon:
	swift scripts/make-icon.swift build/icon
	iconutil -c icns build/icon/AppIcon.iconset -o Resources/AppIcon.icns

clean:
	rm -rf .build build Packages/*/.build
