.PHONY: build release test app install-app install uninstall clean

build:
	swift build

release:
	swift build -c release

test:
	swift test

app:
	./scripts/build-app.sh

install-app:
	./scripts/install-app.sh

install:
	@if [ "$$(id -u)" -ne 0 ]; then echo "run: sudo make install"; exit 1; fi
	./scripts/install.sh

uninstall:
	@if [ "$$(id -u)" -ne 0 ]; then echo "run: sudo make uninstall"; exit 1; fi
	./scripts/uninstall.sh

clean:
	swift package clean
