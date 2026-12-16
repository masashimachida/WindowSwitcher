APP      := build/WindowSwitcher.app
BIN      := .build/release/WindowSwitcher
CERT     := WindowSwitcher Local Signing
SIGN_ID  := $(shell security find-certificate -c "$(CERT)" >/dev/null 2>&1 && echo "$(CERT)" || echo "-")
DEST     := $(HOME)/Applications

.PHONY: build test app install run cert icon clean

build:
	swift build -c release

test:
	swift test

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN) $(APP)/Contents/MacOS/WindowSwitcher
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	@if [ "$(SIGN_ID)" = "-" ]; then \
	  echo "警告: 自己署名証明書がないため ad-hoc 署名します。ビルドごとにアクセシビリティ許可が外れます。make cert を実行してください。"; \
	fi
	codesign --force -s "$(SIGN_ID)" $(APP)

install: app
	-pkill -x WindowSwitcher
	mkdir -p $(DEST)
	rm -rf $(DEST)/WindowSwitcher.app
	ditto $(APP) $(DEST)/WindowSwitcher.app
	open $(DEST)/WindowSwitcher.app

run: app
	open $(APP)

cert:
	scripts/make-cert.sh

icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build build
